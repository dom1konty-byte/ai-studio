using System.Text.Json;
using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public class ClaudeUsageParserTests
{
    [Fact]
    public void ParsesFullResponse()
    {
        var p = ClaudeUsageParser.Parse("""
        {"five_hour":{"utilization":37.5,"resets_at":"2026-12-07T15:00:00.123456+00:00"},
         "seven_day":{"utilization":12,"resets_at":"2026-12-10T09:00:00Z"},
         "seven_day_opus":{"utilization":80,"resets_at":"2026-12-10T09:00:00Z"},
         "seven_day_sonnet":null,"extra_usage":{"x":1}}
        """)!;
        Assert.Equal(37.5, p.FiveHour!.Used);
        Assert.Equal("2026-12-07T15:00:00Z", p.FiveHour.ResetsAt);
        Assert.Equal(12, p.Week!.Used);
        Assert.Equal("Opus", p.WeekModel!.Name);
        Assert.Equal(80, p.WeekModel.Used);
    }

    [Fact]
    public void OffsetIsConvertedToUtc()
    {
        var p = ClaudeUsageParser.Parse("""{"five_hour":{"utilization":1,"resets_at":"2026-12-07T18:00:00+03:00"}}""")!;
        Assert.Equal("2026-12-07T15:00:00Z", p.FiveHour!.ResetsAt);
    }

    [Fact]
    public void ModelWindowPicksSonnetWhenOnlyItExistsOrHigher()
    {
        var a = ClaudeUsageParser.Parse("""{"seven_day_sonnet":{"utilization":5,"resets_at":null}}""")!;
        Assert.Equal("Sonnet", a.WeekModel!.Name);
        Assert.Null(a.WeekModel.ResetsAt);
        var b = ClaudeUsageParser.Parse("""{"seven_day_opus":{"utilization":5},"seven_day_sonnet":{"utilization":9}}""")!;
        Assert.Equal("Sonnet", b.WeekModel!.Name);
    }

    [Fact]
    public void UtilizationIsClampedAndMissingWindowsAreNull()
    {
        var p = ClaudeUsageParser.Parse("""{"five_hour":{"utilization":250},"seven_day":{"utilization":-3}}""")!;
        Assert.Equal(100, p.FiveHour!.Used);
        Assert.Equal(0, p.Week!.Used);
        Assert.Null(p.WeekModel);
    }

    [Theory]
    [InlineData("")] [InlineData("   ")] [InlineData("not json")] [InlineData("[]")] [InlineData("{}")]
    [InlineData("""{"five_hour":null}""")] [InlineData("""{"five_hour":{"utilization":"abc"}}""")]
    [InlineData("""{"five_hour":{"resets_at":"2026-12-07T15:00:00Z"}}""")] [InlineData("""{"five_hour":5}""")]
    public void GarbageIsNull(string json) => Assert.Null(ClaudeUsageParser.Parse(json));

    [Fact]
    public void NullInputIsNull() => Assert.Null(ClaudeUsageParser.Parse(null));
}

public class ClaudeCredentialsTests
{
    [Fact]
    public void ReadsTokenAndMillisecondExpiry()
    {
        var r = ClaudeCredentialsReader.ParseCredentials("""{"claudeAiOauth":{"accessToken":"tok-123","refreshToken":"r","expiresAt":1790000000000}}""", out var c);
        Assert.Equal(CredentialsResult.Ok, r);
        Assert.Equal("tok-123", c!.AccessToken);
        Assert.Equal(DateTimeOffset.FromUnixTimeMilliseconds(1790000000000), c.ExpiresAt);
    }

    [Theory]
    [InlineData("{}", CredentialsResult.NoLogin)]
    [InlineData("""{"claudeAiOauth":{}}""", CredentialsResult.NoLogin)]
    [InlineData("""{"claudeAiOauth":{"accessToken":""}}""", CredentialsResult.NoLogin)]
    [InlineData("""{"claudeAiOauth":{"accessToken":"a b"}}""", CredentialsResult.Unreadable)]
    [InlineData("""{"claudeAiOauth":{"accessToken":"a\r\nX-Evil: 1"}}""", CredentialsResult.Unreadable)]
    [InlineData("nope", CredentialsResult.Unreadable)]
    [InlineData("[]", CredentialsResult.Unreadable)]
    public void BadCredentials(string json, CredentialsResult expected)
    {
        Assert.Equal(expected, ClaudeCredentialsReader.ParseCredentials(json, out var c));
        Assert.Null(c);
    }

    [Fact]
    public void FileTooBigOrMissing()
    {
        var dir = Path.Combine(Path.GetTempPath(), "pkp-cred-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(dir);
        try
        {
            Assert.Equal(CredentialsResult.Missing, ClaudeCredentialsReader.Read(dir, out _));
            File.WriteAllText(Path.Combine(dir, ".credentials.json"), new string(' ', 70 * 1024));
            Assert.Equal(CredentialsResult.Unreadable, ClaudeCredentialsReader.Read(dir, out _));
            File.WriteAllText(Path.Combine(dir, ".credentials.json"), """{"claudeAiOauth":{"accessToken":"t"}}""");
            Assert.Equal(CredentialsResult.Ok, ClaudeCredentialsReader.Read(dir, out var c));
            Assert.Null(c!.ExpiresAt);
        }
        finally { Directory.Delete(dir, true); }
    }
}

public class ClaudeLimitsServiceTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "pkp-lim-" + Guid.NewGuid().ToString("N"));
    private readonly FakeTime _time = new();
    private readonly ListLog _log = new();

    public ClaudeLimitsServiceTests() => Directory.CreateDirectory(_root);
    public void Dispose() { try { Directory.Delete(_root, true); } catch { } }

    private sealed class FakeHttp : IUsageHttp
    {
        public List<string> Tokens { get; } = new();
        public Func<string, UsageHttpResponse> Handler = _ => new UsageHttpResponse(200, "{}");
        public Task<UsageHttpResponse> GetUsageAsync(string t, CancellationToken ct) { Tokens.Add(t); return Task.FromResult(Handler(t)); }
    }

    private string Acc(string name, string? creds)
    {
        var d = Path.Combine(_root, name);
        Directory.CreateDirectory(d);
        if (creds is not null) File.WriteAllText(Path.Combine(d, ".credentials.json"), creds);
        return d;
    }

    private static string Creds(string token, DateTimeOffset? exp = null) =>
        "{\"claudeAiOauth\":{\"accessToken\":\"" + token + "\"" + (exp is null ? "" : ",\"expiresAt\":" + exp.Value.ToUnixTimeMilliseconds()) + "}}";

    private ClaudeLimitsService Svc(FakeHttp http, params (string N, string D)[] a) =>
        new(() => a.Select(x => new ClaudeAccount(x.N, x.D)).ToList(), http, _time, _log);

    private const string Ok = """{"five_hour":{"utilization":10,"resets_at":"2026-01-01T15:00:00Z"},"seven_day":{"utilization":20,"resets_at":"2026-01-05T00:00:00Z"}}""";

    [Fact]
    public async Task OkAccountWithLimits()
    {
        var http = new FakeHttp { Handler = _ => new UsageHttpResponse(200, Ok) };
        var d = Acc("a", Creds("tokA", _time.GetUtcNow().AddHours(1)));
        var r = Assert.Single(await Svc(http, ("Основной", d)).GetAsync());
        Assert.Equal("ok", r.Status);
        Assert.Equal(10, r.FiveHour!.Used);
        Assert.Equal(20, r.Week!.Used);
        Assert.Null(r.WeekModel);
        Assert.Equal(new[] { "tokA" }, http.Tokens);
    }

    [Fact]
    public async Task MissingFileIsNoLogin()
    {
        var http = new FakeHttp();
        var r = Assert.Single(await Svc(http, ("X", Path.Combine(_root, "none"))).GetAsync());
        Assert.Equal("no_login", r.Status);
        Assert.Equal("Нет входа", r.Message);
        Assert.Empty(http.Tokens);
    }

    [Fact]
    public async Task ExpiredTokenIsNotSentAndNeverRefreshed()
    {
        var http = new FakeHttp();
        var d = Acc("a", Creds("tokA", _time.GetUtcNow().AddMinutes(-1)));
        var before = File.ReadAllText(Path.Combine(d, ".credentials.json"));
        var r = Assert.Single(await Svc(http, ("A", d)).GetAsync());
        Assert.Equal("expired", r.Status);
        Assert.Equal("Вход устарел — откройте Claude Code этого аккаунта", r.Message);
        Assert.Empty(http.Tokens);
        Assert.Equal(before, File.ReadAllText(Path.Combine(d, ".credentials.json")));
    }

    [Fact]
    public async Task Http401IsExpired()
    {
        var http = new FakeHttp { Handler = _ => new UsageHttpResponse(401, null) };
        var d = Acc("a", Creds("tokA"));
        Assert.Equal("expired", (await Svc(http, ("A", d)).GetAsync())[0].Status);
    }

    [Theory]
    [InlineData(500, null)] [InlineData(429, null)] [InlineData(302, null)] [InlineData(200, "garbage")] [InlineData(200, "{}")] [InlineData(200, null)]
    public async Task AnythingElseIsErrorWithoutToken(int code, string? body)
    {
        var http = new FakeHttp { Handler = _ => new UsageHttpResponse(code, body) };
        var d = Acc("a", Creds("SECRET-TOKEN-XYZ"));
        var r = Assert.Single(await Svc(http, ("A", d)).GetAsync());
        Assert.Equal("error", r.Status);
        Assert.Equal("Лимиты недоступны", r.Message);
        Assert.DoesNotContain(_log.Lines, l => l.Contains("SECRET-TOKEN-XYZ"));
        Assert.DoesNotContain("SECRET-TOKEN-XYZ", JsonSerializer.Serialize(r));
    }

    [Fact]
    public async Task ExceptionIsErrorAndMessageNotLogged()
    {
        var http = new FakeHttp { Handler = t => throw new HttpRequestException("failed with " + t) };
        var d = Acc("a", Creds("SECRET-TOKEN-XYZ"));
        var r = Assert.Single(await Svc(http, ("A", d)).GetAsync());
        Assert.Equal("error", r.Status);
        Assert.DoesNotContain(_log.Lines, l => l.Contains("SECRET-TOKEN-XYZ"));
    }

    [Fact]
    public async Task ResultIsCachedFiveMinutes()
    {
        var http = new FakeHttp { Handler = _ => new UsageHttpResponse(200, Ok) };
        var svc = Svc(http, ("A", Acc("a", Creds("t"))));
        await svc.GetAsync(); await svc.GetAsync();
        Assert.Single(http.Tokens);
        _time.Advance(TimeSpan.FromMinutes(4)); await svc.GetAsync();
        Assert.Single(http.Tokens);
        _time.Advance(TimeSpan.FromMinutes(2)); await svc.GetAsync();
        Assert.Equal(2, http.Tokens.Count);
    }

    [Fact]
    public async Task TwoAccountsAreIndependent()
    {
        var http = new FakeHttp { Handler = t => t == "t1" ? new UsageHttpResponse(200, Ok) : new UsageHttpResponse(401, null) };
        var r = await Svc(http, ("Один", Acc("a", Creds("t1"))), ("Два", Acc("b", Creds("t2")))).GetAsync();
        Assert.Equal(new[] { "ok", "expired" }, r.Select(x => x.Status));
        Assert.Equal(new[] { "Один", "Два" }, r.Select(x => x.Name));
    }

    [Fact]
    public async Task WireFormatMatchesProtocol()
    {
        var http = new FakeHttp { Handler = _ => new UsageHttpResponse(200, Ok) };
        var r = await Svc(http, ("A", Acc("a", Creds("t"))), ("B", Path.Combine(_root, "none"))).GetAsync();
        var snap = new StudioSnapshot(new StudioGh(true, null, Array.Empty<StudioRun>()), Array.Empty<StudioProject>(),
            new[] { new StudioSession("p", "", "pc", 1, 2, "A") }, _time.GetUtcNow(), r);
        var j = JsonDocument.Parse(ProtocolSession.BuildStudio(snap)).RootElement;
        Assert.Equal("A", j.GetProperty("sessions")[0].GetProperty("account").GetString());
        var a = j.GetProperty("accounts")[0];
        Assert.Equal("ok", a.GetProperty("status").GetString());
        Assert.False(a.TryGetProperty("message", out _));
        Assert.Equal(10, a.GetProperty("fiveHour").GetProperty("used").GetDouble());
        Assert.Equal("2026-01-01T15:00:00Z", a.GetProperty("fiveHour").GetProperty("resetsAt").GetString());
        Assert.Equal(JsonValueKind.Null, a.GetProperty("weekModel").ValueKind);
        var b = j.GetProperty("accounts")[1];
        Assert.Equal("no_login", b.GetProperty("status").GetString());
        Assert.Equal(JsonValueKind.Null, b.GetProperty("fiveHour").ValueKind);
        Assert.Equal("Нет входа", b.GetProperty("message").GetString());
    }

    [Fact]
    public void AccountListNormalization()
    {
        Assert.Equal(ClaudeAccount.Default, Assert.Single(ClaudeAccount.Normalize(null)));
        var l = ClaudeAccount.Normalize(new[] { new ClaudeAccount("", "x"), new ClaudeAccount("A", " "), new ClaudeAccount("A", "d1"), new ClaudeAccount("a", "d2"), new ClaudeAccount("B\n", "d3") });
        Assert.Equal(new[] { "A", "B" }, l.Select(x => x.Name));
        Assert.Equal(ClaudeAccount.MaxAccounts, ClaudeAccount.Normalize(Enumerable.Range(0, 9).Select(i => new ClaudeAccount("n" + i, "d" + i))).Count);
    }
}

public class ClaudeSessionsMultiAccountTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "pkp-ms-" + Guid.NewGuid().ToString("N"));
    private readonly FakeTime _time = new();
    public void Dispose() { try { Directory.Delete(_root, true); } catch { } }

    private void Session(string account, string name, TimeSpan age)
    {
        var d = Path.Combine(_root, account, "projects", "p");
        Directory.CreateDirectory(d);
        var f = Path.Combine(d, name + ".jsonl");
        File.WriteAllText(f, JsonSerializer.Serialize(new { type = "user", cwd = @"C:\w\" + name, gitBranch = "main", timestamp = "2026-01-01T11:50:00.000Z", message = new { role = "user", content = "hi" } }) + "\n");
        File.SetLastWriteTimeUtc(f, (_time.GetUtcNow() - age).UtcDateTime);
    }

    [Fact]
    public void SessionsCarryAccountName()
    {
        Session("one", "s1", TimeSpan.FromMinutes(3));
        Session("two", "s2", TimeSpan.FromMinutes(1));
        var sc = new ClaudeSessionScanner(() => new ClaudeAccount[] { new ClaudeAccount("Основной", Path.Combine(_root, "one")), new ClaudeAccount("Второй", Path.Combine(_root, "two")) }, _time);
        var r = sc.Scan();
        Assert.Equal(new[] { "Второй", "Основной" }, r.Select(x => x.Account));
        Assert.Equal(new[] { "s2", "s1" }, r.Select(x => x.Project));
    }
}
