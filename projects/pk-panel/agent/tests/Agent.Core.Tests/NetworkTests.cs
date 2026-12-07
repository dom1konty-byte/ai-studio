using System.Net;
using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public class IpFilterTests
{
    [Theory]
    [InlineData("10.0.0.1")] [InlineData("10.255.255.255")]
    [InlineData("172.16.0.1")] [InlineData("172.31.255.255")]
    [InlineData("192.168.0.10")] [InlineData("127.0.0.1")] [InlineData("127.5.5.5")]
    [InlineData("::1")] [InlineData("::ffff:192.168.1.5")]
    public void Allows(string ip) => Assert.True(IpFilter.IsAllowed(IPAddress.Parse(ip)));

    [Theory]
    [InlineData("8.8.8.8")] [InlineData("172.15.255.255")] [InlineData("172.32.0.1")]
    [InlineData("192.169.0.1")] [InlineData("11.0.0.1")] [InlineData("169.254.1.1")]
    [InlineData("100.64.0.1")] [InlineData("0.0.0.0")] [InlineData("255.255.255.255")]
    [InlineData("fe80::1")] [InlineData("fd00::1")] [InlineData("2001:db8::1")]
    [InlineData("::ffff:8.8.8.8")] [InlineData("::")]
    public void Denies(string ip) => Assert.False(IpFilter.IsAllowed(IPAddress.Parse(ip)));

    [Fact] public void NullDenied() => Assert.False(IpFilter.IsAllowed(null));

    [Fact]
    public void OriginHeaderRejected()
    {
        Assert.True(IpFilter.HasOrigin(new[] { "https://evil.example" }));
        Assert.True(IpFilter.HasOrigin(new[] { "" }));
        Assert.False(IpFilter.HasOrigin(Array.Empty<string>()));
    }
}

public class DiscoveryTests
{
    [Fact]
    public void RepliesToExactRequest()
    {
        var r = Discovery.BuildReply("PKPANEL_DISCOVER 1", "abc", "PC", 47800)!;
        var j = Env.J(r);
        Assert.Equal("abc", j.GetProperty("agentId").GetString());
        Assert.Equal(47800, j.GetProperty("port").GetInt32());
        Assert.False(j.TryGetProperty("proto", out _)); // ничего лишнего
        Assert.Equal("PC", j.GetProperty("name").GetString());
    }

    [Theory]
    [InlineData("")] [InlineData("PKPANEL_DISCOVER 2")] [InlineData("hello")] [InlineData(null)]
    public void IgnoresOthers(string? req) => Assert.Null(Discovery.BuildReply(req, "a", "PC", 1));
}
