using System.Text.Json;
using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public sealed class FakeMediaBackend : IMediaBackend
{
    public List<MediaSessionSnapshot> Sessions { get; } = new();
    public string? Cover = "COVERPNG";
    public int CoverCalls;
    public List<string> Calls { get; } = new();
    public bool ThrowOnRead;
    public event Action? Changed;
    public void RaiseChanged() => Changed?.Invoke();

    public Task<IReadOnlyList<MediaSessionSnapshot>> ReadSessionsAsync(CancellationToken ct)
    {
        if (ThrowOnRead) throw new InvalidOperationException("boom");
        return Task.FromResult<IReadOnlyList<MediaSessionSnapshot>>(Sessions.ToList());
    }
    public Task<string?> GetCoverPngAsync(string appId, CancellationToken ct) { CoverCalls++; return Task.FromResult(Cover); }
    public Task<bool> TryControlAsync(string appId, MediaAction action, CancellationToken ct) { Calls.Add($"{appId}:{action}"); return Task.FromResult(true); }
    public Task<bool> TrySeekAsync(string appId, TimeSpan position, CancellationToken ct) { Calls.Add($"{appId}:seek:{position.TotalSeconds}"); return Task.FromResult(true); }
}

public class MediaTests
{
    private static readonly DateTimeOffset T0 = new(2026, 1, 1, 12, 0, 0, TimeSpan.Zero);

    public static MediaSessionSnapshot S(string app = "Spotify.exe", string? title = "Song", string? artist = "Band",
        MediaStatus st = MediaStatus.Playing, double pos = 10, double dur = 200, DateTimeOffset? upd = null, bool cur = false,
        bool prev = true, bool next = true, bool seek = true, bool toggle = true, bool play = true, bool pause = true, double rate = 1) =>
        new(app, title, artist, st, TimeSpan.FromSeconds(pos), TimeSpan.FromSeconds(dur), upd ?? T0, rate, toggle, play, pause, next, prev, seek, cur);

    private static (MediaService svc, FakeMediaBackend be, FakeTime time) Make()
    {
        var be = new FakeMediaBackend();
        var time = new FakeTime();
        return (new MediaService(be, time, new ListLog()), be, time);
    }

    // ---- выбор сессии ----
    [Fact]
    public void PickNothingIsNull() => Assert.Null(MediaSessionPicker.Pick(new List<MediaSessionSnapshot>(), null));

    [Fact]
    public void PickIgnoresClosedAndUntitled()
    {
        var l = new List<MediaSessionSnapshot> { S(st: MediaStatus.Closed), S(app: "b", title: "  ") };
        Assert.Null(MediaSessionPicker.Pick(l, null));
    }

    [Fact]
    public void PickPrefersPlayingOverPaused()
    {
        var l = new List<MediaSessionSnapshot> { S("a", st: MediaStatus.Paused, cur: true), S("b", st: MediaStatus.Playing) };
        Assert.Equal("b", MediaSessionPicker.Pick(l, "a")!.AppId);
    }

    [Fact]
    public void PickAmongPlayingPrefersSystemCurrentThenLast()
    {
        var l = new List<MediaSessionSnapshot> { S("a"), S("b", cur: true), S("c") };
        Assert.Equal("b", MediaSessionPicker.Pick(l, "c")!.AppId);
        var l2 = new List<MediaSessionSnapshot> { S("a"), S("c") };
        Assert.Equal("c", MediaSessionPicker.Pick(l2, "c")!.AppId);
        Assert.Equal("a", MediaSessionPicker.Pick(l2, "zzz")!.AppId);
    }

    [Fact]
    public void PickWhenNonePlayingKeepsLast()
    {
        var l = new List<MediaSessionSnapshot> { S("a", st: MediaStatus.Paused, cur: true), S("b", st: MediaStatus.Paused) };
        Assert.Equal("b", MediaSessionPicker.Pick(l, "b")!.AppId);
        Assert.Equal("a", MediaSessionPicker.Pick(l, null)!.AppId);
    }

    // ---- позиция ----
    [Fact]
    public void PositionAdvancesWhilePlaying()
    {
        var s = S(pos: 10, upd: T0);
        Assert.Equal(15, MediaTimeline.PositionSeconds(s, T0.AddSeconds(5)));
    }

    [Fact]
    public void PositionStaysWhenPaused() =>
        Assert.Equal(10, MediaTimeline.PositionSeconds(S(st: MediaStatus.Paused, pos: 10), T0.AddSeconds(50)));

    [Fact]
    public void PositionClampedToDurationAndZero()
    {
        Assert.Equal(200, MediaTimeline.PositionSeconds(S(pos: 199), T0.AddSeconds(30)));
        Assert.Equal(0, MediaTimeline.PositionSeconds(S(pos: -5, st: MediaStatus.Paused), T0));
    }

    [Fact]
    public void PositionUsesRateAndIgnoresFutureUpdateAndBadRate()
    {
        Assert.Equal(20, MediaTimeline.PositionSeconds(S(pos: 10, rate: 2), T0.AddSeconds(5)));
        Assert.Equal(15, MediaTimeline.PositionSeconds(S(pos: 10, rate: 0), T0.AddSeconds(5)));
        Assert.Equal(10, MediaTimeline.PositionSeconds(S(pos: 10, upd: T0.AddSeconds(30)), T0));
        Assert.Equal(10, MediaTimeline.PositionSeconds(S(pos: 10, upd: default(DateTimeOffset)), T0.AddSeconds(5))); // год 0001 = «неизвестно»
    }

    // ---- can* ----
    [Fact]
    public void CanFlags()
    {
        Assert.True(MediaTimeline.CanSeek(S()));
        Assert.False(MediaTimeline.CanSeek(S(seek: false)));
        Assert.False(MediaTimeline.CanSeek(S(dur: 0)));
        Assert.True(MediaTimeline.CanPlayPause(S(toggle: false, pause: true, play: false)));
        Assert.False(MediaTimeline.CanPlayPause(S(toggle: false, pause: false, play: true)));
        Assert.True(MediaTimeline.CanPlayPause(S(st: MediaStatus.Paused, toggle: false, pause: false, play: true)));
    }

    // ---- имена ----
    [Theory]
    [InlineData("Spotify.exe", "Spotify")]
    [InlineData("SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify", "Spotify")]
    [InlineData("chrome.exe", "Chrome")]
    [InlineData("MSEdge", "Edge")]
    [InlineData("308046B0AF4A39CB", "Firefox")]
    [InlineData("A025C540.Yandex.Music_vfvw9svesycw6!App", "Яндекс Музыка")]
    [InlineData("YandexBrowser.ABC", "Яндекс Браузер")]
    [InlineData("Microsoft.ZuneMusic_8wekyb3d8bbwe!Microsoft.ZuneMusic", "Медиаплеер")]
    [InlineData("MyPlayer.exe", "MyPlayer")]
    [InlineData("Some.Vendor.cool_player_1.0!App", "Cool")]
    [InlineData("", "Windows")]
    [InlineData(null, "Windows")]
    public void FriendlyNames(string? id, string expected) => Assert.Equal(expected, MediaAppNames.Friendly(id));

    // ---- сервис ----
    [Fact]
    public async Task PollNothingGivesNull()
    {
        var (svc, _, _) = Make();
        Assert.Null(await svc.PollAsync());
        Assert.Null(svc.Current);
    }

    [Fact]
    public async Task PollBuildsInfoWithFriendlyName()
    {
        var (svc, be, _) = Make();
        be.Sessions.Add(S(pos: 30));
        var st = await svc.PollAsync();
        Assert.NotNull(st);
        Assert.Equal("Song", st!.Info.Title);
        Assert.Equal("Band", st.Info.Artist);
        Assert.Equal("Spotify", st.Info.App);
        Assert.True(st.Info.Playing);
        Assert.Equal(30, st.Info.Position);
        Assert.Equal(200, st.Info.Duration);
        Assert.Equal("COVERPNG", st.CoverPng);
    }

    [Fact]
    public async Task CoverFetchedOncePerTrackAndRetriedWhenMissing()
    {
        var (svc, be, time) = Make();
        be.Sessions.Add(S());
        await svc.PollAsync(); await svc.PollAsync(); await svc.PollAsync();
        Assert.Equal(1, be.CoverCalls);

        be.Cover = null;
        be.Sessions[0] = S(title: "Other");
        var a = await svc.PollAsync();
        Assert.Null(a!.CoverPng);
        var keyNoCover = a.CoverKey;
        be.Cover = "LATE";
        time.Advance(MediaService.CoverRetryInterval);
        var b = await svc.PollAsync();
        Assert.Equal("LATE", b!.CoverPng);
        Assert.NotEqual(keyNoCover, b.CoverKey);
        Assert.Equal(b.TrackKey, a.TrackKey);
        // потом не дёргаем
        var calls = be.CoverCalls;
        await svc.PollAsync();
        Assert.Equal(calls, be.CoverCalls);
    }

    [Fact]
    public async Task CoverGivesUpAfterEightTriesOneSecondApart()
    {
        var (svc, be, time) = Make();
        be.Cover = null;
        be.Sessions.Add(S());
        for (var i = 0; i < 4; i++) await svc.PollAsync(); // без паузы между опросами — одна попытка
        Assert.Equal(1, be.CoverCalls);
        for (var i = 0; i < 20; i++) { time.Advance(MediaService.CoverRetryInterval); await svc.PollAsync(); }
        Assert.Equal(MediaService.MaxCoverTries, be.CoverCalls);
        Assert.Equal(8, MediaService.MaxCoverTries);
    }

    [Fact]
    public async Task CoverOfPreviousTrackIsNotAccepted()
    {
        var (svc, be, time) = Make();
        be.Cover = "OLD";
        be.Sessions.Add(S(title: "A"));
        Assert.Equal("OLD", (await svc.PollAsync())!.CoverPng);

        // Новая дорожка: Windows ещё отдаёт обложку прошлой.
        be.Sessions[0] = S(title: "B");
        Assert.Null((await svc.PollAsync())!.CoverPng);
        time.Advance(MediaService.CoverRetryInterval);
        Assert.Null((await svc.PollAsync())!.CoverPng);
        be.Cover = "NEW";
        time.Advance(MediaService.CoverRetryInterval);
        Assert.Equal("NEW", (await svc.PollAsync())!.CoverPng);
    }

    [Fact]
    public async Task SameCoverAcceptedOnLastTry()
    {
        // Два трека одного альбома честно имеют одну обложку: после всех попыток принимаем.
        var (svc, be, time) = Make();
        be.Sessions.Add(S(title: "A"));
        await svc.PollAsync();
        be.Sessions[0] = S(title: "B");
        MediaState? st = null;
        for (var i = 0; i < MediaService.MaxCoverTries; i++) { st = await svc.PollAsync(); time.Advance(MediaService.CoverRetryInterval); }
        Assert.Equal("COVERPNG", st!.CoverPng);
    }

    [Fact]
    public async Task BackendErrorMeansNothingPlaying()
    {
        var (svc, be, _) = Make();
        be.ThrowOnRead = true;
        Assert.Null(await svc.PollAsync());
    }

    [Fact]
    public async Task ChangedEventIsForwarded()
    {
        var (svc, be, _) = Make();
        var n = 0; svc.Changed += () => n++;
        be.RaiseChanged();
        Assert.Equal(1, n);
        await Task.CompletedTask;
    }

    // ---- команды ----
    [Fact]
    public void CommandWithoutSessionIsUnavailable()
    {
        var (svc, _, _) = Make();
        Assert.Equal("media_unavailable", svc.TryCommand(MediaAction.Next));
    }

    [Fact]
    public async Task CommandsAreSentToChosenSession()
    {
        var (svc, be, _) = Make();
        be.Sessions.Add(S("Spotify.exe"));
        await svc.PollAsync();
        Assert.Null(svc.TryCommand(MediaAction.Prev)); await svc.PendingCommand!;
        Assert.Null(svc.TryCommand(MediaAction.PlayPause)); await svc.PendingCommand!;
        Assert.Null(svc.TryCommand(MediaAction.Next)); await svc.PendingCommand!;
        Assert.Equal(new[] { "Spotify.exe:Prev", "Spotify.exe:PlayPause", "Spotify.exe:Next" }, be.Calls);
    }

    [Fact]
    public async Task SeekAddsTwentySecondsToCurrentPosition()
    {
        var (svc, be, time) = Make();
        be.Sessions.Add(S(pos: 10, upd: time.GetUtcNow()));
        await svc.PollAsync();
        time.Advance(TimeSpan.FromSeconds(5)); // играет: позиция 15
        Assert.Null(svc.TryCommand(MediaAction.SeekForward20)); await svc.PendingCommand!;
        Assert.Equal("Spotify.exe:seek:35", be.Calls.Single());
    }

    [Fact]
    public async Task SeekBackSubtractsTwentySecondsAndClampsAtZero()
    {
        var (svc, be, time) = Make();
        be.Sessions.Add(S(pos: 50, upd: time.GetUtcNow(), st: MediaStatus.Paused));
        await svc.PollAsync();
        Assert.Null(svc.TryCommand(MediaAction.SeekBack20)); await svc.PendingCommand!;
        Assert.Equal("Spotify.exe:seek:30", be.Calls.Single());
        be.Calls.Clear();
        be.Sessions.Clear();
        be.Sessions.Add(S(pos: 5, upd: time.GetUtcNow(), st: MediaStatus.Paused));
        await svc.PollAsync();
        Assert.Null(svc.TryCommand(MediaAction.SeekBack20)); await svc.PendingCommand!;
        Assert.Equal("Spotify.exe:seek:0", be.Calls.Single());
    }

    [Fact]
    public async Task SeekIsClampedToDuration()
    {
        var (svc, be, time) = Make();
        be.Sessions.Add(S(pos: 190, dur: 200, upd: time.GetUtcNow(), st: MediaStatus.Paused));
        await svc.PollAsync();
        Assert.Null(svc.TryCommand(MediaAction.SeekForward20)); await svc.PendingCommand!;
        Assert.Equal("Spotify.exe:seek:200", be.Calls.Single());
    }

    [Fact]
    public async Task UnsupportedCommandsAreRejectedWithoutCallingBackend()
    {
        var (svc, be, _) = Make();
        be.Sessions.Add(S(seek: false, next: false, prev: false, toggle: false, play: false, pause: false));
        var st = await svc.PollAsync();
        Assert.False(st!.Info.CanSeek); Assert.False(st.Info.CanNext); Assert.False(st.Info.CanPrev); Assert.False(st.Info.CanPlayPause);
        foreach (var a in Enum.GetValues<MediaAction>()) Assert.Equal("unsupported", svc.TryCommand(a));
        Assert.Empty(be.Calls);
    }

    [Theory]
    [InlineData("media_prev", MediaAction.Prev)]
    [InlineData("media_playpause", MediaAction.PlayPause)]
    [InlineData("media_next", MediaAction.Next)]
    [InlineData("media_seek_fwd20", MediaAction.SeekForward20)]
    [InlineData("media_seek_back20", MediaAction.SeekBack20)]
    public void ParseActionNames(string name, MediaAction expected)
    {
        Assert.True(MediaService.TryParseAction(name, out var a));
        Assert.Equal(expected, a);
    }

    [Fact]
    public void FitWithinKeepsAspectAndNeverEnlarges()
    {
        Assert.Equal((256, 128), ImageMath.FitWithin(1024, 512, 256));
        Assert.Equal((171, 256), ImageMath.FitWithin(600, 900, 256));
        Assert.Equal((100, 50), ImageMath.FitWithin(100, 50, 256));
        Assert.Equal((256, 256), ImageMath.FitWithin(256, 256, 256));
    }
}

public class MediaProtocolTests
{
    private static (ProtocolSession s, SessionOutput pair, FakeMediaBackend be, MediaService svc, Env e) Setup(bool withMedia = true, StudioService? studio = null)
    {
        var e = new Env();
        var be = new FakeMediaBackend();
        var svc = new MediaService(be, e.Time, e.Log);
        var ctx = new AgentContext
        {
            AgentName = "T", AgentVersion = "1.0.0", Pin = e.Pin, Devices = e.Devices, Limiter = e.Limiter, Confirmations = e.Confirm,
            Tiles = e.Tiles, Audio = e.Audio, Power = e.Power, Launcher = e.Launcher, Log = e.Log, Time = e.Time, CertSha256Hex = Env.CertHex,
            Media = withMedia ? svc : null, Studio = studio,
        };
        var s = new ProtocolSession(ctx, System.Net.IPAddress.Parse("192.168.1.50"));
        s.Start();
        var pin = e.Pin.Open();
        var o = s.Handle($$"""{"t":"pair","pin":"{{pin}}","cb":"{{Env.Cb(pin)}}","device":"P"}""");
        return (s, o, be, svc, e);
    }

    [Fact]
    public void EntrySendsMediaNullWhenNothingPlays()
    {
        var (_, o, _, _, _) = Setup();
        Assert.Equal(new[] { "paired", "catalog", "media" }, o.Messages.Select(Env.Type));
        Assert.Equal(JsonValueKind.Null, Env.J(o.Messages[2]).GetProperty("media").ValueKind);
    }

    [Fact]
    public void NoMediaServiceNoMediaMessage()
    {
        var (_, o, _, _, _) = Setup(withMedia: false);
        Assert.Equal(new[] { "paired", "catalog" }, o.Messages.Select(Env.Type));
    }

    [Fact]
    public async Task MediaMessageHasAllFieldsAndCoverOnlyOnChange()
    {
        var (s, _, be, svc, _) = Setup();
        be.Sessions.Add(MediaTests.S());
        var st = await svc.PollAsync();

        var m1 = Env.J(s.BuildMedia(st)).GetProperty("media");
        foreach (var f in new[] { "title", "artist", "app", "playing", "position", "duration", "canPrev", "canNext", "canPlayPause", "canSeek", "coverPng" })
            Assert.True(m1.TryGetProperty(f, out _), f);
        Assert.Equal("COVERPNG", m1.GetProperty("coverPng").GetString());
        Assert.Equal("Spotify", m1.GetProperty("app").GetString());

        var m2 = Env.J(s.BuildMedia(await svc.PollAsync())).GetProperty("media");
        Assert.False(m2.TryGetProperty("coverPng", out _));

        be.Sessions[0] = MediaTests.S(title: "Next song");
        var m3 = Env.J(s.BuildMedia(await svc.PollAsync())).GetProperty("media");
        Assert.True(m3.TryGetProperty("coverPng", out _));
        Assert.Equal("Next song", m3.GetProperty("title").GetString());
    }

    [Fact]
    public async Task NewSessionGetsCoverAgain()
    {
        var (s, _, be, svc, _) = Setup();
        be.Sessions.Add(MediaTests.S());
        var st = await svc.PollAsync();
        s.BuildMedia(st);
        var (s2, o2, _, _, _) = Setup();
        // другой телефон: у него своя сессия и свой «уже отправлено»
        Assert.True(Env.J(s2.BuildMedia(st)).GetProperty("media").TryGetProperty("coverPng", out _));
        _ = o2;
    }

    [Fact]
    public async Task MediaNullWhenTrackGoes()
    {
        var (s, _, be, svc, _) = Setup();
        be.Sessions.Add(MediaTests.S());
        s.BuildMedia(await svc.PollAsync());
        be.Sessions.Clear();
        Assert.Equal(JsonValueKind.Null, Env.J(s.BuildMedia(await svc.PollAsync())).GetProperty("media").ValueKind);
    }

    [Fact]
    public async Task MediaCommandsGoThroughWhitelist()
    {
        var (s, _, be, svc, _) = Setup();
        be.Sessions.Add(MediaTests.S());
        await svc.PollAsync();
        foreach (var a in new[] { "media_prev", "media_playpause", "media_next", "media_seek_fwd20", "media_seek_back20" })
        {
            var r = Env.J(s.Handle($$"""{"t":"cmd","n":1,"action":"{{a}}"}""").Messages[0]);
            Assert.True(r.GetProperty("ok").GetBoolean(), a);
        }
        await svc.PendingCommand!;
    }

    [Fact]
    public void MediaCommandErrors()
    {
        var (s, _, _, _, _) = Setup();
        var r = Env.J(s.Handle("""{"t":"cmd","n":1,"action":"media_next"}""").Messages[0]);
        Assert.False(r.GetProperty("ok").GetBoolean());
        Assert.Equal("media_unavailable", r.GetProperty("error").GetString());

        r = Env.J(s.Handle("""{"t":"cmd","n":2,"action":"media_next","args":{"x":1}}""").Messages[0]);
        Assert.Equal("bad_args", r.GetProperty("error").GetString());
        r = Env.J(s.Handle("""{"t":"cmd","n":3,"action":"media_seek_fwd20","args":{"seconds":9999}}""").Messages[0]);
        Assert.Equal("bad_args", r.GetProperty("error").GetString());
        r = Env.J(s.Handle("""{"t":"cmd","n":4,"action":"media_seek","args":{}}""").Messages[0]);
        Assert.Equal("unknown_action", r.GetProperty("error").GetString());
    }

    [Fact]
    public void MediaCommandWithoutServiceIsUnsupported()
    {
        var (s, _, _, _, _) = Setup(withMedia: false);
        var r = Env.J(s.Handle("""{"t":"cmd","n":1,"action":"media_next"}""").Messages[0]);
        Assert.Equal("unsupported", r.GetProperty("error").GetString());
    }

    [Fact]
    public async Task UnsupportedByAppIsReported()
    {
        var (s, _, be, svc, _) = Setup();
        be.Sessions.Add(MediaTests.S(seek: false));
        await svc.PollAsync();
        var r = Env.J(s.Handle("""{"t":"cmd","n":1,"action":"media_seek_fwd20"}""").Messages[0]);
        Assert.Equal("unsupported", r.GetProperty("error").GetString());
    }

    [Fact]
    public void CatalogTilesHaveAvailable()
    {
        var (s, _, _, _, e) = Setup();
        var cat = Env.J(s.BuildCatalog());
        var tiles = cat.GetProperty("tiles").EnumerateArray().ToDictionary(t => t.GetProperty("id").GetString()!, t => t.GetProperty("available").GetBoolean());
        Assert.True(tiles["game"]); Assert.True(tiles["docs"]); Assert.True(tiles["dota"]); Assert.True(tiles["site"]);

        e.Probe.Files.Clear(); e.Probe.Dirs.Clear();
        tiles = Env.J(s.BuildCatalog()).GetProperty("tiles").EnumerateArray().ToDictionary(t => t.GetProperty("id").GetString()!, t => t.GetProperty("available").GetBoolean());
        Assert.False(tiles["game"]); Assert.False(tiles["docs"]);
        Assert.True(tiles["dota"]); Assert.True(tiles["site"]);
    }

    [Fact]
    public void AvailabilitySignatureChanges()
    {
        var (_, _, _, _, e) = Setup();
        var a = e.Tiles.AvailabilitySignature();
        e.Probe.Files.Clear();
        Assert.NotEqual(a, e.Tiles.AvailabilitySignature());
    }
}
