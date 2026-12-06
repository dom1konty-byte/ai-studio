using System.Collections.Concurrent;
using System.Net;
using System.Net.WebSockets;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text;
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
    public const string Version = "1.0.0";
    private const int MaxSessions = 8;
    private const int MaxPerIp = 4;

    private sealed class LiveSession
    {
        public Guid Id = Guid.NewGuid();
        public required WebSocket Ws;
        public required ProtocolSession Session;
        public required string Ip;
        public DateTimeOffset Since = DateTimeOffset.UtcNow;
        public SemaphoreSlim SendLock = new(1, 1);
        public CancellationTokenSource Cts = new();
        public volatile bool Registered;
    }

    private static readonly UTF8Encoding StrictUtf8 = new(false, true);

    private readonly IAgentLog _log;
    private readonly ISensorProvider _sensors;
    private readonly IAudioController _audio;
    private readonly ConcurrentDictionary<Guid, LiveSession> _live = new();
    private readonly CancellationTokenSource _stop = new();
    private WebApplication? _app;
    private string _audioSignature = "";

    public AgentContext Context { get; }
    public AgentSettings Settings { get; }
    public X509Certificate2 Certificate { get; }
    public string CertFingerprint { get; }

    public event Action? ConnectionsChanged;

    public AgentHost(AgentSettings settings, AgentContext ctx, ISensorProvider sensors, IAudioController audio,
        X509Certificate2 cert, IAgentLog log)
    {
        Settings = settings; Context = ctx; _sensors = sensors; _audio = audio; Certificate = cert; _log = log;
        CertFingerprint = CertificateStore.Fingerprint(cert);
        ctx.Tiles.Changed += () => _ = BroadcastCatalogAsync();
        ctx.Devices.Changed += OnDevicesChanged;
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
                    if (!IpFilter.IsAllowed(ep?.Address))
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
    }

    private async Task HandleRequestAsync(HttpContext http)
    {
        var ip = http.Connection.RemoteIpAddress;
        if (!IpFilter.IsAllowed(ip)) { http.Response.StatusCode = 403; return; }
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
        if (_live.Count >= MaxSessions || _live.Values.Count(l => l.Ip == ipKey) >= MaxPerIp)
        {
            _log.Warn($"{ipKey}: слишком много соединений");
            http.Response.StatusCode = 503;
            return;
        }

        using var ws = await http.WebSockets.AcceptWebSocketAsync();
        var live = new LiveSession { Ws = ws, Session = new ProtocolSession(Context, ip!), Ip = ipKey };
        _live[live.Id] = live;
        try { await RunSessionAsync(live, http.RequestAborted); }
        catch (Exception e) when (e is OperationCanceledException or WebSocketException or IOException) { }
        catch (Exception e) { _log.Warn($"{ipKey}: сбой сессии: {e.Message}"); FileLog.Crash("session", e); }
        finally
        {
            _live.TryRemove(live.Id, out _);
            live.Cts.Cancel();
            ConnectionsChanged?.Invoke();
            try { ws.Abort(); } catch { }
        }
    }

    private async Task RunSessionAsync(LiveSession live, CancellationToken requestAborted)
    {
        using var link = CancellationTokenSource.CreateLinkedTokenSource(live.Cts.Token, requestAborted, _stop.Token);
        link.CancelAfter(TimeSpan.FromSeconds(10)); // на вход — 10 секунд
        var ct = link.Token;

        var start = live.Session.Start();
        if (!await SendAllAsync(live, start, ct)) return;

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
            if (!await SendAllAsync(live, o, ct)) return;
            if (o.Close) { await CloseAsync(live, WebSocketCloseStatus.PolicyViolation, "closed"); return; }

            if (!wasAuth && live.Session.IsAuthenticated)
            {
                live.Registered = true;
                link.CancelAfter(Timeout.InfiniteTimeSpan); // вошли — таймаут входа снят
                ConnectionsChanged?.Invoke();
            }
        }
    }

    private async Task<bool> SendAllAsync(LiveSession live, SessionOutput o, CancellationToken ct)
    {
        foreach (var m in o.Messages)
            if (!await SendAsync(live, m, false, ct)) return false;
        if (o.Close && o.Messages.Count == 0) { await CloseAsync(live, WebSocketCloseStatus.PolicyViolation, "closed"); return false; }
        return true;
    }

    private async Task<bool> SendAsync(LiveSession live, string text, bool dropIfBusy, CancellationToken ct = default)
    {
        if (dropIfBusy) { if (!await live.SendLock.WaitAsync(0, CancellationToken.None)) return true; }
        else
        {
            try { await live.SendLock.WaitAsync(ct); } catch (OperationCanceledException) { return false; }
        }
        try
        {
            if (live.Ws.State != WebSocketState.Open) return false;
            using var cts = CancellationTokenSource.CreateLinkedTokenSource(live.Cts.Token);
            cts.CancelAfter(TimeSpan.FromSeconds(5));
            await live.Ws.SendAsync(Encoding.UTF8.GetBytes(text), WebSocketMessageType.Text, true, cts.Token);
            return true;
        }
        catch { live.Cts.Cancel(); return false; }
        finally { live.SendLock.Release(); }
    }

    private static async Task CloseAsync(LiveSession live, WebSocketCloseStatus status, string reason)
    {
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
                string json;
                try { json = ProtocolSession.BuildStats(_sensors.Read()); }
                catch (Exception e) { _log.Warn("Датчики: " + e.Message); continue; }
                foreach (var l in _live.Values.Where(l => l.Registered))
                    _ = SendAsync(l, json, true);
            }
        }
        catch (OperationCanceledException) { }
    }

    private async Task AudioWatchLoopAsync()
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(2));
        try
        {
            _audioSignature = AudioSignature();
            while (await timer.WaitForNextTickAsync(_stop.Token))
            {
                var sig = AudioSignature();
                if (sig == _audioSignature) continue;
                _audioSignature = sig;
                await BroadcastCatalogAsync();
            }
        }
        catch (OperationCanceledException) { }
    }

    private string AudioSignature()
    {
        var s = _audio.GetState();
        return string.Join("|", s.Devices.Select(d => d.Id + "=" + d.Name)) + "#" + s.Current + "#" + s.Volume + "#" + s.Muted;
    }

    private async Task BroadcastCatalogAsync()
    {
        foreach (var l in _live.Values.Where(l => l.Registered))
        {
            try { await SendAsync(l, l.Session.BuildCatalog(), false, _stop.Token); } catch { }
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
        ConnectionsChanged?.Invoke();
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
