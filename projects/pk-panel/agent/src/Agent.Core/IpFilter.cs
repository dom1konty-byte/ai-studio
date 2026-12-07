using System.Net;
using System.Net.Sockets;

namespace PkPanel.Agent.Core;

/// <summary>Только своя сеть: 10/8, 172.16/12, 192.168/16, 127/8 и ::1. Остальное (в том числе другой IPv6) — отказ.</summary>
public static class IpFilter
{
    public static bool IsAllowed(IPAddress? address)
    {
        if (address is null) return false;
        if (address.AddressFamily == AddressFamily.InterNetworkV6)
        {
            if (address.IsIPv4MappedToIPv6) address = address.MapToIPv4();
            else return IPAddress.IPv6Loopback.Equals(address);
        }
        if (address.AddressFamily != AddressFamily.InterNetwork) return false;
        var b = address.GetAddressBytes();
        if (b.Length != 4) return false;
        if (b[0] == 10) return true;
        if (b[0] == 127) return true;
        if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true;
        if (b[0] == 192 && b[1] == 168) return true;
        return false;
    }

    /// <summary>Заголовок Origin есть — запрос из браузера, отклоняем.</summary>
    public static bool HasOrigin(IEnumerable<string> originHeaderValues) => originHeaderValues.Any();

    public static string Key(IPAddress address)
    {
        if (address.IsIPv4MappedToIPv6) address = address.MapToIPv4();
        return address.ToString();
    }
}
