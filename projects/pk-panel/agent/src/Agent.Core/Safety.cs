using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;

namespace PkPanel.Agent.Core;

/// <summary>Безопасный текст для журнала: управляющие символы экранируются, длина ограничена.</summary>
public static class LogText
{
    public const int MaxLength = 1000;

    public static string Escape(string? s)
    {
        if (string.IsNullOrEmpty(s)) return "";
        var sb = new StringBuilder(Math.Min(s.Length, MaxLength) + 8);
        foreach (var c in s)
        {
            if (sb.Length >= MaxLength) { sb.Append('…'); break; }
            switch (c)
            {
                case '\n': sb.Append("\\n"); break;
                case '\r': sb.Append("\\r"); break;
                case '\t': sb.Append("\\t"); break;
                case '\\': sb.Append("\\\\"); break;
                default:
                    if (char.IsControl(c) || (int)c is 0x2028 or 0x2029) sb.Append("\\u").Append(((int)c).ToString("x4"));
                    else sb.Append(c);
                    break;
            }
        }
        return sb.ToString();
    }
}

/// <summary>Не больше N записей в журнал за окно. Лишние отбрасываются, число пропущенных сообщается в следующем окне.</summary>
public sealed class LogThrottle
{
    private readonly TimeProvider _time;
    private readonly int _max;
    private readonly TimeSpan _window;
    private readonly object _lock = new();
    private DateTimeOffset _start;
    private int _count;
    private int _suppressed;

    public LogThrottle(int maxPerWindow = 40, TimeSpan? window = null, TimeProvider? time = null)
    {
        _max = maxPerWindow; _window = window ?? TimeSpan.FromSeconds(10); _time = time ?? TimeProvider.System;
    }

    /// <summary>true — писать. reportSuppressed &gt; 0 — перед записью добавить строку «пропущено N записей».</summary>
    public bool TryAcquire(out int reportSuppressed)
    {
        lock (_lock)
        {
            var now = _time.GetUtcNow();
            reportSuppressed = 0;
            if (now - _start >= _window || now < _start)
            {
                _start = now; _count = 0;
                reportSuppressed = _suppressed; _suppressed = 0;
            }
            if (_count >= _max) { _suppressed++; return false; }
            _count++;
            return true;
        }
    }
}

/// <summary>Не чаще одного раза за интервал на ключ (например, ответ на UDP-поиск: 1 в секунду на IP).</summary>
public sealed class RateGate
{
    private readonly TimeProvider _time;
    private readonly TimeSpan _interval;
    private readonly object _lock = new();
    private readonly Dictionary<string, DateTimeOffset> _last = new();

    public RateGate(TimeSpan interval, TimeProvider? time = null) { _interval = interval; _time = time ?? TimeProvider.System; }

    public bool Allow(string key)
    {
        lock (_lock)
        {
            var now = _time.GetUtcNow();
            if (_last.TryGetValue(key, out var t) && now >= t && now - t < _interval) return false;
            if (_last.Count > 500)
                foreach (var k in _last.Where(p => now - p.Value >= _interval || now < p.Value).Select(p => p.Key).ToList()) _last.Remove(k);
            _last[key] = now;
            return true;
        }
    }
}

/// <summary>
/// Лимиты соединений: всего, с одного IP и отдельно — ещё не вошедших (неавторизованных).
/// Вошёл — соединение больше не считается неавторизованным.
/// </summary>
public sealed class ConnectionGate
{
    public const int MaxTotal = 12, MaxPerIp = 4, MaxUnauthTotal = 8, MaxUnauthPerIp = 2;

    private sealed record Entry(string Ip, bool Authenticated);

    private readonly object _lock = new();
    private readonly Dictionary<Guid, Entry> _entries = new();

    public bool TryEnter(Guid id, string ip)
    {
        lock (_lock)
        {
            if (_entries.Count >= MaxTotal) return false;
            if (_entries.Values.Count(e => e.Ip == ip) >= MaxPerIp) return false;
            if (_entries.Values.Count(e => !e.Authenticated) >= MaxUnauthTotal) return false;
            if (_entries.Values.Count(e => !e.Authenticated && e.Ip == ip) >= MaxUnauthPerIp) return false;
            _entries[id] = new Entry(ip, false);
            return true;
        }
    }

    public void MarkAuthenticated(Guid id)
    {
        lock (_lock) { if (_entries.TryGetValue(id, out var e)) _entries[id] = e with { Authenticated = true }; }
    }

    public void Leave(Guid id)
    {
        lock (_lock) { _entries.Remove(id); }
    }

    public int Count { get { lock (_lock) return _entries.Count; } }
}

/// <summary>IPv4-адрес интерфейса и его маска.</summary>
public sealed record SubnetInfo(IPAddress Address, IPAddress Mask);

/// <summary>Подсети активных сетевых интерфейсов. В Agent.Win — NetworkInterface, в тестах — подделка.</summary>
public interface INetworkInfo
{
    IReadOnlyList<SubnetInfo> GetSubnets();
}

/// <summary>
/// Пускает только свою сеть: адрес из частных диапазонов (IpFilter) И из подсети одного из активных интерфейсов,
/// плюс 127/8 и ::1. Список подсетей обновляется раз в несколько секунд.
/// </summary>
public sealed class LocalNetFilter
{
    private readonly INetworkInfo _info;
    private readonly TimeProvider _time;
    private readonly TimeSpan _ttl;
    private readonly object _lock = new();
    private IReadOnlyList<SubnetInfo> _subnets = Array.Empty<SubnetInfo>();
    private DateTimeOffset _loaded = DateTimeOffset.MinValue;

    public LocalNetFilter(INetworkInfo info, TimeProvider? time = null, TimeSpan? ttl = null)
    {
        _info = info; _time = time ?? TimeProvider.System; _ttl = ttl ?? TimeSpan.FromSeconds(5);
    }

    public bool IsAllowed(IPAddress? address)
    {
        if (!IpFilter.IsAllowed(address)) return false;
        var a = address!;
        if (a.AddressFamily == AddressFamily.InterNetworkV6)
        {
            if (!a.IsIPv4MappedToIPv6) return IPAddress.IPv6Loopback.Equals(a);
            a = a.MapToIPv4();
        }
        if (IPAddress.IsLoopback(a)) return true;
        return Subnets().Any(s => InSubnet(a, s.Address, s.Mask));
    }

    private IReadOnlyList<SubnetInfo> Subnets()
    {
        lock (_lock)
        {
            var now = _time.GetUtcNow();
            if (now - _loaded >= _ttl || now < _loaded)
            {
                try { _subnets = _info.GetSubnets(); }
                catch (Exception) { /* оставляем прежний список */ }
                _loaded = now;
            }
            return _subnets;
        }
    }

    /// <summary>Адрес в подсети (адрес интерфейса + маска). Нулевая или дырявая маска не принимается.</summary>
    public static bool InSubnet(IPAddress addr, IPAddress net, IPAddress mask)
    {
        if (addr.AddressFamily != AddressFamily.InterNetwork || net.AddressFamily != AddressFamily.InterNetwork || mask.AddressFamily != AddressFamily.InterNetwork) return false;
        var a = addr.GetAddressBytes(); var n = net.GetAddressBytes(); var m = mask.GetAddressBytes();
        if (PrefixLength(m) is not > 0) return false;
        for (var i = 0; i < 4; i++)
            if ((a[i] & m[i]) != (n[i] & m[i])) return false;
        return true;
    }

    /// <summary>Длина префикса маски или null, если маска не из подряд идущих единиц.</summary>
    public static int? PrefixLength(byte[] mask)
    {
        var bits = 0; var seenZero = false;
        foreach (var b in mask)
            for (var i = 7; i >= 0; i--)
            {
                var one = (b >> i & 1) == 1;
                if (one) { if (seenZero) return null; bits++; } else seenZero = true;
            }
        return bits;
    }
}

/// <summary>Какие сетевые интерфейсы считаются настоящими (для скорости сети): без Hyper-V, VPN, виртуальных и петли.</summary>
public static class PhysicalAdapter
{
    private static readonly string[] BadWords =
    {
        "virtual", "hyper-v", "vethernet", "vmware", "vmnet", "virtualbox", "vbox", "tap-", "tap ", "wintun", "wireguard",
        "vpn", "tunnel", "loopback", "pseudo", "bluetooth", "npcap", "teredo", "isatap", "6to4", "wi-fi direct",
    };

    public static bool IsPhysical(NetworkInterfaceType type, string? name, string? description)
    {
        var okType = type is NetworkInterfaceType.Ethernet or NetworkInterfaceType.Ethernet3Megabit or NetworkInterfaceType.FastEthernetT
            or NetworkInterfaceType.FastEthernetFx or NetworkInterfaceType.GigabitEthernet or NetworkInterfaceType.Wireless80211
            or NetworkInterfaceType.Wman or NetworkInterfaceType.Wwanpp or NetworkInterfaceType.Wwanpp2;
        if (!okType) return false;
        var text = ((name ?? "") + " | " + (description ?? "")).ToLowerInvariant();
        return !BadWords.Any(text.Contains);
    }
}
