using System.Collections.Concurrent;
using System.Net;
using System.Net.WebSockets;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Threading.Channels;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Server.Kestrel.Core;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

public sealed record ConnectedPhone(string DeviceId, string Name, string Ip, DateTimeOffset Since);

/// <summary>Сервер агента: Kestrel (wss, самоподписанный сертификат), сессии, рассылка stats и catalog.</summary>
internal sealed class AgentHost : IAsyncDisposable
{
    public static readonly string Version = typeof(AgentHost).Assembly.GetName().Version is { } v ? $"{v.Major}.{v.Minor}.{v.Build}" : "1.0.0";
    private const int MaxQueued = 64;
    private const int StatsMaxQueued = 4;

    private sealed class OutItem
    {
        public required string Text;
        /// <summary>Завершается, когда сообщение реально записано в сокет (true) или не ушло (false).</summary>
        public TaskCompletionSource<bool>? Sent;
    }

    private sealed class LiveSession
    {
        public required Guid Id;
        public required WebSocket Ws;
        public required ProtocolSession Session;
        public required string Ip;
        public DateTimeOffset Since = DateTimeOffset.UtcNow;
        public CancellationTokenSource Cts = new();
        public volatile bool Registered;
        /// <summary>Единая очередь отправки: порядок сообщений строгий, пишет один писатель.</summary>
        public Channel<OutItem> Out = Channel.CreateBounded<OutItem>(new BoundedChannelOptions(MaxQueued) { SingleReader = true, FullMode = BoundedChannelFullMode.Wait });
        public Task Writer = Task.CompletedTask;
    }

    private static readonly UTF8Encoding StrictUtf8 = new(false, true);

    private readonly IAgentLog _log;
    private readonly ISensorProvider _sensors;
    private readonly IAudioController _audio;
    private readonly LocalNetFilter _net;
    private readonly ConnectionGate _gate = new();
    private readonly ConcurrentDictionary<Guid, LiveSession> _live = new();
    private readonly CancellationTokenSource _stop = new();
    private WebApplication? _app;
    private string _audioSignature = "";
    private string _tilesSignature = "";
    private DateTime _lastStatsRead = DateTime.MinValue;
    private readonly SemaphoreSlim _mediaGate = new(1, 1);
    private string? _mediaSignature;

    public AgentContext Context { get; }
    public AgentSettings Settings { get; }
    public X509Certificate2 Certificate { get; }
    public string CertFingerprint { get; }

    public AgentHost(AgentSettings settings, AgentContext ctx, ISensorProvider sensors, IAudioController audio,
        X509Certificate2 cert, LocalNetFilter net, IAgentLog log)
    {
        Settings = settings; Context = ctx; _sensors = sensors; _audio = audio; Certificate = cert; _net = net; _log = log;
        CertFingerprint = CertificateStore.Fingerprint(cert);
        ctx.Tiles.Changed += () =>
        {
            _tilesSignature = Context.Tiles.AvailabilitySignature();
            _ = BroadcastCatalogAsync();
        };
        ctx.Devices.Changed += OnDevicesChanged;
        if (ctx.Media is not null) ctx.Media.Changed += () => _ = PushMediaAsync(false);
    }

    public IReadOnlyList<ConnectedPhone> Connected() =>
        _live.Values.Where(l => l.Registered && l.Session.DeviceId is not null)
            .Select(l => new ConnectedPhone(l.Session.DeviceId!, Context.Devices.NameOf(l.Session.DeviceId!) ?? "?", l.Ip, l.Since))
            .ToList();

    public async Task StartAsync()
    {
        var builder = WebApplication.CreateSlimBuilder();
        builder.Logging.ClearProviders();
        builder.WebHost.ConfigureKestrel(k =>
        {
            k.AddServerHeader = false;
            k.Limits.MaxConcurrentConnections = 32;
            k.Limits.MaxRequestBodySize = 1024;
            k.Limits.MaxRequestLineSize = 2048;
            k.Limits.MaxRequestHeadersTotalSize = 8192;
            k.Limits.RequestHeadersTimeout = TimeSpan.FromSeconds(10);
            // Только IPv4 и только до TLS: чужой адрес отбрасывается до рукопожатия.
            k.Listen(IPAddress.Any, Settings.Port, lo =>
            {
                lo.Protocols = HttpProtocols.Http1;
                lo.Use(next => async conn =>
                {
                    var ep = conn.RemoteEndPoint as IPEndPoint;
                    if (!_net.IsAllowed(ep?.Address))
                    {
                        _log.Warn($"Соединение не из своей сети отклонено: {ep?.Address}");
                        conn.Abort();
                        return;
                    }
                    await next(conn);
                });
                lo.UseHttps(https =>
                {
                    https.ServerCertificate = Certificate;
                    https.SslProtocols = SslProtocols.Tls12 | SslProtocols.Tls13;
                    https.ClientCertificateMode = Microsoft.AspNetCore.Server.Kestrel.Https.ClientCertificateMode.NoCertificate;
                });
            });
        });

        var app = builder.Build();
        app.UseWebSockets(new WebSocketOptions
        {
            KeepAliveInterval = TimeSpan.FromSeconds(5),
            KeepAliveTimeout = TimeSpan.FromSeconds(20),
        });
        app.Run(HandleRequestAsync);
        _app = app;
        await app.StartAsync();
        _log.Info($"Сервер слушает wss, порт {Settings.Port}, отпечаток {CertFingerprint}");

        _ = Task.Run(StatsLoopAsync);
        _ = Task.Run(AudioWatchLoopAsync);
        if (Context.Media is not null) _ = Task.Run(MediaLoopAsync);
        if (Context.Studio is not null) _ = Task.Run(StudioLoopAsync);
    }

    private async Task HandleRequestAsync(HttpContext http)
    {
        var ip = http.Connection.RemoteIpAddress;
        if (!_net.IsAllowed(ip)) { http.Response.StatusCode = 403; return; }
        var ipKey = IpFilter.Key(ip!);

        if (http.Request.Path != "/ws") { http.Response.StatusCode = 404; return; }
        if (IpFilter.HasOrigin(http.Request.Headers.Origin.Select(v => v ?? "")))
        {
            _log.Warn($"{ipKey}: запрос с заголовком Origin отклонён");
            http.Response.StatusCode = 403;
            return;
        }
        if (!http.WebSockets.IsWebSocketRequest) { http.Response.StatusCode = 400; return; }
        if (Context.Limiter.IsBlocked(ipKey)) { http.Response.StatusCode = 403; return; }
        var id = Guid.NewGuid();
        if (!_gate.TryEnter(id, ipKey))
        {
            _log.Warn($"{ipKey}: слишком много соединений");
            http.Response.StatusCode = 503;
            return;
        }

        LiveSession? live = null;
        try
        {
            using var ws = await http.WebSockets.AcceptWebSocketAsync();
            live = new LiveSession { Id = id, Ws = ws, Session = new ProtocolSession(Context, ip!), Ip = ipKey };
            _live[live.Id] = live;
            try { await RunSessionAsync(live, http.RequestAborted); }
            catch (Exception e) when (e is OperationCanceledException or WebSocketException or IOException) { }
            catch (Exception e) { _log.Warn($"{ipKey}: сбой сессии: {LogText.Escape(e.Message)}"); FileLog.Crash("session", e); }
            finally
            {
                _live.TryRemove(live.Id, out _);
                live.Out.Writer.TryComplete();
                live.Cts.Cancel();
                try { ws.Abort(); } catch { }
            }
        }
        finally { _gate.Leave(id); }
    }

    private async Task RunSessionAsync(LiveSession live, CancellationToken requestAborted)
    {
        using var link = CancellationTokenSource.CreateLinkedTokenSource(live.Cts.Token, requestAborted, _stop.Token);
        link.CancelAfter(TimeSpan.FromSeconds(10)); // на вход — 10 секунд
        var ct = link.Token;

        live.Writer = Task.Run(() => WriterLoopAsync(live));
        var start = live.Session.Start();
        if (!await SendOutputAsync(live, start, ct)) return;

        var buf = new byte[4096];
        using var ms = new MemoryStream();
        while (live.Ws.State == WebSocketState.Open && !ct.IsCancellationRequested)
        {
            ms.SetLength(0);
            ValueWebSocketReceiveResult r;
            do
            {
                r = await live.Ws.ReceiveAsync(buf.AsMemory(), ct);
                if (r.MessageType == WebSocketMessageType.Close) return;
                if (r.MessageType != WebSocketMessageType.Text) { await CloseAsync(live, WebSocketCloseStatus.InvalidMessageType, "text only"); return; }
                ms.Write(buf, 0, r.Count);
                if (ms.Length > ProtocolSession.MaxMessageChars * 4L) { await CloseAsync(live, WebSocketCloseStatus.MessageTooBig, "too big"); return; }
            } while (!r.EndOfMessage);

            string text;
            try { text = StrictUtf8.GetString(ms.GetBuffer(), 0, (int)ms.Length); }
            catch (DecoderFallbackException) { await CloseAsync(live, WebSocketCloseStatus.InvalidPayloadData, "utf8"); return; }

            var wasAuth = live.Session.IsAuthenticated;
            var o = live.Session.Handle(text);
            if (!await SendOutputAsync(live, o, ct)) return;
            if (o.Close) { await CloseAsync(live, WebSocketCloseStatus.PolicyViolation, "closed"); return; }

            if (!wasAuth && live.Session.IsAuthenticated)
            {
                live.Registered = true;
                _gate.MarkAuthenticated(live.Id);
                link.CancelAfter(Timeout.InfiniteTimeSpan); // вошли — таймаут входа снят
                _ = Task.Run(OnPhoneEnteredAsync);
            }
        }
    }

    /// <summary>
    /// Кладёт ответы сессии в очередь отправки. Если есть действия «после отправки» (сон, выключение),
    /// ждёт, пока последнее сообщение реально ушло, и только потом запускает их.
    /// </summary>
    private async Task<bool> SendOutputAsync(LiveSession live, SessionOutput o, CancellationToken ct)
    {
        TaskCompletionSource<bool>? last = null;
        for (var i = 0; i < o.Messages.Count; i++)
        {
            var wait = i == o.Messages.Count - 1 && o.AfterSend.Count > 0;
            if (wait) last = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            if (!await EnqueueAsync(live, o.Messages[i], last, ct)) return false;
        }
        if (o.Close && o.Messages.Count == 0) { await CloseAsync(live, WebSocketCloseStatus.PolicyViolation, "closed"); return false; }
        if (last is not null)
        {
            bool sent;
            try { sent = await last.Task.WaitAsync(TimeSpan.FromSeconds(5), ct); }
            catch (Exception e) when (e is TimeoutException or OperationCanceledException) { sent = false; }
            // Ответ не ушёл (телефон пропал) — действие всё равно подтверждено телефоном, выполняем.
            _ = sent;
            _ = Task.Run(o.RunAfterSend);
        }
        return true;
    }

    private static async ValueTask<bool> EnqueueAsync(LiveSession live, string text, TaskCompletionSource<bool>? sent, CancellationToken ct)
    {
        try
        {
            await live.Out.Writer.WriteAsync(new OutItem { Text = text, Sent = sent }, ct);
            return true;
        }
        catch (Exception e) when (e is ChannelClosedException or OperationCanceledException) { return false; }
    }

    /// <summary>Рассылка без ожидания. droppable (stats) — при забитой очереди сообщение пропускается.</summary>
    private void Send(LiveSession live, string text, bool droppable)
    {
        if (droppable)
        {
            if (live.Out.Reader.Count >= StatsMaxQueued) return;
            live.Out.Writer.TryWrite(new OutItem { Text = text });
            return;
        }
        _ = EnqueueAsync(live, text, null, _stop.Token);
    }

    /// <summary>Единственный писатель в сокет сессии: сообщения уходят строго по порядку.</summary>
    private async Task WriterLoopAsync(LiveSession live)
    {
        try
        {
            await foreach (var item in live.Out.Reader.ReadAllAsync(live.Cts.Token))
            {
                var ok = false;
                try
                {
                    if (live.Ws.State == WebSocketState.Open)
                    {
                        using var cts = CancellationTokenSource.CreateLinkedTokenSource(live.Cts.Token);
                        cts.CancelAfter(TimeSpan.FromSeconds(5));
                        await live.Ws.SendAsync(Encoding.UTF8.GetBytes(item.Text), WebSocketMessageType.Text, true, cts.Token);
                        ok = true;
                    }
                }
                catch { /* ok остаётся false */ }
                item.Sent?.TrySetResult(ok);
                if (!ok) { live.Cts.Cancel(); break; }
            }
        }
        catch (OperationCanceledException) { }
        finally
        {
            live.Out.Writer.TryComplete();
            while (live.Out.Reader.TryRead(out var rest)) rest.Sent?.TrySetResult(false);
        }
    }

    private static async Task CloseAsync(LiveSession live, WebSocketCloseStatus status, string reason)
    {
        // Сначала дописываем очередь (в ней может быть сообщение об ошибке), потом закрываем.
        live.Out.Writer.TryComplete();
        try { await live.Writer.WaitAsync(TimeSpan.FromSeconds(3)); } catch { }
        try
        {
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(2));
            await live.Ws.CloseOutputAsync(status, reason, cts.Token);
        }
        catch { }
        live.Cts.Cancel();
    }

    // ---------- рассылки ----------

    private async Task StatsLoopAsync()
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(1));
        try
        {
            while (await timer.WaitForNextTickAsync(_stop.Token))
            {
                if (!_live.Values.Any(l => l.Registered)) continue;
                var gap = DateTime.UtcNow - _lastStatsRead;
                string json;
                try
                {
                    var snap = _sensors.Read();
                    _lastStatsRead = DateTime.UtcNow;
                    // После паузы счётчики (PDH, сеть) отдают среднее за всё время простоя: первый замер выбрасываем.
                    if (gap > TimeSpan.FromSeconds(3)) continue;
                    json = ProtocolSession.BuildStats(snap);
                }
                catch (Exception e) { _log.Warn("Датчики: " + LogText.Escape(e.Message)); continue; }
                foreach (var l in _live.Values.Where(l => l.Registered))
                    Send(l, json, true);
            }
        }
        catch (OperationCanceledException) { }
    }

    private async Task AudioWatchLoopAsync()
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(2));
        try
        {
            _tilesSignature = Context.Tiles.AvailabilitySignature();
            _audioSignature = AudioSignature();
            var tick = 0;
            while (await timer.WaitForNextTickAsync(_stop.Token))
            {
                // Файлы и папки плиток проверяем раз в 10 с: новое значение available уходит в catalog.
                if (++tick % 5 == 0)
                {
                    var tiles = Context.Tiles.AvailabilitySignature();
                    if (tiles != _tilesSignature) { _tilesSignature = tiles; await BroadcastCatalogAsync(); }
                }
                // Любое изменение звука на ПК — малое сообщение audio (без иконок плиток).
                var sig = AudioSignature();
                if (sig == _audioSignature) continue;
                _audioSignature = sig;
                BroadcastAudio();
            }
        }
        catch (OperationCanceledException) { }
    }

    // ---------- «Что играет» и «Студия» ----------

    private bool AnyRegistered() => _live.Values.Any(l => l.Registered);

    private async Task MediaLoopAsync()
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(1));
        try
        {
            while (await timer.WaitForNextTickAsync(_stop.Token))
                if (AnyRegistered()) await PushMediaAsync(false);
        }
        catch (OperationCanceledException) { }
    }

    /// <summary>Опросить сессии и разослать media: при любом изменении, а пока играет — каждую секунду (позиция).</summary>
    private async Task PushMediaAsync(bool force)
    {
        var media = Context.Media;
        if (media is null || !AnyRegistered()) return;
        try
        {
            await _mediaGate.WaitAsync(_stop.Token);
            try
            {
                var st = await media.PollAsync(_stop.Token);
                string sig = st is null ? "" :
                    $"{st.TrackKey}|{st.CoverKey}|{st.Info.Playing}|{st.Info.CanPrev}{st.Info.CanNext}{st.Info.CanPlayPause}{st.Info.CanSeek}|{(int)st.Info.Duration}"
                    + (st.Info.Playing ? "" : "|" + (int)st.Info.Position);
                var changed = force || sig != _mediaSignature;
                _mediaSignature = sig;
                if (!changed && !(st?.Info.Playing ?? false)) return;
                foreach (var l in _live.Values.Where(l => l.Registered))
                    Send(l, l.Session.BuildMedia(st), false);
            }
            finally { _mediaGate.Release(); }
        }
        catch (OperationCanceledException) { }
        catch (Exception e) { _log.Warn("Медиа: " + e.Message); }
    }

    private async Task StudioLoopAsync()
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(30));
        try
        {
            while (await timer.WaitForNextTickAsync(_stop.Token))
                if (AnyRegistered()) await RefreshStudioAsync();
        }
        catch (OperationCanceledException) { }
    }

    private async Task RefreshStudioAsync()
    {
        var studio = Context.Studio;
        if (studio is null) return;
        try
        {
            var snap = await studio.RefreshAsync(_stop.Token);
            var json = ProtocolSession.BuildStudio(snap);
            foreach (var l in _live.Values.Where(l => l.Registered))
                Send(l, json, false);
        }
        catch (OperationCanceledException) { }
        catch (Exception e) { _log.Warn("Студия: " + e.Message); FileLog.Crash("studio", e); }
    }

    /// <summary>Телефон вошёл: сразу свежие media и (если данные старше 10 с) studio.</summary>
    private async Task OnPhoneEnteredAsync()
    {
        await PushMediaAsync(true);
        var last = Context.Studio?.Last;
        if (Context.Studio is not null && (last is null || DateTimeOffset.UtcNow - last.At > TimeSpan.FromSeconds(10)))
            await RefreshStudioAsync();
    }

    private string AudioSignature()
    {
        var s = _audio.GetState();
        return string.Join("|", s.Devices.Select(d => d.Id + "=" + d.Name)) + "#" + s.Current + "#" + s.Volume + "#" + s.Muted;
    }

    private Task BroadcastCatalogAsync()
    {
        foreach (var l in _live.Values.Where(l => l.Registered))
        {
            try { Send(l, l.Session.BuildCatalog(), false); } catch { }
        }
        return Task.CompletedTask;
    }

    private void BroadcastAudio()
    {
        foreach (var l in _live.Values.Where(l => l.Registered))
        {
            try { Send(l, l.Session.BuildAudio(), false); } catch { }
        }
    }

    private void OnDevicesChanged()
    {
        // Отозванные телефоны отключаем сразу.
        foreach (var l in _live.Values)
        {
            if (l.Session.DeviceId is not null && !Context.Devices.Exists(l.Session.DeviceId))
            {
                _log.Info($"{l.Ip}: телефон отозван, соединение закрыто");
                l.Cts.Cancel();
                try { l.Ws.Abort(); } catch { }
            }
        }
    }

    public async ValueTask DisposeAsync()
    {
        _stop.Cancel();
        foreach (var l in _live.Values) { l.Cts.Cancel(); try { l.Ws.Abort(); } catch { } }
        if (_app is not null)
        {
            try { await _app.StopAsync(TimeSpan.FromSeconds(3)); } catch { }
            await _app.DisposeAsync();
        }
    }
}
