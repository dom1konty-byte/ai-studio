using System.Net;
using System.Text.Json;

namespace PkPanel.Agent.Core;

/// <summary>Всё, что нужно сессии протокола. Собирается один раз в агенте.</summary>
public sealed class AgentContext
{
    public required string AgentName { get; init; }
    public required string AgentVersion { get; init; }
    public required PinManager Pin { get; init; }
    public required DeviceStore Devices { get; init; }
    public required AuthLimiter Limiter { get; init; }
    public required ConfirmationManager Confirmations { get; init; }
    public required TileCatalog Tiles { get; init; }
    public required IAudioController Audio { get; init; }
    public required IPowerController Power { get; init; }
    public required ITileLauncher Launcher { get; init; }
    /// <summary>SHA-256 от DER сертификата сервера, hex нижнего регистра без двоеточий (64 символа). Нужен для проверки cb в pair.</summary>
    public required string CertSha256Hex { get; init; }
    /// <summary>«Что играет». Нет — команды media_* отвечают unsupported.</summary>
    public MediaService? Media { get; init; }
    /// <summary>«Студия». Нет — сообщение studio не отправляется.</summary>
    public StudioService? Studio { get; init; }
    public IAgentLog Log { get; init; } = NullLog.Instance;
    public TimeProvider Time { get; init; } = TimeProvider.System;
}

public sealed class SessionOutput
{
    public List<string> Messages { get; } = new();
    public bool Close { get; set; }
    /// <summary>Действия, которые хозяин выполняет ПОСЛЕ того, как Messages реально ушли (сон, выключение: ответ result должен дойти раньше).</summary>
    public List<Action> AfterSend { get; } = new();

    public void RunAfterSend()
    {
        foreach (var a in AfterSend.ToList()) a();
        AfterSend.Clear();
    }
}

/// <summary>Один WebSocket-клиент: hello → (auth | pair) → команды. Без сети: на входе строка, на выходе строки.</summary>
public sealed class ProtocolSession
{
    public const int MaxMessageChars = 65_536;
    private const int MaxPairAttempts = 5;
    private const int MaxCommandsPerSecond = 30;

    internal static readonly JsonSerializerOptions Json = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    private readonly AgentContext _ctx;
    private readonly string _ip;
    private readonly string _nonce = AgentCrypto.NewNonce();
    private bool _authAttempted;
    private int _pairAttempts;
    private readonly Queue<DateTimeOffset> _cmdTimes = new();

    public ProtocolSession(AgentContext ctx, IPAddress remote)
    {
        _ctx = ctx;
        _ip = IpFilter.Key(remote);
    }

    public string Nonce => _nonce;
    public bool IsAuthenticated => DeviceId is not null;
    public string? DeviceId { get; private set; }

    /// <summary>Первое сообщение (hello). Если IP заблокирован — закрыть без ответа.</summary>
    public SessionOutput Start()
    {
        var o = new SessionOutput();
        if (_ctx.Limiter.IsBlocked(_ip))
        {
            _ctx.Log.Warn($"{_ip}: IP заблокирован, соединение закрыто");
            o.Close = true;
            return o;
        }
        o.Messages.Add(Ser(new { t = "hello", proto = Discovery.ProtocolVersion, agent = _ctx.AgentVersion, name = _ctx.AgentName, nonce = _nonce }));
        return o;
    }

    public SessionOutput Handle(string text)
    {
        var o = new SessionOutput();
        if (text is null || text.Length > MaxMessageChars) { Reject(o, "message_too_large"); return o; }
        if (_ctx.Limiter.IsBlocked(_ip)) { o.Close = true; return o; }

        JsonDocument doc;
        try { doc = JsonDocument.Parse(text, new JsonDocumentOptions { MaxDepth = 8 }); }
        catch (JsonException) { _ctx.Log.Warn($"{_ip}: не JSON"); Reject(o, "bad_json"); return o; }

        using (doc)
        {
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("t", out var tEl) || tEl.ValueKind != JsonValueKind.String)
            {
                Reject(o, "bad_message");
                return o;
            }
            var t = tEl.GetString();
            if (!IsAuthenticated)
            {
                switch (t)
                {
                    case "auth": HandleAuth(root, o); break;
                    case "pair": HandlePair(root, o); break;
                    default:
                        _ctx.Log.Warn($"{_ip}: сообщение «{Trunc(t)}» до входа");
                        Reject(o, "unauthorized");
                        break;
                }
                return o;
            }

            switch (t)
            {
                case "cmd": HandleCommand(root, o); break;
                case "auth": case "pair":
                    Reject(o, "already_authenticated");
                    break;
                default:
                    _ctx.Log.Warn($"{_ip}: неизвестный тип «{Trunc(t)}»");
                    o.Messages.Add(Ser(new { t = "error", error = "unknown_type" }));
                    break;
            }
        }
        return o;
    }

    private void Reject(SessionOutput o, string error)
    {
        o.Messages.Add(Ser(new { t = "error", error }));
        o.Close = true;
    }

    private void HandleAuth(JsonElement root, SessionOutput o)
    {
        if (_authAttempted) { Reject(o, "unauthorized"); return; }
        _authAttempted = true;
        var mac = Str(root, "mac");
        var device = Str(root, "device");
        var id = _ctx.Devices.Authenticate(_nonce, mac);
        if (id is null)
        {
            var blocked = _ctx.Limiter.RegisterFailure(_ip);
            _ctx.Log.Warn($"{_ip}: неверный вход (device={Trunc(device)}){(blocked ? ", IP заблокирован на 10 минут" : "")}");
            Reject(o, "auth_failed");
            return;
        }
        _ctx.Limiter.RegisterSuccess(_ip);
        DeviceId = id;
        _ctx.Log.Info($"{_ip}: вход «{_ctx.Devices.NameOf(id)}»");
        o.Messages.Add(Ser(new { t = "authed" }));
        o.Messages.Add(BuildCatalog());
        AddEntryMessages(o);
    }

    private void HandlePair(JsonElement root, SessionOutput o)
    {
        _pairAttempts++;
        var pin = Str(root, "pin");
        var res = _ctx.Pin.Verify(pin, _ip, Str(root, "cb"), _ctx.CertSha256Hex);
        if (res != PinResult.Ok)
        {
            var blocked = _ctx.Limiter.RegisterFailure(_ip);
            _ctx.Log.Warn($"{_ip}: сопряжение отклонено ({res}){(blocked ? ", IP заблокирован на 10 минут" : "")}");
            var err = res switch
            {
                PinResult.Wrong => "bad_pin",
                PinResult.Burned => "pin_burned",
                PinResult.Expired => "pin_expired",
                _ => "pairing_closed",
            };
            o.Messages.Add(Ser(new { t = "error", error = err }));
            if (res != PinResult.Wrong || _pairAttempts >= MaxPairAttempts || blocked) o.Close = true;
            return;
        }
        var paired = _ctx.Devices.Pair(Str(root, "device"));
        if (paired is null)
        {
            _ctx.Log.Warn($"{_ip}: достигнут лимит телефонов");
            Reject(o, "too_many_devices");
            return;
        }
        _ctx.Limiter.RegisterSuccess(_ip);
        DeviceId = paired.Value.Id;
        _ctx.Log.Info($"{_ip}: новый телефон «{_ctx.Devices.NameOf(paired.Value.Id)}»");
        o.Messages.Add(Ser(new { t = "paired", token = paired.Value.Token }));
        o.Messages.Add(BuildCatalog());
        AddEntryMessages(o);
    }

    private void HandleCommand(JsonElement root, SessionOutput o)
    {
        if (DeviceId is null || !_ctx.Devices.Exists(DeviceId))
        {
            _ctx.Log.Warn($"{_ip}: телефон отозван");
            Reject(o, "revoked");
            return;
        }

        long? n = root.TryGetProperty("n", out var nEl) && nEl.ValueKind == JsonValueKind.Number && nEl.TryGetInt64(out var nv) ? nv : null;
        if (n is null) { o.Messages.Add(Result(null, false, "bad_args")); return; }

        var now = _ctx.Time.GetUtcNow();
        while (_cmdTimes.Count > 0 && now - _cmdTimes.Peek() > TimeSpan.FromSeconds(1)) _cmdTimes.Dequeue();
        if (_cmdTimes.Count >= MaxCommandsPerSecond) { o.Messages.Add(Result(n, false, "rate_limited")); return; }
        _cmdTimes.Enqueue(now);

        var parsed = CommandParser.Parse(root);
        if (parsed.Command is null)
        {
            _ctx.Log.Warn($"{_ip}: команда отклонена ({parsed.Error}): {Trunc(Str(root, "action"))}");
            o.Messages.Add(Result(n, false, parsed.Error));
            return;
        }

        try
        {
            Execute(parsed.Command, n.Value, o);
        }
        catch (Exception e)
        {
            _ctx.Log.Warn($"{_ip}: ошибка выполнения {parsed.Command.GetType().Name}: {e.Message}");
            o.Messages.Add(Result(n, false, "failed"));
        }
    }

    private void Execute(AgentCommand cmd, long n, SessionOutput o)
    {
        switch (cmd)
        {
            case VolumeSetCommand v:
                _ctx.Audio.SetVolume(v.Value);
                o.Messages.Add(Result(n, true, null));
                break;
            case VolumeMuteCommand m:
                _ctx.Audio.SetMuted(m.Muted);
                o.Messages.Add(Result(n, true, null));
                break;
            case AudioDeviceNextCommand:
                _ctx.Audio.NextDevice();
                o.Messages.Add(Result(n, true, null));
                o.Messages.Add(BuildAudio());
                break;
            case AudioDeviceSetCommand s:
                if (!_ctx.Audio.GetState().Devices.Any(d => d.Id == s.Id))
                {
                    _ctx.Log.Warn($"{_ip}: audio_device_set с неизвестным id");
                    o.Messages.Add(Result(n, false, "unknown_device"));
                    break;
                }
                _ctx.Audio.SetDevice(s.Id);
                o.Messages.Add(Result(n, true, null));
                o.Messages.Add(BuildAudio());
                break;
            case LockCommand:
                _ctx.Power.Lock();
                o.Messages.Add(Result(n, true, null));
                break;
            case PowerRequestCommand p:
            {
                var nonce = _ctx.Confirmations.Issue(DeviceId!, p.Action);
                o.Messages.Add(Ser(new { t = "confirm", n, nonce, ttl = ConfirmationManager.TtlSeconds }));
                break;
            }
            case PowerConfirmCommand c:
            {
                var key = _ctx.Devices.GetKey(DeviceId!);
                if (key is null || !_ctx.Confirmations.Consume(DeviceId!, c.Action, c.Nonce, c.Mac, key))
                {
                    _ctx.Log.Warn($"{_ip}: неверное подтверждение {c.Action}");
                    o.Messages.Add(Result(n, false, "confirm_failed"));
                    break;
                }
                // Сначала ответ, потом действие: после сна/выключения отвечать будет некому.
                o.Messages.Add(Result(n, true, null));
                _ctx.Log.Info($"{_ip}: {c.Action} будет выполнен после отправки ответа");
                var action = c.Action;
                o.AfterSend.Add(() =>
                {
                    try { if (action == "sleep") _ctx.Power.Sleep(); else _ctx.Power.Shutdown(); }
                    catch (Exception e) { _ctx.Log.Warn($"{_ip}: {action} не выполнен: {e.Message}"); }
                });
                break;
            }
            case MediaCommand mc:
            {
                if (_ctx.Media is null) { o.Messages.Add(Result(n, false, "unsupported")); break; }
                var err = _ctx.Media.TryCommand(mc.Action);
                if (err is not null) _ctx.Log.Warn($"{_ip}: медиа-команда {mc.Action} отклонена: {err}");
                o.Messages.Add(Result(n, err is null, err));
                break;
            }
            case TileOpenCommand t:
            {
                var tile = _ctx.Tiles.Find(t.Id);
                if (tile is null)
                {
                    _ctx.Log.Warn($"{_ip}: tile_open с неизвестным id");
                    o.Messages.Add(Result(n, false, "unknown_tile"));
                    break;
                }
                var err = TileValidator.Validate(tile, _ctx.Tiles.Probe);
                if (err is not null)
                {
                    _ctx.Log.Warn($"{_ip}: плитка «{tile.Id}» не открыта: {err}");
                    o.Messages.Add(Result(n, false, "tile_unavailable"));
                    break;
                }
                _ctx.Launcher.Open(tile);
                o.Messages.Add(Result(n, true, null));
                break;
            }
        }
    }

    /// <summary>catalog: плитки (с иконками) и текущее состояние звука. Рассылается при входе и при смене плиток; изменения звука идут сообщением audio.</summary>
    public string BuildCatalog()
    {
        var a = _ctx.Audio.GetState();
        return Ser(new
        {
            t = "catalog",
            tiles = _ctx.Tiles.Tiles.Select(x => new { x.Id, x.Name, x.Kind, x.IconPng, Available = TileValidator.IsAvailable(x, _ctx.Tiles.Probe) }).ToList(),
            audio = AudioBody(a),
        });
    }

    /// <summary>{t:"audio", volume, muted, current, devices:[{id,name}]} — малое сообщение при любом изменении звука.</summary>
    public string BuildAudio()
    {
        var a = _ctx.Audio.GetState();
        return Ser(new
        {
            t = "audio",
            volume = a.Volume,
            muted = a.Muted,
            current = a.Current,
            devices = a.Devices.Select(d => new { d.Id, d.Name }).ToList(),
        });
    }

    private static object AudioBody(AudioState a) => new
    {
        devices = a.Devices.Select(d => new { d.Id, d.Name }).ToList(),
        current = a.Current,
        volume = a.Volume,
        muted = a.Muted,
    };

    private string? _sentCoverKey;
    private readonly object _mediaLock = new();

    /// <summary>media и (если уже есть данные) studio сразу после входа.</summary>
    private void AddEntryMessages(SessionOutput o)
    {
        if (_ctx.Media is not null) o.Messages.Add(BuildMedia(_ctx.Media.Current));
        if (_ctx.Studio?.Last is { } snap) o.Messages.Add(BuildStudio(snap));
    }

    /// <summary>
    /// {t:"media", media:{...}|null}. Поле coverPng есть, только когда этому телефону ещё не слали обложку
    /// этой дорожки (смена дорожки или обложка появилась позже); значение null — обложки нет.
    /// </summary>
    public string BuildMedia(MediaState? m)
    {
        if (m is null)
        {
            lock (_mediaLock) _sentCoverKey = null;
            return Ser(new { t = "media", media = (object?)null });
        }
        var dict = new Dictionary<string, object?>
        {
            ["title"] = m.Info.Title, ["artist"] = m.Info.Artist, ["app"] = m.Info.App, ["playing"] = m.Info.Playing,
            ["position"] = m.Info.Position, ["duration"] = m.Info.Duration,
            ["canPrev"] = m.Info.CanPrev, ["canNext"] = m.Info.CanNext, ["canPlayPause"] = m.Info.CanPlayPause, ["canSeek"] = m.Info.CanSeek,
        };
        lock (_mediaLock)
        {
            if (_sentCoverKey != m.CoverKey) { dict["coverPng"] = m.CoverPng; _sentCoverKey = m.CoverKey; }
        }
        return Ser(new { t = "media", media = dict });
    }

    public static string BuildStudio(StudioSnapshot s)
    {
        var gh = new Dictionary<string, object?> { ["ok"] = s.Gh.Ok };
        if (s.Gh.Error is not null) gh["error"] = s.Gh.Error;
        gh["runs"] = s.Gh.Runs;
        return Ser(new { t = "studio", gh, projects = s.Projects, sessions = s.Sessions, accounts = s.Accounts ?? Array.Empty<AccountLimits>() });
    }

    public static string BuildStats(StatsSnapshot s) =>
        Ser(new { t = "stats", cpu = s.Cpu, gpu = s.Gpu, ram = s.Ram, disks = s.Disks, net = s.Net });

    private static string Result(long? n, bool ok, string? error) => Ser(new { t = "result", n, ok, error });
    private static string Ser(object o) => JsonSerializer.Serialize(o, Json);
    private static string? Str(JsonElement e, string name) =>
        e.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
    private static string Trunc(string? s) => s is null ? "" : LogText.Escape(s.Length > 40 ? s[..40] : s);
}
