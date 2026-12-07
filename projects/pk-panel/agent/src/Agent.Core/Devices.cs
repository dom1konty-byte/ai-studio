using System.Text.Json;
using System.Text.Json.Serialization;

namespace PkPanel.Agent.Core;

public sealed record DeviceInfo(string Id, string Name, DateTimeOffset CreatedUtc);

/// <summary>Защита ключей телефонов на диске. В Windows — DPAPI (LocalMachine); в тестах — подделка.</summary>
public interface IKeyProtector
{
    string Protect(byte[] key);
    /// <summary>null — не удалось расшифровать.</summary>
    byte[]? Unprotect(string stored);
}

/// <summary>
/// Сопряжённые телефоны. На диск пишется только ключ HMAC (SHA-256 от токена), сам токен не хранится.
/// Поле «key» в devices.json защищено IKeyProtector (DPAPI LocalMachine) и лежит в папке с доступом только у SYSTEM и администраторов.
/// Старое поле «keyHash» (открытое значение) читается и при первой записи заменяется защищённым «key».
/// </summary>
public sealed class DeviceStore
{
    public const int MaxDevices = 16;

    private sealed class Rec
    {
        [JsonPropertyName("id")] public string Id { get; set; } = "";
        [JsonPropertyName("name")] public string Name { get; set; } = "";
        /// <summary>Ключ HMAC. Новый формат: защищённая строка; без протектора — base64url.</summary>
        [JsonPropertyName("key")] public string? Key { get; set; }
        /// <summary>Старый формат: открытый ключ base64url.</summary>
        [JsonPropertyName("keyHash")] public string? LegacyKeyHash { get; set; }
        [JsonIgnore] public byte[]? KeyBytes { get; set; }
        [JsonPropertyName("created")] public DateTimeOffset Created { get; set; }
    }

    private sealed class FileModel
    {
        [JsonPropertyName("version")] public int Version { get; set; } = 1;
        [JsonPropertyName("devices")] public List<Rec> Devices { get; set; } = new();
    }

    private readonly string? _path;
    private readonly IKeyProtector? _protector;
    private readonly TimeProvider _time;
    private readonly IAgentLog _log;
    private readonly object _lock = new();
    private List<Rec> _devices = new();

    public event Action? Changed;

    public DeviceStore(string? path = null, TimeProvider? time = null, IAgentLog? log = null, IKeyProtector? protector = null)
    {
        _path = path;
        _protector = protector;
        _time = time ?? TimeProvider.System;
        _log = log ?? NullLog.Instance;
        Load();
    }

    private void Load()
    {
        if (_path is null || !File.Exists(_path)) return;
        try
        {
            var m = JsonSerializer.Deserialize<FileModel>(File.ReadAllText(_path));
            if (m?.Devices is null) return;
            var needResave = false;
            var list = new List<Rec>();
            foreach (var d in m.Devices)
            {
                if (string.IsNullOrEmpty(d.Id)) continue;
                byte[]? key;
                if (!string.IsNullOrEmpty(d.Key))
                    key = _protector is not null ? _protector.Unprotect(d.Key) : AgentCrypto.FromBase64Url(d.Key);
                else
                {
                    key = d.LegacyKeyHash is null ? null : AgentCrypto.FromBase64Url(d.LegacyKeyHash);
                    if (key is { Length: 32 } && _protector is not null) needResave = true; // открытый ключ → защищённый
                }
                if (key is not { Length: 32 }) { _log.Warn($"devices.json: ключ телефона {LogText.Escape(d.Id)} не читается, запись пропущена"); continue; }
                d.KeyBytes = key;
                list.Add(d);
            }
            _devices = list;
            if (needResave) Save();
        }
        catch (Exception e) when (e is JsonException or IOException)
        {
            _log.Warn("devices.json не читается: " + e.Message);
        }
    }

    private void Save()
    {
        if (_path is null) return;
        var dir = Path.GetDirectoryName(_path);
        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
        var tmp = _path + ".tmp";
        foreach (var d in _devices)
        {
            d.Key = _protector is not null ? _protector.Protect(d.KeyBytes!) : AgentCrypto.Base64Url(d.KeyBytes!);
            d.LegacyKeyHash = null;
        }
        File.WriteAllText(tmp, JsonSerializer.Serialize(new FileModel { Devices = _devices }, new JsonSerializerOptions { WriteIndented = true, DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull }));
        File.Move(tmp, _path, true);
    }

    public static string SanitizeName(string? name)
    {
        var s = new string((name ?? "").Where(c => !char.IsControl(c)).ToArray()).Trim();
        if (s.Length > 40) s = s[..40];
        return s.Length == 0 ? "Телефон" : s;
    }

    /// <summary>Создать устройство, вернуть id и токен (токен показывается телефону один раз). null — достигнут лимит.</summary>
    public (string Id, string Token)? Pair(string? deviceName)
    {
        lock (_lock)
        {
            if (_devices.Count >= MaxDevices) return null;
            var token = AgentCrypto.NewToken();
            var rec = new Rec
            {
                Id = AgentCrypto.NewId(),
                Name = SanitizeName(deviceName),
                KeyBytes = AgentCrypto.KeyFromToken(token),
                Created = _time.GetUtcNow(),
            };
            _devices.Add(rec);
            Save();
            Changed?.Invoke();
            return (rec.Id, token);
        }
    }

    /// <summary>Проверить ответ на challenge. Возвращает id устройства или null.</summary>
    public string? Authenticate(string nonce, string? mac)
    {
        if (string.IsNullOrEmpty(mac) || mac.Length != 64) return null;
        lock (_lock)
        {
            string? found = null;
            foreach (var d in _devices) // перебираем все без раннего выхода
            {
                if (AgentCrypto.MacEquals(AgentCrypto.Mac(d.KeyBytes!, nonce), mac)) found = d.Id;
            }
            return found;
        }
    }

    public byte[]? GetKey(string id)
    {
        lock (_lock)
        {
            var d = _devices.FirstOrDefault(x => x.Id == id);
            return d?.KeyBytes?.ToArray();
        }
    }

    public bool Exists(string id)
    {
        lock (_lock) { return _devices.Any(x => x.Id == id); }
    }

    public string? NameOf(string id)
    {
        lock (_lock) { return _devices.FirstOrDefault(x => x.Id == id)?.Name; }
    }

    public IReadOnlyList<DeviceInfo> List()
    {
        lock (_lock) { return _devices.Select(d => new DeviceInfo(d.Id, d.Name, d.Created)).ToList(); }
    }

    public bool Revoke(string id)
    {
        lock (_lock)
        {
            var n = _devices.RemoveAll(d => d.Id == id);
            if (n == 0) return false;
            Save();
        }
        Changed?.Invoke();
        return true;
    }

    public void RevokeAll()
    {
        lock (_lock) { _devices.Clear(); Save(); }
        Changed?.Invoke();
    }
}
