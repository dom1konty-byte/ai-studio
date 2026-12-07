using System.Net;
using System.Text.Json;
using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public class PairCallbackTests
{
    private static readonly string Fp = string.Concat(Enumerable.Repeat("ab", 32));

    [Fact]
    public void MatchesPhoneVector()
    {
        var cb = AgentCrypto.PairCallback("123456", Fp);
        Assert.Equal("00916d626b1e3e4d27a2c058586b72f6a9c84a3e9f05849a96af9283db5b2d53", cb);
        Assert.StartsWith("00916d62", cb);
        Assert.EndsWith("5b2d53", cb);
    }

    [Fact]
    public void SessionAcceptsCorrectCb()
    {
        var e = new Env(); var s = e.NewSession(); s.Start();
        var pin = e.Pin.Open();
        var o = s.Handle($$"""{"t":"pair","pin":"{{pin}}","cb":"{{Env.Cb(pin)}}","device":"P"}""");
        Assert.Equal("paired", Env.Type(o.Messages[0]));
    }

    [Theory]
    [InlineData(null)] [InlineData("")] [InlineData("00916d62")] [InlineData("zz")]
    public void SessionRejectsMissingOrWrongCb(string? cb)
    {
        var e = new Env(); var s = e.NewSession(); s.Start();
        var pin = e.Pin.Open();
        var cbPart = cb is null ? "" : $$""","cb":"{{cb}}" """;
        var o = s.Handle($$"""{"t":"pair","pin":"{{pin}}"{{cbPart}},"device":"P"}""");
        Assert.Equal("bad_pin", Env.J(o.Messages[0]).GetProperty("error").GetString());
        Assert.Empty(e.Devices.List());
    }

    [Fact]
    public void CbForOtherCertificateIsRejected()
    {
        var e = new Env(); var s = e.NewSession(); s.Start();
        var pin = e.Pin.Open();
        var other = AgentCrypto.PairCallback(pin, new string('c', 64)); // телефон видел чужой сертификат (MITM)
        var o = s.Handle($$"""{"t":"pair","pin":"{{pin}}","cb":"{{other}}","device":"P"}""");
        Assert.Equal("bad_pin", Env.J(o.Messages[0]).GetProperty("error").GetString());
    }
}

public class PinLimitTests
{
    [Fact]
    public void FiveFailuresFromOneIpBlockOnlyThatIp()
    {
        var p = new PinManager();
        var pin = p.Open();
        var wrong = pin == "000000" ? "111111" : "000000";
        for (var i = 0; i < 4; i++) Assert.Equal(PinResult.Wrong, p.Verify(wrong, "1.1.1.1"));
        Assert.Equal(PinResult.Burned, p.Verify(wrong, "1.1.1.1"));
        Assert.Equal(PinResult.Burned, p.Verify(pin, "1.1.1.1"));   // этому IP даже верный не помогает
        Assert.Equal(PinResult.Ok, p.Verify(pin, "2.2.2.2"));       // другому — PIN ещё жив
    }

    [Fact]
    public void TwentyFailuresInTotalBurnPinForEveryone()
    {
        var p = new PinManager();
        var pin = p.Open();
        var wrong = pin == "000000" ? "111111" : "000000";
        PinResult last = PinResult.Wrong;
        for (var i = 0; i < PinManager.MaxFailuresTotal; i++) last = p.Verify(wrong, "10.0.0." + i); // у каждого IP по одной ошибке
        Assert.Equal(PinResult.Burned, last);
        Assert.Equal(PinResult.Burned, p.Verify(pin, "9.9.9.9"));
    }

    [Fact]
    public void WrongCbCountsAsFailure()
    {
        var p = new PinManager();
        var pin = p.Open();
        for (var i = 0; i < 4; i++) Assert.Equal(PinResult.Wrong, p.Verify(pin, "1.1.1.1", "bad", Env.CertHex));
        Assert.Equal(PinResult.Burned, p.Verify(pin, "1.1.1.1", "bad", Env.CertHex));
    }

    [Fact]
    public void OpenResetsCounters()
    {
        var p = new PinManager();
        var pin = p.Open();
        for (var i = 0; i < 5; i++) p.Verify("x", "1.1.1.1");
        var pin2 = p.Open();
        Assert.Equal(PinResult.Ok, p.Verify(pin2, "1.1.1.1"));
    }
}

public class ConnectionGateTests
{
    [Fact]
    public void UnauthenticatedHaveOwnLimit()
    {
        var g = new ConnectionGate();
        var ids = Enumerable.Range(0, 3).Select(_ => Guid.NewGuid()).ToList();
        Assert.True(g.TryEnter(ids[0], "1.1.1.1"));
        Assert.True(g.TryEnter(ids[1], "1.1.1.1"));
        Assert.False(g.TryEnter(Guid.NewGuid(), "1.1.1.1"));   // 2 неавторизованных с IP
        Assert.True(g.TryEnter(ids[2], "2.2.2.2"));
        Assert.False(g.TryEnter(Guid.NewGuid(), "3.3.3.3"));   // 3 неавторизованных всего
        g.MarkAuthenticated(ids[0]);
        Assert.True(g.TryEnter(Guid.NewGuid(), "3.3.3.3"));    // освободилось место
    }

    [Fact]
    public void AuthenticatedLimitedByTotalAndPerIp()
    {
        var g = new ConnectionGate();
        var list = new List<Guid>();
        for (var i = 0; i < ConnectionGate.MaxPerIp; i++)
        {
            var id = Guid.NewGuid(); Assert.True(g.TryEnter(id, "1.1.1.1")); g.MarkAuthenticated(id); list.Add(id);
        }
        Assert.False(g.TryEnter(Guid.NewGuid(), "1.1.1.1"));
        g.Leave(list[0]);
        Assert.True(g.TryEnter(Guid.NewGuid(), "1.1.1.1"));
    }
}

public class LocalNetFilterTests
{
    private sealed class FakeNet : INetworkInfo
    {
        public List<SubnetInfo> Subnets { get; } = new();
        public bool Throw;
        public IReadOnlyList<SubnetInfo> GetSubnets() => Throw ? throw new InvalidOperationException() : Subnets.ToList();
    }

    private static SubnetInfo Sn(string a, string m) => new(IPAddress.Parse(a), IPAddress.Parse(m));

    [Fact]
    public void OnlyActiveInterfaceSubnetsAndLoopback()
    {
        var net = new FakeNet(); net.Subnets.Add(Sn("192.168.1.10", "255.255.255.0"));
        var f = new LocalNetFilter(net, new FakeTime());
        Assert.True(f.IsAllowed(IPAddress.Parse("192.168.1.77")));
        Assert.False(f.IsAllowed(IPAddress.Parse("192.168.2.77")));   // частная, но не своя подсеть
        Assert.False(f.IsAllowed(IPAddress.Parse("10.0.0.5")));
        Assert.False(f.IsAllowed(IPAddress.Parse("8.8.8.8")));
        Assert.True(f.IsAllowed(IPAddress.Parse("127.0.0.1")));
        Assert.True(f.IsAllowed(IPAddress.Parse("127.5.5.5")));
        Assert.True(f.IsAllowed(IPAddress.IPv6Loopback));
        Assert.True(f.IsAllowed(IPAddress.Parse("192.168.1.77").MapToIPv6()));
        Assert.False(f.IsAllowed(null));
    }

    [Fact]
    public void WidePublicInterfaceDoesNotOpenPublicAddresses()
    {
        var net = new FakeNet(); net.Subnets.Add(Sn("8.8.8.1", "255.0.0.0"));
        var f = new LocalNetFilter(net, new FakeTime());
        Assert.False(f.IsAllowed(IPAddress.Parse("8.8.8.8"))); // не частный адрес — не пускаем в любом случае
    }

    [Fact]
    public void ZeroOrBrokenMaskIsIgnored()
    {
        var net = new FakeNet(); net.Subnets.Add(Sn("192.168.1.10", "0.0.0.0")); net.Subnets.Add(Sn("10.0.0.1", "255.0.255.0"));
        var f = new LocalNetFilter(net, new FakeTime());
        Assert.False(f.IsAllowed(IPAddress.Parse("192.168.9.9")));
        Assert.False(f.IsAllowed(IPAddress.Parse("10.5.0.9")));
    }

    [Fact]
    public void ListRefreshesAfterTtlAndSurvivesErrors()
    {
        var net = new FakeNet(); var t = new FakeTime();
        var f = new LocalNetFilter(net, t, TimeSpan.FromSeconds(5));
        Assert.False(f.IsAllowed(IPAddress.Parse("192.168.1.77")));
        net.Subnets.Add(Sn("192.168.1.10", "255.255.255.0"));
        Assert.False(f.IsAllowed(IPAddress.Parse("192.168.1.77"))); // ещё кеш
        t.Advance(TimeSpan.FromSeconds(6));
        Assert.True(f.IsAllowed(IPAddress.Parse("192.168.1.77")));
        net.Throw = true; t.Advance(TimeSpan.FromSeconds(6));
        Assert.True(f.IsAllowed(IPAddress.Parse("192.168.1.77"))); // прежний список
    }

    [Fact]
    public void PrefixLength()
    {
        Assert.Equal(24, LocalNetFilter.PrefixLength(new byte[] { 255, 255, 255, 0 }));
        Assert.Null(LocalNetFilter.PrefixLength(new byte[] { 255, 0, 255, 0 }));
    }
}

public class SafetyTests
{
    [Fact]
    public void LogEscapesControlCharsAndLimitsLength()
    {
        Assert.Equal("a\\nb\\r\\t\\u001b[31m", LogText.Escape("a\nb\r\t\u001b[31m"));
        Assert.Equal("\\\\", LogText.Escape("\\"));
        Assert.True(LogText.Escape(new string('x', 5000)).Length <= LogText.MaxLength + 1);
        Assert.Equal("", LogText.Escape(null));
    }

    [Fact]
    public void LogThrottleLimitsAndReportsSuppressed()
    {
        var t = new FakeTime(); var th = new LogThrottle(3, TimeSpan.FromSeconds(10), t);
        for (var i = 0; i < 3; i++) Assert.True(th.TryAcquire(out _));
        Assert.False(th.TryAcquire(out _)); Assert.False(th.TryAcquire(out _));
        t.Advance(TimeSpan.FromSeconds(11));
        Assert.True(th.TryAcquire(out var sup));
        Assert.Equal(2, sup);
    }

    [Fact]
    public void RateGateAllowsOncePerIntervalPerKey()
    {
        var t = new FakeTime(); var g = new RateGate(TimeSpan.FromSeconds(1), t);
        Assert.True(g.Allow("a")); Assert.False(g.Allow("a")); Assert.True(g.Allow("b"));
        t.Advance(TimeSpan.FromSeconds(1));
        Assert.True(g.Allow("a"));
    }

    [Fact]
    public void PhysicalAdapterFilter()
    {
        var eth = System.Net.NetworkInformation.NetworkInterfaceType.Ethernet;
        Assert.True(PhysicalAdapter.IsPhysical(eth, "Ethernet", "Realtek PCIe GbE"));
        Assert.False(PhysicalAdapter.IsPhysical(eth, "vEthernet (WSL)", "Hyper-V Virtual Ethernet Adapter"));
        Assert.False(PhysicalAdapter.IsPhysical(System.Net.NetworkInformation.NetworkInterfaceType.Loopback, "lo", ""));
        Assert.False(PhysicalAdapter.IsPhysical(eth, "Ethernet 2", "TAP-Windows Adapter V9"));
    }
}

public class DeviceKeyProtectionTests
{
    private sealed class XorProtector : IKeyProtector
    {
        public string Protect(byte[] key) => "P:" + AgentCrypto.Base64Url(key.Select(b => (byte)(b ^ 0x5a)).ToArray());
        public byte[]? Unprotect(string s) => s.StartsWith("P:") ? AgentCrypto.FromBase64Url(s[2..])?.Select(b => (byte)(b ^ 0x5a)).ToArray() : null;
    }

    [Fact]
    public void KeyIsProtectedOnDiskAndReadBack()
    {
        var path = Path.Combine(Path.GetTempPath(), "dev-" + Guid.NewGuid() + ".json");
        try
        {
            var d = new DeviceStore(path, new FakeTime(), new ListLog(), new XorProtector());
            var (_, token) = d.Pair("Phone")!.Value;
            var text = File.ReadAllText(path);
            Assert.Contains("\"key\": \"P:", text);
            Assert.DoesNotContain(AgentCrypto.Base64Url(AgentCrypto.KeyFromToken(token)), text);
            var d2 = new DeviceStore(path, new FakeTime(), new ListLog(), new XorProtector());
            Assert.Single(d2.List());
            Assert.Equal(AgentCrypto.KeyFromToken(token), d2.GetKey(d2.List()[0].Id));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void LegacyPlainKeyIsMigrated()
    {
        var path = Path.Combine(Path.GetTempPath(), "dev-" + Guid.NewGuid() + ".json");
        try
        {
            var key = AgentCrypto.KeyFromToken("tok");
            File.WriteAllText(path, $$"""{"devices":[{"id":"d1","name":"Old","keyHash":"{{AgentCrypto.Base64Url(key)}}","created":"2026-01-01T00:00:00+00:00"}]}""");
            var d = new DeviceStore(path, new FakeTime(), new ListLog(), new XorProtector());
            Assert.Equal(key, d.GetKey("d1"));
            var text = File.ReadAllText(path);
            Assert.DoesNotContain("keyHash", text);
            Assert.Contains("P:", text);
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void UnreadableKeyIsSkipped()
    {
        var path = Path.Combine(Path.GetTempPath(), "dev-" + Guid.NewGuid() + ".json");
        try
        {
            File.WriteAllText(path, """{"devices":[{"id":"d1","name":"X","key":"garbage","created":"2026-01-01T00:00:00+00:00"}]}""");
            Assert.Empty(new DeviceStore(path, new FakeTime(), new ListLog(), new XorProtector()).List());
        }
        finally { File.Delete(path); }
    }
}

public class DataMigrationTests
{
    [Fact]
    public void MovesKnownFilesAndKeepsNewerOnes()
    {
        var root = Path.Combine(Path.GetTempPath(), "mig-" + Guid.NewGuid());
        var oldD = Path.Combine(root, "old"); var newD = Path.Combine(root, "new");
        Directory.CreateDirectory(oldD); Directory.CreateDirectory(newD);
        try
        {
            File.WriteAllText(Path.Combine(oldD, "tiles.json"), "old-tiles");
            File.WriteAllText(Path.Combine(oldD, "settings.json"), "old-settings");
            File.WriteAllText(Path.Combine(oldD, "evil.exe"), "x");
            File.WriteAllText(Path.Combine(newD, "settings.json"), "new-settings");
            var n = DataMigration.Migrate(oldD, newD, new ListLog());
            Assert.Equal(1, n);
            Assert.Equal("old-tiles", File.ReadAllText(Path.Combine(newD, "tiles.json")));
            Assert.Equal("new-settings", File.ReadAllText(Path.Combine(newD, "settings.json")));
            Assert.False(File.Exists(Path.Combine(newD, "evil.exe"))); // чужие файлы не переносим
        }
        finally { Directory.Delete(root, true); }
    }

    [Fact]
    public void SymlinkedOldDirIsSkipped()
    {
        if (OperatingSystem.IsWindows()) return; // симлинки на Windows требуют прав
        var root = Path.Combine(Path.GetTempPath(), "mig-" + Guid.NewGuid());
        var real = Path.Combine(root, "real"); var link = Path.Combine(root, "link"); var newD = Path.Combine(root, "new");
        Directory.CreateDirectory(real); Directory.CreateDirectory(newD);
        try
        {
            File.WriteAllText(Path.Combine(real, "tiles.json"), "x");
            Directory.CreateSymbolicLink(link, real);
            Assert.Equal(0, DataMigration.Migrate(link, newD, new ListLog()));
            Assert.True(File.Exists(Path.Combine(real, "tiles.json")));
            Assert.False(File.Exists(Path.Combine(newD, "tiles.json")));
        }
        finally { Directory.Delete(root, true); }
    }
}

public class UpdateStateTests
{
    private static readonly Version Cur = new(1, 0, 0);

    private static UpdateOffer Offer(string tag = "pk-panel-agent-v1.1.0") => new(AgentUpdates.ParseTag(tag)!, tag,
        new Uri($"https://github.com/{AgentUpdates.Repo}/releases/download/{tag}/setup.exe"),
        new Uri($"https://github.com/{AgentUpdates.Repo}/releases/download/{tag}/setup.exe.sha256"), "setup.exe", 1000);

    [Fact]
    public void RepoIsConstant() => Assert.Equal("dom1konty-byte/ai-studio", AgentUpdates.Repo);

    [Fact]
    public void StoredOfferRoundtripsThroughJson()
    {
        var st = new UpdateState { LastCheck = DateTimeOffset.UtcNow, Offer = UpdateState.From(Offer()) };
        var back = JsonSerializer.Deserialize<UpdateState>(JsonSerializer.Serialize(st))!;
        var o = back.ValidOffer(Cur);
        Assert.NotNull(o);
        Assert.Equal(new Version(1, 1, 0), o!.Version);
    }

    [Fact]
    public void StoredOfferNotNewerOrForeignIsRejected()
    {
        Assert.Null(new UpdateState { Offer = UpdateState.From(Offer()) }.ValidOffer(new Version(1, 1, 0)));
        var evil = UpdateState.From(Offer())!;
        evil.InstallerUrl = "https://github.com/evil/repo/releases/download/pk-panel-agent-v1.1.0/setup.exe";
        Assert.Null(new UpdateState { Offer = evil }.ValidOffer(Cur));
        var tagMismatch = UpdateState.From(Offer())!; tagMismatch.Version = "9.0.0";
        Assert.Null(new UpdateState { Offer = tagMismatch }.ValidOffer(Cur));
    }
}

public class TileShapeTests
{
    [Fact]
    public void ParseKeepsTilesWhoseFileIsMissing()
    {
        var r = TileCatalog.Parse("""{"version":1,"tiles":[{"id":"a","name":"A","kind":"app","target":"C:\\Gone\\x.exe"},{"id":"f","name":"F","kind":"folder","target":"C:\\Gone"}]}""");
        Assert.Equal(2, r.Tiles.Count);
        Assert.Empty(r.Errors);
    }

    [Fact]
    public void ReplaceKeepsMissingAndCatalogMarksUnavailable()
    {
        var probe = new FakeProbe();
        var c = new TileCatalog(null, probe, new ListLog());
        c.Replace(new[] { new Tile { Id = "a", Name = "A", Kind = "app", Target = @"C:\Gone\x.exe" } });
        Assert.Single(c.Tiles);
        Assert.False(TileValidator.IsAvailable(c.Tiles[0], probe));
        probe.Files.Add(@"C:\Gone\x.exe");
        Assert.True(TileValidator.IsAvailable(c.Tiles[0], probe));
    }

    [Fact]
    public void FullValidateStillChecksExistence()
    {
        var probe = new FakeProbe();
        var t = new Tile { Id = "a", Name = "A", Kind = "app", Target = @"C:\Gone\x.exe" };
        Assert.Null(TileValidator.ValidateShape(t));
        Assert.Equal("файл не найден", TileValidator.Validate(t, probe));
        probe.Files.Add(t.Target);
        Assert.Null(TileValidator.Validate(t, probe));
    }

    [Fact]
    public void ShapeRejectsBadTargets()
    {
        Assert.NotNull(TileValidator.ValidateShape(new Tile { Id = "a", Name = "A", Kind = "url", Target = "javascript:alert(1)" }));
        Assert.NotNull(TileValidator.ValidateShape(new Tile { Id = "a", Name = "A", Kind = "app", Target = @"C:\x\a.bat" }));
    }
}
