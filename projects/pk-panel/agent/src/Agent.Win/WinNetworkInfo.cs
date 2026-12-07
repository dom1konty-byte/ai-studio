using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

/// <summary>IPv4-подсети активных интерфейсов (Up, не Loopback) для LocalNetFilter.</summary>
internal sealed class WinNetworkInfo : INetworkInfo
{
    public IReadOnlyList<SubnetInfo> GetSubnets()
    {
        var list = new List<SubnetInfo>();
        foreach (var n in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (n.OperationalStatus != OperationalStatus.Up || n.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
            foreach (var u in n.GetIPProperties().UnicastAddresses)
            {
                if (u.Address.AddressFamily != AddressFamily.InterNetwork || u.IPv4Mask is null) continue;
                list.Add(new SubnetInfo(u.Address, u.IPv4Mask));
            }
        }
        return list;
    }
}
