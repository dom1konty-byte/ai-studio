using System.Net;
using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public class PairingUriTests
{
    private static readonly string Fp = new('a', 64);

    [Fact]
    public void Build_FixedOrder()
    {
        var s = PairingUri.Build("abc123", new[] { "192.168.1.5", "10.0.0.2" }, 47800, Fp.ToUpperInvariant(), "123 456", "PC");
        Assert.Equal($"pkpanel://pair?v=1&a=abc123&h=192.168.1.5,10.0.0.2&p=47800&f={Fp}&n=123456&name=PC", s);
    }

    [Fact]
    public void Build_EscapesName()
    {
        var s = PairingUri.Build("a", new[] { "10.0.0.2" }, 1, Fp, "000000", "Мой ПК & «дом»=1?#");
        var name = s[(s.IndexOf("&name=", StringComparison.Ordinal) + 6)..];
        Assert.DoesNotContain("&", name); Assert.DoesNotContain("#", name); Assert.DoesNotContain("?", name);
        Assert.DoesNotContain(" ", name);
        Assert.Equal("Мой ПК & «дом»=1?#", Uri.UnescapeDataString(name));
        Assert.True(Uri.TryCreate(s, UriKind.Absolute, out var u) && u.Scheme == "pkpanel");
    }

    [Fact]
    public void Build_TruncatesLongNameWithoutBreakingSurrogates()
    {
        var s = PairingUri.Build("a", new[] { "10.0.0.2" }, 1, Fp, "000000", new string('x', 31) + "😀😀");
        var name = Uri.UnescapeDataString(s[(s.IndexOf("&name=", StringComparison.Ordinal) + 6)..]);
        Assert.Equal(new string('x', 31), name);
        Assert.True(s.Length <= PairingUri.MaxLength);
    }

    [Fact]
    public void Build_StripsControlChars()
    {
        var s = PairingUri.Build("a", new[] { "10.0.0.2" }, 1, Fp, "000000", "A\r\nB\0");
        Assert.EndsWith("&name=AB", s);
    }

    [Theory]
    [InlineData("", "10.0.0.2", 1, "000000")]
    [InlineData("a", "::1", 1, "000000")]
    [InlineData("a", "10.0.0.2&x=1", 1, "000000")]
    [InlineData("a", "10.0.0.2", 0, "000000")]
    [InlineData("a", "10.0.0.2", 70000, "000000")]
    [InlineData("a", "10.0.0.2", 1, "12345")]
    [InlineData("a", "10.0.0.2", 1, "12345a")]
    public void Build_RejectsBadInput(string id, string host, int port, string pin)
        => Assert.ThrowsAny<ArgumentException>(() => PairingUri.Build(id, new[] { host }, port, Fp, pin, "x"));

    [Fact]
    public void Build_RejectsBadFingerprintAndHostCount()
    {
        Assert.Throws<ArgumentException>(() => PairingUri.Build("a", new[] { "10.0.0.2" }, 1, "abc", "000000", "x"));
        Assert.Throws<ArgumentException>(() => PairingUri.Build("a", Array.Empty<string>(), 1, Fp, "000000", "x"));
        Assert.Throws<ArgumentException>(() => PairingUri.Build("a", new[] { "10.0.0.1", "10.0.0.2", "10.0.0.3", "10.0.0.4" }, 1, Fp, "000000", "x"));
    }

    [Fact]
    public void Build_LengthWithinQrLimit()
    {
        var s = PairingUri.Build(new string('f', 32), new[] { "192.168.100.200", "192.168.100.201", "192.168.100.202" }, 47800, Fp, "123456", new string('Ж', 32));
        Assert.True(s.Length <= PairingUri.MaxLength, s.Length.ToString());
    }

    [Fact]
    public void PickHosts_FiltersDedupesAndLimits()
    {
        var m = IPAddress.Parse("255.255.255.0");
        SubnetInfo S(string a) => new(IPAddress.Parse(a), m);
        var hosts = PairingUri.PickHosts(new[] { S("127.0.0.1"), S("169.254.1.1"), S("8.8.8.8"), S("192.168.1.5"), S("192.168.1.5"), S("10.0.0.2"), S("172.16.0.3"), S("172.16.0.4") });
        Assert.Equal(new[] { "192.168.1.5", "10.0.0.2", "172.16.0.3" }, hosts);
    }
}
