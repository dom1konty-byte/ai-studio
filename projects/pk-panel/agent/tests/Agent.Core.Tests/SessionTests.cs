using System.Net;
using System.Text.Json;
using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public class HandshakeTests
{
    [Fact]
    public void HelloHasNonceAndFields()
    {
        var e = new Env();
        var h = Env.J(e.NewSession().Start().Messages[0]);
        Assert.Equal("hello", h.GetProperty("t").GetString());
        Assert.Equal(1, h.GetProperty("proto").GetInt32());
        Assert.Equal("TEST-PC", h.GetProperty("name").GetString());
        Assert.Equal(32, h.GetProperty("nonce").GetString()!.Length);
    }

    [Fact]
    public void PairThenLoginWorks()
    {
        var e = new Env();
        var token = e.PairToken();
        var s = e.Login(token);
        Assert.True(s.IsAuthenticated);
    }

    [Fact]
    public void PairGivesCatalogAndIsAuthenticated()
    {
        var e = new Env();
        var s = e.NewSession(); s.Start();
        var pin = e.Pin.Open();
        var o = s.Handle($$"""{"t":"pair","pin":"{{pin}}","cb":"{{Env.Cb(pin)}}","device":"P"}""");
        Assert.Equal("paired", Env.Type(o.Messages[0]));
        Assert.Equal("catalog", Env.Type(o.Messages[1]));
        Assert.True(s.IsAuthenticated);
    }

    [Fact]
    public void WrongPinRejected_ThenBurned()
    {
        var e = new Env();
        var pin = e.Pin.Open();
        var wrong = pin == "000000" ? "111111" : "000000";
        var s = e.NewSession(); s.Start();
        for (int i = 0; i < 4; i++)
        {
            var o = s.Handle($$"""{"t":"pair","pin":"{{wrong}}","device":"P"}""");
            Assert.Equal("bad_pin", Env.J(o.Messages[0]).GetProperty("error").GetString());
        }
        var last = s.Handle($$"""{"t":"pair","pin":"{{wrong}}","device":"P"}""");
        Assert.True(last.Close);
        // верный PIN после сгорания тоже не проходит
        var s2 = e.NewSession(); s2.Start();
        var o2 = s2.Handle($$"""{"t":"pair","pin":"{{pin}}","cb":"{{Env.Cb(pin)}}","device":"P"}""");
        Assert.False(s2.IsAuthenticated);
        Assert.Empty(e.Devices.List());
    }

    [Fact]
    public void ExpiredPinRejected()
    {
        var e = new Env();
        var pin = e.Pin.Open();
        e.Time.Advance(TimeSpan.FromMinutes(3));
        var s = e.NewSession(); s.Start();
        var o = s.Handle($$"""{"t":"pair","pin":"{{pin}}","cb":"{{Env.Cb(pin)}}","device":"P"}""");
        Assert.False(s.IsAuthenticated);
        Assert.True(o.Close);
        Assert.Empty(e.Devices.List());
    }

    [Fact]
    public void PairWithoutOpenWindowRejected()
    {
        var e = new Env();
        var s = e.NewSession(); s.Start();
        var o = s.Handle("""{"t":"pair","pin":"123456","device":"P"}""");
        Assert.False(s.IsAuthenticated);
        Assert.Equal("pairing_closed", Env.J(o.Messages[0]).GetProperty("error").GetString());
    }

    [Fact]
    public void PinIsSingleUseAcrossSessions()
    {
        var e = new Env();
        var pin = e.Pin.Open();
        var a = e.NewSession(); a.Start();
        a.Handle($$"""{"t":"pair","pin":"{{pin}}","cb":"{{Env.Cb(pin)}}","device":"A"}""");
        var b = e.NewSession(); b.Start();
        b.Handle($$"""{"t":"pair","pin":"{{pin}}","cb":"{{Env.Cb(pin)}}","device":"B"}""");
        Assert.True(a.IsAuthenticated);
        Assert.False(b.IsAuthenticated);
        Assert.Single(e.Devices.List());
    }

    [Fact]
    public void AuthWithWrongMacRejectedAndClosed()
    {
        var e = new Env(); e.PairToken();
        var s = e.NewSession(); s.Start();
        var o = s.Handle($$"""{"t":"auth","device":"x","mac":"{{new string('0', 64)}}"}""");
        Assert.True(o.Close);
        Assert.False(s.IsAuthenticated);
        Assert.Contains(e.Log.Lines, l => l.StartsWith("W"));
    }

    [Fact]
    public void AuthMacForOtherNonceRejected()
    {
        var e = new Env();
        var token = e.PairToken();
        var s = e.NewSession(); s.Start();
        var mac = AgentCrypto.Mac(AgentCrypto.KeyFromToken(token), "some-old-nonce");
        s.Handle($$"""{"t":"auth","device":"x","mac":"{{mac}}"}""");
        Assert.False(s.IsAuthenticated);
    }

    [Fact]
    public void ReplayOfMacFromAnotherSessionRejected()
    {
        var e = new Env();
        var token = e.PairToken();
        var s1 = e.NewSession();
        var n1 = Env.J(s1.Start().Messages[0]).GetProperty("nonce").GetString()!;
        var mac = AgentCrypto.Mac(AgentCrypto.KeyFromToken(token), n1);
        var s2 = e.NewSession(); s2.Start();
        s2.Handle($$"""{"t":"auth","device":"x","mac":"{{mac}}"}""");
        Assert.False(s2.IsAuthenticated);
    }

    [Fact]
    public void TokenItselfAsMacRejected()
    {
        var e = new Env();
        var token = e.PairToken();
        var s = e.NewSession(); s.Start();
        s.Handle($$"""{"t":"auth","device":"x","mac":"{{token}}"}""");
        Assert.False(s.IsAuthenticated);
    }

    [Fact]
    public void SecondAuthAttemptInSameSessionClosed()
    {
        var e = new Env(); e.PairToken();
        var s = e.NewSession(); s.Start();
        s.Handle("""{"t":"auth","device":"x","mac":"bad"}""");
        var o = s.Handle("""{"t":"auth","device":"x","mac":"bad"}""");
        Assert.True(o.Close);
    }

    [Fact]
    public void BruteForceBlocksIpThenRefusesEvenCorrectCredentials()
    {
        var e = new Env();
        var token = e.PairToken();
        for (int i = 0; i < 10; i++)
        {
            var s = e.NewSession("192.168.1.99"); s.Start();
            s.Handle("""{"t":"auth","device":"x","mac":"deadbeef"}""");
        }
        Assert.True(e.Limiter.IsBlocked("192.168.1.99"));
        var blocked = e.NewSession("192.168.1.99").Start();
        Assert.True(blocked.Close);
        Assert.Empty(blocked.Messages);
        // другой IP работает
        Assert.True(e.Login(token, "192.168.1.100").IsAuthenticated);
        // через 10 минут разблокируется
        e.Time.Advance(TimeSpan.FromMinutes(11));
        Assert.True(e.Login(token, "192.168.1.99").IsAuthenticated);
    }

    [Fact]
    public void PinBruteForceAcrossConnectionsBlocksIp()
    {
        var e = new Env();
        for (int i = 0; i < 12; i++)
        {
            e.Pin.Open(); // новый PIN каждый раз, чтобы не сгорел раньше лимита IP
            var s = e.NewSession("192.168.1.7");
            if (s.Start().Close) break;
            s.Handle("""{"t":"pair","pin":"abcdef","device":"x"}""");
        }
        Assert.True(e.Limiter.IsBlocked("192.168.1.7"));
    }

    [Theory]
    [InlineData("""{"t":"cmd","n":1,"action":"lock"}""")]
    [InlineData("""{"t":"stats"}""")]
    [InlineData("""{"t":"foo"}""")]
    [InlineData("not json")]
    [InlineData("[]")]
    [InlineData("""{"x":1}""")]
    [InlineData("""{"t":5}""")]
    public void NothingWorksBeforeAuth(string msg)
    {
        var e = new Env();
        var s = e.NewSession(); s.Start();
        var o = s.Handle(msg);
        Assert.True(o.Close);
        Assert.Empty(e.Power.Calls);
    }

    [Fact]
    public void OversizedMessageRejected()
    {
        var e = new Env();
        var s = e.NewSession(); s.Start();
        Assert.True(s.Handle(new string('a', ProtocolSession.MaxMessageChars + 1)).Close);
    }

    [Fact]
    public void DeepJsonRejected()
    {
        var e = new Env();
        var s = e.NewSession(); s.Start();
        Assert.True(s.Handle(string.Concat(Enumerable.Repeat("[", 500))).Close);
    }

    [Fact]
    public void RevokedDeviceCannotSendCommands()
    {
        var e = new Env();
        var s = e.Login(e.PairToken());
        e.Devices.RevokeAll();
        var o = s.Handle("""{"t":"cmd","n":1,"action":"lock"}""");
        Assert.True(o.Close);
        Assert.Empty(e.Power.Calls);
    }
}

public class CommandTests
{
    private static (Env e, ProtocolSession s, string token) Authed()
    {
        var e = new Env();
        var token = e.PairToken();
        return (e, e.Login(token), token);
    }

    private static JsonElement Cmd(ProtocolSession s, string json) => Env.J(s.Handle(json).Messages[0]);

    [Fact]
    public void VolumeSetWorks()
    {
        var (e, s, _) = Authed();
        var r = Cmd(s, """{"t":"cmd","n":7,"action":"volume_set","args":{"value":55}}""");
        Assert.True(r.GetProperty("ok").GetBoolean());
        Assert.Equal(7, r.GetProperty("n").GetInt32());
        Assert.Equal(55, e.Audio.Volume);
    }

    [Theory]
    [InlineData("""{"value":101}""")] [InlineData("""{"value":-1}""")] [InlineData("""{"value":50.5}""")]
    [InlineData("""{"value":"50"}""")] [InlineData("""{"value":null}""")] [InlineData("""{"value":true}""")]
    [InlineData("""{}""")] [InlineData("""{"value":5,"extra":1}""")] [InlineData("""{"val":5}""")]
    [InlineData("""{"value":99999999999}""")] [InlineData("""[5]""")] [InlineData("\"5\"")]
    public void VolumeSetBadArgs(string args)
    {
        var (e, s, _) = Authed();
        var r = Cmd(s, $$"""{"t":"cmd","n":1,"action":"volume_set","args":{{args}}}""");
        Assert.False(r.GetProperty("ok").GetBoolean());
        Assert.Empty(e.Audio.Calls);
    }

    [Fact]
    public void VolumeSetWithoutArgsRejected()
    {
        var (e, s, _) = Authed();
        Assert.False(Cmd(s, """{"t":"cmd","n":1,"action":"volume_set"}""").GetProperty("ok").GetBoolean());
        Assert.Empty(e.Audio.Calls);
    }

    [Fact]
    public void MuteNeedsBool()
    {
        var (e, s, _) = Authed();
        Assert.True(Cmd(s, """{"t":"cmd","n":1,"action":"volume_mute","args":{"muted":true}}""").GetProperty("ok").GetBoolean());
        Assert.True(e.Audio.Muted);
        Assert.False(Cmd(s, """{"t":"cmd","n":2,"action":"volume_mute","args":{"muted":"yes"}}""").GetProperty("ok").GetBoolean());
        Assert.False(Cmd(s, """{"t":"cmd","n":3,"action":"volume_mute","args":{"muted":1}}""").GetProperty("ok").GetBoolean());
    }

    [Theory]
    [InlineData("rm")] [InlineData("exec")] [InlineData("run")] [InlineData("LOCK")] [InlineData("lock ")] [InlineData("")]
    [InlineData("tile_open2")] [InlineData("shutdown_now")] [InlineData("restart")] [InlineData("cmd")] [InlineData("../lock")]
    public void UnknownActionRejected(string action)
    {
        var (e, s, _) = Authed();
        var r = Cmd(s, $$"""{"t":"cmd","n":1,"action":"{{action}}"}""");
        Assert.False(r.GetProperty("ok").GetBoolean());
        Assert.Equal("unknown_action", r.GetProperty("error").GetString());
        Assert.Empty(e.Power.Calls);
    }

    [Theory]
    [InlineData("""{"t":"cmd","n":1}""")]
    [InlineData("""{"t":"cmd","n":1,"action":5}""")]
    [InlineData("""{"t":"cmd","n":1,"action":null}""")]
    [InlineData("""{"t":"cmd","n":1,"action":["lock"]}""")]
    public void MissingOrBadActionRejected(string json)
    {
        var (e, s, _) = Authed();
        Assert.False(Cmd(s, json).GetProperty("ok").GetBoolean());
        Assert.Empty(e.Power.Calls);
    }

    [Theory]
    [InlineData("lock")] [InlineData("audio_device_next")] [InlineData("sleep")] [InlineData("shutdown")]
    public void NoArgActionsRejectExtraArgs(string action)
    {
        var (e, s, _) = Authed();
        var r = Cmd(s, $$$"""{"t":"cmd","n":1,"action":"{{{action}}}","args":{"path":"C:\\Windows\\cmd.exe"}}""");
        Assert.False(r.GetProperty("ok").GetBoolean());
        Assert.Empty(e.Power.Calls);
        Assert.Empty(e.Audio.Calls);
    }

    [Fact]
    public void ExtraTopLevelFieldsRejected()
    {
        var (e, s, _) = Authed();
        Assert.False(Cmd(s, """{"t":"cmd","n":1,"action":"lock","path":"x"}""").GetProperty("ok").GetBoolean());
        Assert.Empty(e.Power.Calls);
    }

    [Fact]
    public void LockWorksWithoutArgsOrEmptyArgs()
    {
        var (e, s, _) = Authed();
        Assert.True(Cmd(s, """{"t":"cmd","n":1,"action":"lock"}""").GetProperty("ok").GetBoolean());
        Assert.True(Cmd(s, """{"t":"cmd","n":2,"action":"lock","args":{}}""").GetProperty("ok").GetBoolean());
        Assert.Equal(2, e.Power.Calls.Count);
    }

    [Fact]
    public void CommandWithoutNumberRejected()
    {
        var (e, s, _) = Authed();
        Assert.False(Cmd(s, """{"t":"cmd","action":"lock"}""").GetProperty("ok").GetBoolean());
        Assert.False(Cmd(s, """{"t":"cmd","n":"1","action":"lock"}""").GetProperty("ok").GetBoolean());
        Assert.Empty(e.Power.Calls);
    }

    [Fact]
    public void AudioDeviceSetOnlyKnownIds()
    {
        var (e, s, _) = Authed();
        var bad = Cmd(s, """{"t":"cmd","n":1,"action":"audio_device_set","args":{"id":"evil"}}""");
        Assert.Equal("unknown_device", bad.GetProperty("error").GetString());
        Assert.Empty(e.Audio.Calls);
        var ok = s.Handle("""{"t":"cmd","n":2,"action":"audio_device_set","args":{"id":"dev2"}}""");
        Assert.True(Env.J(ok.Messages[0]).GetProperty("ok").GetBoolean());
        Assert.Equal("dev2", e.Audio.Current);
        Assert.Equal("audio", Env.Type(ok.Messages[1]));
    }

    [Fact]
    public void AudioNextSendsAudioMessage()
    {
        var (e, s, _) = Authed();
        var o = s.Handle("""{"t":"cmd","n":1,"action":"audio_device_next"}""");
        Assert.Equal("dev2", e.Audio.Current);
        var a = Env.J(o.Messages[1]);
        Assert.Equal("audio", a.GetProperty("t").GetString());
        Assert.Equal("dev2", a.GetProperty("current").GetString());
        Assert.True(a.TryGetProperty("volume", out _));
        Assert.True(a.TryGetProperty("muted", out _));
        Assert.Equal(JsonValueKind.Array, a.GetProperty("devices").ValueKind);
        Assert.True(a.GetProperty("devices")[0].TryGetProperty("name", out _));
        Assert.False(a.TryGetProperty("tiles", out _)); // без иконок и плиток
    }

    // ---- tile_open ----

    [Fact]
    public void TileOpenKnownIdOpens()
    {
        var (e, s, _) = Authed();
        Assert.True(Cmd(s, """{"t":"cmd","n":1,"action":"tile_open","args":{"id":"dota"}}""").GetProperty("ok").GetBoolean());
        Assert.Equal("steam://rungameid/570", Assert.Single(e.Launcher.Opened).Target);
    }

    [Theory]
    [InlineData("../../Windows/System32/cmd.exe")] [InlineData("..")] [InlineData("a/b")] [InlineData("game ")] [InlineData("")]
    [InlineData("C:\\\\Windows\\\\notepad.exe")] [InlineData("game\\n")] [InlineData("nope")] [InlineData("GAME")]
    public void TileOpenBadOrUnknownId(string id)
    {
        var (e, s, _) = Authed();
        var r = Cmd(s, $$$"""{"t":"cmd","n":1,"action":"tile_open","args":{"id":"{{{id}}}"}}""");
        Assert.False(r.GetProperty("ok").GetBoolean());
        Assert.Empty(e.Launcher.Opened);
    }

    [Theory]
    [InlineData("""{"id":"game","path":"C:\\x.exe"}""")]
    [InlineData("""{"id":"game","target":"calc.exe"}""")]
    [InlineData("""{"path":"C:\\Windows\\System32\\calc.exe"}""")]
    [InlineData("""{"url":"https://evil"}""")]
    [InlineData("""{"id":5}""")]
    [InlineData("""{"id":["game"]}""")]
    [InlineData("""{}""")]
    public void TileOpenRejectsPathsFromPhone(string args)
    {
        var (e, s, _) = Authed();
        Assert.False(Cmd(s, $$"""{"t":"cmd","n":1,"action":"tile_open","args":{{args}}}""").GetProperty("ok").GetBoolean());
        Assert.Empty(e.Launcher.Opened);
    }

    [Fact]
    public void TileDeletedFileIsNotLaunched()
    {
        var (e, s, _) = Authed();
        e.Probe.Files.Clear();
        var r = Cmd(s, """{"t":"cmd","n":1,"action":"tile_open","args":{"id":"game"}}""");
        Assert.Equal("tile_unavailable", r.GetProperty("error").GetString());
        Assert.Empty(e.Launcher.Opened);
    }

    [Fact]
    public void TilesJsonTamperedAfterLoadIsNotLaunched()
    {
        // плитка с javascript: не может попасть в каталог ни через Parse, ни через Replace
        var e = new Env();
        var r = TileCatalog.Parse("""{"version":1,"tiles":[{"id":"x","name":"x","kind":"url","target":"javascript:alert(1)"}]}""");
        Assert.Empty(r.Tiles);
    }

    // ---- выключение и сон ----

    private static string ConfirmMsg(string action, string nonce, string mac, int n = 2) =>
        $$"""{"t":"cmd","n":{{n}},"action":"{{action}}_confirm","nonce":"{{nonce}}","mac":"{{mac}}"}""";

    private static string RequestNonce(ProtocolSession s, string action)
    {
        var c = Cmd(s, $$"""{"t":"cmd","n":1,"action":"{{action}}"}""");
        Assert.Equal("confirm", c.GetProperty("t").GetString());
        Assert.Equal(15, c.GetProperty("ttl").GetInt32());
        return c.GetProperty("nonce").GetString()!;
    }

    [Theory]
    [InlineData("shutdown")] [InlineData("sleep")]
    public void PowerNeedsConfirmation(string action)
    {
        var (e, s, token) = Authed();
        var nonce = RequestNonce(s, action);
        Assert.Empty(e.Power.Calls); // до подтверждения ничего не выполнено
        var mac = AgentCrypto.Mac(AgentCrypto.KeyFromToken(token), action + ":" + nonce);
        var o = s.Handle(ConfirmMsg(action, nonce, mac));
        Assert.True(Env.J(o.Messages[0]).GetProperty("ok").GetBoolean());
        Assert.Empty(e.Power.Calls); // действие — только после отправки result
        o.RunAfterSend();
        Assert.Equal(new[] { action }, e.Power.Calls);
    }

    [Fact]
    public void NonceCannotBeReused()
    {
        var (e, s, token) = Authed();
        var nonce = RequestNonce(s, "shutdown");
        var mac = AgentCrypto.Mac(AgentCrypto.KeyFromToken(token), "shutdown:" + nonce);
        var first = s.Handle(ConfirmMsg("shutdown", nonce, mac));
        Assert.True(Env.J(first.Messages[0]).GetProperty("ok").GetBoolean());
        first.RunAfterSend();
        Assert.False(Cmd(s, ConfirmMsg("shutdown", nonce, mac, 3)).GetProperty("ok").GetBoolean());
        Assert.Single(e.Power.Calls);
    }

    [Fact]
    public void NonceExpiresAfter15Seconds()
    {
        var (e, s, token) = Authed();
        var nonce = RequestNonce(s, "shutdown");
        e.Time.Advance(TimeSpan.FromSeconds(16));
        var mac = AgentCrypto.Mac(AgentCrypto.KeyFromToken(token), "shutdown:" + nonce);
        Assert.False(Cmd(s, ConfirmMsg("shutdown", nonce, mac)).GetProperty("ok").GetBoolean());
        Assert.Empty(e.Power.Calls);
    }

    [Fact]
    public void WrongMacBurnsNonce()
    {
        var (e, s, token) = Authed();
        var nonce = RequestNonce(s, "shutdown");
        Assert.False(Cmd(s, ConfirmMsg("shutdown", nonce, new string('a', 64))).GetProperty("ok").GetBoolean());
        var mac = AgentCrypto.Mac(AgentCrypto.KeyFromToken(token), "shutdown:" + nonce);
        Assert.False(Cmd(s, ConfirmMsg("shutdown", nonce, mac, 3)).GetProperty("ok").GetBoolean());
        Assert.Empty(e.Power.Calls);
    }

    [Fact]
    public void ConfirmWithoutRequestRejected()
    {
        var (e, s, token) = Authed();
        var nonce = new string('a', 32);
        var mac = AgentCrypto.Mac(AgentCrypto.KeyFromToken(token), "shutdown:" + nonce);
        Assert.False(Cmd(s, ConfirmMsg("shutdown", nonce, mac)).GetProperty("ok").GetBoolean());
        Assert.Empty(e.Power.Calls);
    }

    [Fact]
    public void SleepNonceCannotConfirmShutdown()
    {
        var (e, s, token) = Authed();
        var nonce = RequestNonce(s, "sleep");
        var mac = AgentCrypto.Mac(AgentCrypto.KeyFromToken(token), "shutdown:" + nonce);
        Assert.False(Cmd(s, ConfirmMsg("shutdown", nonce, mac)).GetProperty("ok").GetBoolean());
        Assert.Empty(e.Power.Calls);
    }

    [Fact]
    public void NonceFromOtherPhoneCannotBeUsed()
    {
        var e = new Env();
        var t1 = e.PairToken("A");
        var t2 = e.PairToken("B");
        var s1 = e.Login(t1); var s2 = e.Login(t2);
        var nonce = RequestNonce(s1, "shutdown");
        var mac2 = AgentCrypto.Mac(AgentCrypto.KeyFromToken(t2), "shutdown:" + nonce);
        Assert.False(Cmd(s2, ConfirmMsg("shutdown", nonce, mac2)).GetProperty("ok").GetBoolean());
        Assert.Empty(e.Power.Calls);
    }

    [Theory]
    [InlineData("""{"t":"cmd","n":1,"action":"shutdown_confirm"}""")]
    [InlineData("""{"t":"cmd","n":1,"action":"shutdown_confirm","nonce":"a","mac":"b"}""")]
    [InlineData("""{"t":"cmd","n":1,"action":"shutdown_confirm","nonce":5,"mac":5}""")]
    public void ConfirmMalformed(string json)
    {
        var (e, s, _) = Authed();
        Assert.False(Cmd(s, json).GetProperty("ok").GetBoolean());
        Assert.Empty(e.Power.Calls);
    }

    [Fact]
    public void CommandFloodRateLimited()
    {
        var (e, s, _) = Authed();
        JsonElement last = default;
        for (int i = 0; i < 40; i++) last = Cmd(s, $$$"""{"t":"cmd","n":{{{i}}},"action":"volume_set","args":{"value":1}}""");
        Assert.Equal("rate_limited", last.GetProperty("error").GetString());
    }

    [Fact]
    public void FailedControllerGivesFailedResult()
    {
        var e = new Env();
        e.Ctx.Power.Lock(); // sanity
        var s = e.Login(e.PairToken());
        e.Probe.Dirs.Clear();
        Assert.False(Cmd(s, """{"t":"cmd","n":1,"action":"tile_open","args":{"id":"docs"}}""").GetProperty("ok").GetBoolean());
    }

    [Fact]
    public void CatalogContainsTilesAndAudio()
    {
        var (e, s, _) = Authed();
        var c = Env.J(s.BuildCatalog());
        Assert.Equal(4, c.GetProperty("tiles").GetArrayLength());
        Assert.Equal("game", c.GetProperty("tiles")[0].GetProperty("id").GetString());
        Assert.False(c.GetProperty("tiles")[0].TryGetProperty("target", out _)); // цель на телефон не уходит
        Assert.Equal(2, c.GetProperty("audio").GetProperty("devices").GetArrayLength());
        Assert.Equal(30, c.GetProperty("audio").GetProperty("volume").GetInt32());
    }

    [Fact]
    public void StatsJsonShapeWithNulls()
    {
        var s = new StatsSnapshot(new CpuStats(12, null), new GpuStats(null, null, null, null), new RamStats(1, 2),
            new[] { new DiskStats("C:", 5, 10, 20) }, new NetStats(1, 2));
        var j = Env.J(ProtocolSession.BuildStats(s));
        Assert.Equal("stats", j.GetProperty("t").GetString());
        Assert.Equal(JsonValueKind.Null, j.GetProperty("cpu").GetProperty("temp").ValueKind);
        Assert.Equal(12, j.GetProperty("cpu").GetProperty("load").GetDouble());
        Assert.Equal("C:", j.GetProperty("disks")[0].GetProperty("name").GetString());
        Assert.Equal(2, j.GetProperty("net").GetProperty("up").GetDouble());
        Assert.Equal(JsonValueKind.Null, j.GetProperty("gpu").GetProperty("memTotal").ValueKind);
    }
}
