using System.Text.Json;
using System.Text.Json.Serialization;

namespace PkPanel.Agent.Core;

public sealed record DeviceInfo(string Id, string Name, DateTimeOffset CreatedUtc);

/// <summary>Сопряжённые телефоны. На диск пишется только ключ-хеш токена (devices.json), сам токен не хранится.</summary>
public sealed class DeviceStore
{
    public const int MaxDevices = 16;

    private sealed class Rec
    {
        [JsonPropertyName("id")] public string Id { get; set; } = "";
        [JsonPropertyName("name")] public string Name { get; set; } = "";
        [JsonPropertyName("keyHash")] public string KeyHash { get; set; } = "";
        [JsonPropertyName("created")] public DateTimeOffset Created { get; set; }
    }

    private sealed class FileModel
    {
        [JsonPropertyName("version")] public int Version { get; set; } = 1;
        [JsonPropertyName("devices")] public List<Rec> Devices { get; set; } = new();
    }

    private readonly string? _path;
    private readonly TimeProvider _time;
    private readonly IAgentLog _log;
    private readonly object _lock = new();
    private List<Rec> _devices = new();

    public event Action? Changed;

    public DeviceStore(string? path = null, TimeProvider? time = null, IAgentLog? log = null)
    {
        _path = path;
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
            if (m?.Devices is not null)
                _devices = m.Devices.Where(d => !string.IsNullOrEmpty(d.Id) && AgentCrypto.FromBase64Url(d.KeyHash) is { Length: 32 }).ToList();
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
        File.WriteAllText(tmp, JsonSerializer.Serialize(new FileModel { Devices = _devices }, new JsonSerializerOptions { WriteIndented = true }));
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
                KeyHash = AgentCrypto.Base64Url(AgentCrypto.KeyFromToken(token)),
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
                var key = AgentCrypto.FromBase64Url(d.KeyHash)!;
                if (AgentCrypto.MacEquals(AgentCrypto.Mac(key, nonce), mac)) found = d.Id;
            }
            return found;
        }
    }

    public byte[]? GetKey(string id)
    {
        lock (_lock)
        {
            var d = _devices.FirstOrDefault(x => x.Id == id);
            return d is null ? null : AgentCrypto.FromBase64Url(d.KeyHash);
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
