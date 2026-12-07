using System.Text.Json;

namespace PkPanel.Agent.Core;

public abstract record AgentCommand;
public sealed record VolumeSetCommand(int Value) : AgentCommand;
public sealed record VolumeMuteCommand(bool Muted) : AgentCommand;
public sealed record AudioDeviceNextCommand : AgentCommand;
public sealed record AudioDeviceSetCommand(string Id) : AgentCommand;
public sealed record LockCommand : AgentCommand;
/// <summary>Первый шаг: sleep или shutdown. Выполняется только после подтверждения.</summary>
public sealed record PowerRequestCommand(string Action) : AgentCommand;
public sealed record PowerConfirmCommand(string Action, string Nonce, string Mac) : AgentCommand;
public sealed record TileOpenCommand(string Id) : AgentCommand;
public sealed record MediaCommand(MediaAction Action) : AgentCommand;

public sealed record CommandParseResult(AgentCommand? Command, string? Error)
{
    public static CommandParseResult Ok(AgentCommand c) => new(c, null);
    public static CommandParseResult Fail(string e) => new(null, e);
}

/// <summary>Белый список действий. Всё, чего здесь нет, отклоняется.</summary>
public static class CommandParser
{
    public const string UnknownAction = "unknown_action";
    public const string BadArgs = "bad_args";

    /// <param name="msg">Весь объект сообщения {t:"cmd", n, action, args, [nonce, mac]}.</param>
    public static CommandParseResult Parse(JsonElement msg)
    {
        if (!msg.TryGetProperty("action", out var a) || a.ValueKind != JsonValueKind.String) return CommandParseResult.Fail(UnknownAction);
        var action = a.GetString()!;

        // Допустимые поля верхнего уровня.
        var topAllowed = new HashSet<string> { "t", "n", "action", "args" };
        if (action is "shutdown_confirm" or "sleep_confirm") { topAllowed.Add("nonce"); topAllowed.Add("mac"); }
        foreach (var p in msg.EnumerateObject())
            if (!topAllowed.Contains(p.Name)) return CommandParseResult.Fail(BadArgs);

        JsonElement args = default;
        var hasArgs = msg.TryGetProperty("args", out args) && args.ValueKind != JsonValueKind.Null;
        if (hasArgs && args.ValueKind != JsonValueKind.Object) return CommandParseResult.Fail(BadArgs);

        bool Only(params string[] keys) =>
            !hasArgs || args.EnumerateObject().All(p => keys.Contains(p.Name));
        bool Exactly(params string[] keys) =>
            hasArgs && args.EnumerateObject().Count() == keys.Length && keys.All(k => args.TryGetProperty(k, out _));
        bool NoArgs() => !hasArgs || !args.EnumerateObject().Any();

        switch (action)
        {
            case "volume_set":
                if (!Exactly("value")) return CommandParseResult.Fail(BadArgs);
                var v = args.GetProperty("value");
                if (v.ValueKind != JsonValueKind.Number || !v.TryGetInt32(out var iv) || iv < 0 || iv > 100) return CommandParseResult.Fail(BadArgs);
                return CommandParseResult.Ok(new VolumeSetCommand(iv));

            case "volume_mute":
                if (!Exactly("muted")) return CommandParseResult.Fail(BadArgs);
                var m = args.GetProperty("muted");
                if (m.ValueKind is not (JsonValueKind.True or JsonValueKind.False)) return CommandParseResult.Fail(BadArgs);
                return CommandParseResult.Ok(new VolumeMuteCommand(m.GetBoolean()));

            case "audio_device_next":
                return NoArgs() ? CommandParseResult.Ok(new AudioDeviceNextCommand()) : CommandParseResult.Fail(BadArgs);

            case "audio_device_set":
                if (!Exactly("id")) return CommandParseResult.Fail(BadArgs);
                var d = args.GetProperty("id");
                if (d.ValueKind != JsonValueKind.String) return CommandParseResult.Fail(BadArgs);
                var did = d.GetString()!;
                if (did.Length is 0 or > 200 || did.Any(char.IsControl)) return CommandParseResult.Fail(BadArgs);
                return CommandParseResult.Ok(new AudioDeviceSetCommand(did));

            case "lock":
                return NoArgs() ? CommandParseResult.Ok(new LockCommand()) : CommandParseResult.Fail(BadArgs);

            case "sleep":
            case "shutdown":
                return NoArgs() ? CommandParseResult.Ok(new PowerRequestCommand(action)) : CommandParseResult.Fail(BadArgs);

            case "shutdown_confirm":
            case "sleep_confirm":
            {
                if (hasArgs && !(Only("nonce", "mac"))) return CommandParseResult.Fail(BadArgs);
                string? nonce = Str(msg, "nonce") ?? (hasArgs ? Str(args, "nonce") : null);
                string? mac = Str(msg, "mac") ?? (hasArgs ? Str(args, "mac") : null);
                if (nonce is null || mac is null || nonce.Length != 32 || mac.Length != 64) return CommandParseResult.Fail(BadArgs);
                return CommandParseResult.Ok(new PowerConfirmCommand(action[..^"_confirm".Length], nonce, mac));
            }

            case "media_prev":
            case "media_playpause":
            case "media_next":
            case "media_seek_fwd20":
            case "media_seek_back20":
                MediaService.TryParseAction(action, out var mediaAction);
                return NoArgs() ? CommandParseResult.Ok(new MediaCommand(mediaAction)) : CommandParseResult.Fail(BadArgs);

            case "tile_open":
                if (!Exactly("id")) return CommandParseResult.Fail(BadArgs);
                var t = args.GetProperty("id");
                if (t.ValueKind != JsonValueKind.String || !TileValidator.IsValidId(t.GetString())) return CommandParseResult.Fail(BadArgs);
                return CommandParseResult.Ok(new TileOpenCommand(t.GetString()!));

            default:
                return CommandParseResult.Fail(UnknownAction);
        }
    }

    private static string? Str(JsonElement obj, string name) =>
        obj.ValueKind == JsonValueKind.Object && obj.TryGetProperty(name, out var e) && e.ValueKind == JsonValueKind.String ? e.GetString() : null;
}

/// <summary>Одноразовые nonce для подтверждения выключения и сна.</summary>
public sealed class ConfirmationManager
{
    public const int TtlSeconds = 15;
    private const int MaxPending = 64;

    private sealed record Pending(string DeviceId, string Action, DateTimeOffset Expires);

    private readonly TimeProvider _time;
    private readonly object _lock = new();
    private readonly Dictionary<string, Pending> _pending = new();

    public ConfirmationManager(TimeProvider? time = null) => _time = time ?? TimeProvider.System;

    public string Issue(string deviceId, string action)
    {
        lock (_lock)
        {
            var now = _time.GetUtcNow();
            foreach (var k in _pending.Where(p => p.Value.Expires <= now).Select(p => p.Key).ToList()) _pending.Remove(k);
            if (_pending.Count >= MaxPending) _pending.Remove(_pending.OrderBy(p => p.Value.Expires).First().Key);
            var nonce = AgentCrypto.NewNonce();
            _pending[nonce] = new Pending(deviceId, action, now.AddSeconds(TtlSeconds));
            return nonce;
        }
    }

    /// <summary>Проверить и погасить nonce. Любая попытка гасит nonce (одна попытка).</summary>
    public bool Consume(string deviceId, string action, string nonce, string mac, byte[] key)
    {
        Pending? p;
        lock (_lock)
        {
            if (!_pending.Remove(nonce, out p)) return false;
        }
        if (p.Expires <= _time.GetUtcNow()) return false;
        if (p.DeviceId != deviceId || p.Action != action) return false;
        return AgentCrypto.MacEquals(AgentCrypto.Mac(key, action + ":" + nonce), mac);
    }
}
