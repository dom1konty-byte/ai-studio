using System.Net;
using System.Net.Sockets;
using System.Text;

namespace PkPanel.Agent.Core;

/// <summary>
/// Строка для QR-кода сопряжения:
/// <c>pkpanel://pair?v=1&amp;a=&lt;agentId&gt;&amp;h=&lt;ip1,ip2&gt;&amp;p=&lt;port&gt;&amp;f=&lt;sha256 hex lower&gt;&amp;n=&lt;pin&gt;&amp;name=&lt;имя ПК&gt;</c>.
/// Порядок параметров фиксирован. Телефон берёт отпечаток из QR и принимает только этот сертификат.
/// </summary>
public static class PairingUri
{
    public const int MaxHosts = 3;
    public const int MaxNameChars = 32;
    public const int MaxLength = 512;

    /// <summary>До 3 разных адресов IPv4 из своей сети (IpFilter), без loopback, в порядке интерфейсов.</summary>
    public static IReadOnlyList<string> PickHosts(IEnumerable<SubnetInfo> subnets)
    {
        var list = new List<string>();
        foreach (var s in subnets)
        {
            var a = s.Address;
            if (a.AddressFamily != AddressFamily.InterNetwork || IPAddress.IsLoopback(a) || !IpFilter.IsAllowed(a)) continue;
            var text = a.ToString();
            if (!list.Contains(text)) list.Add(text);
            if (list.Count == MaxHosts) break;
        }
        return list;
    }

    public static string Build(string agentId, IReadOnlyList<string> hosts, int port, string certSha256, string pin, string? name)
    {
        if (string.IsNullOrWhiteSpace(agentId)) throw new ArgumentException("agentId пуст", nameof(agentId));
        if (hosts.Count is 0 or > MaxHosts) throw new ArgumentException("нужно от 1 до 3 адресов", nameof(hosts));
        foreach (var h in hosts)
            if (!IPAddress.TryParse(h, out var ip) || ip.AddressFamily != AddressFamily.InterNetwork || ip.ToString() != h)
                throw new ArgumentException("адрес не IPv4: " + h, nameof(hosts));
        if (port is < 1 or > 65535) throw new ArgumentOutOfRangeException(nameof(port));
        var fp = (certSha256 ?? "").Trim().ToLowerInvariant();
        if (fp.Length != 64 || !fp.All(c => c is (>= '0' and <= '9') or (>= 'a' and <= 'f')))
            throw new ArgumentException("отпечаток: 64 символа hex", nameof(certSha256));
        var digits = (pin ?? "").Replace(" ", "");
        if (digits.Length != 6 || !digits.All(char.IsAsciiDigit)) throw new ArgumentException("PIN: 6 цифр", nameof(pin));

        var sb = new StringBuilder("pkpanel://pair?v=1");
        sb.Append("&a=").Append(Uri.EscapeDataString(agentId));
        sb.Append("&h=").Append(string.Join(",", hosts));   // запятая и точки в h не экранируются
        sb.Append("&p=").Append(port);
        sb.Append("&f=").Append(fp);
        sb.Append("&n=").Append(digits);
        sb.Append("&name=").Append(Uri.EscapeDataString(Trim(name)));
        var result = sb.ToString();
        if (result.Length > MaxLength) throw new InvalidOperationException("строка QR длиннее " + MaxLength);
        return result;
    }

    /// <summary>Имя ПК: без управляющих символов, до 32 символов (суррогатные пары не режем).</summary>
    private static string Trim(string? name)
    {
        var clean = new string((name ?? "").Where(c => !char.IsControl(c)).ToArray()).Trim();
        if (clean.Length <= MaxNameChars) return clean;
        var cut = MaxNameChars;
        if (char.IsHighSurrogate(clean[cut - 1])) cut--;
        return clean[..cut];
    }
}
