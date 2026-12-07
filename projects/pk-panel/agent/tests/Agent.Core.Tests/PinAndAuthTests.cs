using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public class PinTests
{
    [Fact]
    public void SixDigits()
    {
        var p = new PinManager();
        for (int i = 0; i < 50; i++) Assert.Matches("^[0-9]{6}$", p.Open());
    }

    [Fact]
    public void ClosedBeforeOpen() => Assert.Equal(PinResult.Closed, new PinManager().Verify("123456"));

    [Fact]
    public void CorrectPinIsSingleUse()
    {
        var p = new PinManager();
        var pin = p.Open();
        Assert.Equal(PinResult.Ok, p.Verify(pin));
        Assert.Equal(PinResult.Closed, p.Verify(pin));
    }

    [Fact]
    public void ExpiresAfterTwoMinutes()
    {
        var t = new FakeTime(); var p = new PinManager(t);
        var pin = p.Open();
        t.Advance(TimeSpan.FromSeconds(119));
        Assert.NotNull(p.Current);
        t.Advance(TimeSpan.FromSeconds(2));
        Assert.Null(p.Current);
        Assert.Equal(PinResult.Expired, p.Verify(pin));
    }

    [Fact]
    public void ClosedWindowRejects()
    {
        var p = new PinManager(); var pin = p.Open(); p.Close();
        Assert.Equal(PinResult.Closed, p.Verify(pin));
    }

    [Fact]
    public void FiveWrongBurnsPin()
    {
        var p = new PinManager(); var pin = p.Open();
        var wrong = pin == "000000" ? "111111" : "000000";
        for (int i = 0; i < 4; i++) Assert.Equal(PinResult.Wrong, p.Verify(wrong));
        Assert.Equal(PinResult.Burned, p.Verify(wrong));
        Assert.Equal(PinResult.Burned, p.Verify(pin)); // верный PIN уже не работает
    }

    [Theory]
    [InlineData(null)] [InlineData("")] [InlineData("12345")] [InlineData("1234567")] [InlineData("abcdef")] [InlineData("12 456")]
    public void MalformedIsWrong(string? bad)
    {
        var p = new PinManager(); p.Open();
        Assert.Equal(PinResult.Wrong, p.Verify(bad));
    }
}

public class LimiterTests
{
    [Fact]
    public void TenFailuresBlockForTenMinutes()
    {
        var t = new FakeTime(); var l = new AuthLimiter(t);
        for (int i = 0; i < 9; i++) Assert.False(l.RegisterFailure("1.2.3.4"));
        Assert.False(l.IsBlocked("1.2.3.4"));
        Assert.True(l.RegisterFailure("1.2.3.4"));
        Assert.True(l.IsBlocked("1.2.3.4"));
        Assert.False(l.IsBlocked("1.2.3.5"));
        t.Advance(TimeSpan.FromMinutes(9));
        Assert.True(l.IsBlocked("1.2.3.4"));
        t.Advance(TimeSpan.FromMinutes(2));
        Assert.False(l.IsBlocked("1.2.3.4"));
    }

    [Fact]
    public void SlowFailuresDoNotBlock()
    {
        var t = new FakeTime(); var l = new AuthLimiter(t);
        for (int i = 0; i < 40; i++) { Assert.False(l.RegisterFailure("9.9.9.9")); t.Advance(TimeSpan.FromSeconds(10)); }
    }
}

public class DeviceStoreTests
{
    [Fact]
    public void StoresOnlyHashNotToken()
    {
        var path = Path.Combine(Path.GetTempPath(), "pk-" + Guid.NewGuid() + ".json");
        try
        {
            var s = new DeviceStore(path);
            var (_, token) = s.Pair("Phone")!.Value;
            var file = File.ReadAllText(path);
            Assert.DoesNotContain(token, file);
            Assert.Contains(AgentCrypto.Base64Url(AgentCrypto.KeyFromToken(token)), file);
            // перезагрузка работает
            var s2 = new DeviceStore(path);
            Assert.Single(s2.List());
            var mac = AgentCrypto.Mac(AgentCrypto.KeyFromToken(token), "nonce1");
            Assert.NotNull(s2.Authenticate("nonce1", mac));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void WrongMacAndWrongNonceFail()
    {
        var s = new DeviceStore();
        var (_, token) = s.Pair("P")!.Value;
        var key = AgentCrypto.KeyFromToken(token);
        Assert.Null(s.Authenticate("n1", AgentCrypto.Mac(key, "other")));
        Assert.Null(s.Authenticate("n1", AgentCrypto.Mac(AgentCrypto.KeyFromToken("bad"), "n1")));
        Assert.Null(s.Authenticate("n1", null));
        Assert.Null(s.Authenticate("n1", "short"));
        Assert.NotNull(s.Authenticate("n1", AgentCrypto.Mac(key, "n1")));
    }

    [Fact]
    public void RevokeRemovesAccess()
    {
        var s = new DeviceStore();
        var (id, token) = s.Pair("P")!.Value;
        var mac = AgentCrypto.Mac(AgentCrypto.KeyFromToken(token), "n");
        Assert.True(s.Revoke(id));
        Assert.Null(s.Authenticate("n", mac));
    }

    [Fact]
    public void DeviceLimit()
    {
        var s = new DeviceStore();
        for (int i = 0; i < DeviceStore.MaxDevices; i++) Assert.NotNull(s.Pair("p"));
        Assert.Null(s.Pair("p"));
    }

    [Fact]
    public void NameSanitized()
    {
        Assert.Equal("Телефон", DeviceStore.SanitizeName("\n\t"));
        Assert.Equal(40, DeviceStore.SanitizeName(new string('a', 100)).Length);
    }

    [Fact]
    public void TokensAreRandom() => Assert.NotEqual(AgentCrypto.NewToken(), AgentCrypto.NewToken());
}
