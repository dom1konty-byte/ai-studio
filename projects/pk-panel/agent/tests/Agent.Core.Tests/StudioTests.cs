using System.Text;
using System.Text.Json;
using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public sealed class FakeGh : IGhClient
{
    public Dictionary<string, GhResult> Answers { get; } = new();
    public List<string> Calls { get; } = new();
    public GhResult Default = GhResult.Fail(1, "HTTP 404");
    public Task<GhResult> ApiAsync(string endpoint, CancellationToken ct)
    {
        lock (Calls) Calls.Add(endpoint);
        return Task.FromResult(Answers.TryGetValue(endpoint, out var r) ? r : Default);
    }
}

public class GhTests
{
    internal static string RunJson(string name, string path, string status, string? conclusion, string updated, string branch = "pk-panel", string? title = "feat: x") =>
        $$"""{"name":"{{name}}","path":"{{path}}","status":"{{status}}","conclusion":{{(conclusion is null ? "null" : "\"" + conclusion + "\"")}},"head_branch":"{{branch}}","run_started_at":"2026-12-06T10:00:00Z","created_at":"2026-12-06T09:59:00Z","updated_at":"{{updated}}","display_title":"{{title}}"}""";

    internal static string Wrap(params string[] runs) => "{\"total_count\":" + runs.Length + ",\"workflow_runs\":[" + string.Join(",", runs) + "]}";

    [Fact]
    public void ParsesRunsAndTakesSlugFromWorkflowFileName()
    {
        var json = Wrap(RunJson("Сборка ПК-панели", ".github/workflows/pk-panel.yml", "completed", "success", "2026-12-06T10:05:00Z"));
        var runs = GhRuns.Parse(json)!;
        var r = Assert.Single(runs);
        Assert.Equal("pk-panel", r.Project);
        Assert.Equal("Сборка ПК-панели", r.Name);
        Assert.Equal("pk-panel", r.Branch);
        Assert.Equal("completed", r.Status);
        Assert.Equal("success", r.Conclusion);
        Assert.Equal("2026-12-06T10:00:00Z", r.StartedAt);
        Assert.Equal("2026-12-06T10:05:00Z", r.UpdatedAt);
        Assert.Equal("feat: x", r.Title);
    }

    [Theory]
    [InlineData("queued", "queued")] [InlineData("in_progress", "in_progress")] [InlineData("completed", "completed")]
    [InlineData("waiting", "queued")] [InlineData("requested", "queued")] [InlineData("pending", "queued")] [InlineData(null, "queued")]
    public void NormalizesStatus(string? raw, string expected) => Assert.Equal(expected, GhRuns.NormalizeStatus(raw));

    [Theory]
    [InlineData("success", "success")] [InlineData("failure", "failure")] [InlineData("timed_out", "failure")] [InlineData("startup_failure", "failure")]
    [InlineData("cancelled", "cancelled")] [InlineData("skipped", "cancelled")] [InlineData("neutral", "cancelled")] [InlineData("weird", null)] [InlineData(null, null)]
    public void NormalizesConclusion(string? raw, string? expected) => Assert.Equal(expected, GhRuns.NormalizeConclusion(raw));

    [Fact]
    public void ConclusionIsNullUnlessCompleted()
    {
        var json = Wrap(RunJson("A", ".github/workflows/a.yml", "in_progress", "success", "2026-12-06T10:05:00Z"));
        Assert.Null(GhRuns.Parse(json)![0].Conclusion);
    }

    [Fact]
    public void LimitsToEightNewestFirst()
    {
        var runs = Enumerable.Range(0, 20).Select(i =>
            RunJson("W" + i, $".github/workflows/p{i}.yml", "completed", "success", $"2026-12-06T10:{i:00}:00Z")).ToArray();
        var res = GhRuns.Parse(Wrap(runs))!;
        Assert.Equal(8, res.Count);
        Assert.Equal("p19", res[0].Project);
        Assert.Equal("p12", res[7].Project);
    }

    [Theory]
    [InlineData(".github/workflows/pk-panel.yml", "x", "pk-panel")]
    [InlineData(".github/workflows/pk-panel.yml@refs/heads/main", "x", "pk-panel")]
    [InlineData(null, "Build Moy Sait!", "build-moy-sait")]
    [InlineData("", "Чистка", "")]
    public void ProjectSlug(string? path, string name, string expected) => Assert.Equal(expected, GhRuns.ProjectFrom(path, name));

    [Theory]
    [InlineData("")] [InlineData("not json")] [InlineData("[]")] [InlineData("{}")] [InlineData("{\"workflow_runs\":5}")]
    public void BadJsonReturnsNull(string json) => Assert.Null(GhRuns.Parse(json));

    [Fact]
    public void StringsAreCleaned()
    {
        var json = Wrap(RunJson("A\\nB\\u0007", ".github/workflows/a.yml", "completed", "failure", "2026-12-06T10:05:00Z", title: new string('x', 200)));
        var r = GhRuns.Parse(json)![0];
        Assert.DoesNotContain('\n', r.Name);
        Assert.DoesNotContain('\u0007', r.Name);
        Assert.Equal(80, r.Title!.Length);
    }

    // ---- репозиторий и эндпоинты ----
    [Theory]
    [InlineData("dom1konty-byte/ai-studio", true)] [InlineData("a/b", true)] [InlineData("owner/na.me_x-1", true)]
    [InlineData("", false)] [InlineData("owner", false)] [InlineData("owner/", false)] [InlineData("/name", false)]
    [InlineData("a/b/c", false)] [InlineData("a b/c", false)] [InlineData("a/../b", false)] [InlineData("../a", false)]
    [InlineData("a/b;rm", false)] [InlineData("a/b?x=1", false)] [InlineData("-a/b", false)] [InlineData("a/b\n", false)] [InlineData("a/..", false)]
    public void RepoFormatIsStrict(string repo, bool ok) => Assert.Equal(ok, GhEndpoints.IsValidRepo(repo));

    [Fact]
    public void EndpointBuildersRejectBadInput()
    {
        Assert.Throws<ArgumentException>(() => GhEndpoints.Runs("bad"));
        Assert.Throws<ArgumentException>(() => GhEndpoints.Readme("a/b", "../x"));
        Assert.Throws<ArgumentException>(() => GhEndpoints.Readme("a/b", "Main"));
        Assert.Equal("repos/a/b/actions/runs?per_page=20", GhEndpoints.Runs("a/b"));
        Assert.Equal("repos/a/b/contents/projects/README.md?ref=pk-panel", GhEndpoints.Readme("a/b", "pk-panel"));
    }

    [Theory]
    [InlineData("repos/a/b/actions/runs?per_page=20", true)]
    [InlineData("repos/a/b/contents/projects/README.md?ref=main", true)]
    [InlineData("repos/a/b/contents/projects/README.md?ref=pk-panel", true)]
    [InlineData("user", false)] [InlineData("repos/a/b/actions/runs?per_page=100", false)]
    [InlineData("repos/a/b/contents/projects/README.md?ref=a&x=1", false)] [InlineData("repos/a/b/issues", false)]
    [InlineData("repos/a/b/contents/projects/README.md?ref=../x", false)] [InlineData("graphql", false)]
    [InlineData("repos/a/b/actions/runs?per_page=20 --method DELETE", false)] [InlineData(null, false)]
    public void RunnerWhitelist(string? ep, bool ok) => Assert.Equal(ok, GhEndpoints.IsAllowed(ep));

    // ---- ошибки ----
    [Fact]
    public void ErrorTexts()
    {
        Assert.Contains("не найден", GhErrors.Describe(GhResult.Missing));
        Assert.Contains("15 секунд", GhErrors.Describe(GhResult.Timeout));
        Assert.Contains("gh auth login", GhErrors.Describe(GhResult.Fail(4, "To get started with GitHub CLI, please run:  gh auth login")));
        Assert.Contains("gh auth login", GhErrors.Describe(GhResult.Fail(1, "gh: Bad credentials (HTTP 401)")));
        Assert.Contains("не найден", GhErrors.Describe(GhResult.Fail(1, "gh: Not Found (HTTP 404)")));
        Assert.Contains("код 7", GhErrors.Describe(GhResult.Fail(7, "???")));
    }
}

public class ReadmeTests
{
    private const string Readme = """
# Проекты студии

Создать новый: `/new-project`.

| Имя | Папка | Тип | Этап | Ветка | Создан |
|---|---|---|---|---|---|
| Чистка ПК | [`chistka-pk`](chistka-pk/) | Программа Windows | Готово (1.4.3) | `chistka-pk` | 2026-11-27 |
| ПК-панель | [`pk-panel`](pk-panel/) | Android-приложение | ТЗ ✅ ждёт «да» | `pk-panel` | 2026-12-06 |
| **Мой сайт** | [`moy-sait`](moy-sait/) | Сайт | Разработка | `moy-sait` | 2026-12-07 |
| Кривой | [`Bad Slug`](x/) | Сайт | Бриф | `x` | 2026-12-07 |
""";

    [Fact]
    public void ParsesTable()
    {
        var p = ProjectsReadme.Parse(Readme);
        Assert.Equal(3, p.Count);
        Assert.Equal(new StudioProject("chistka-pk", "Чистка ПК", "Готово (1.4.3)", false), p[0]);
        Assert.Equal(new StudioProject("pk-panel", "ПК-панель", "ТЗ ✅ ждёт «да»", true), p[1]);
        Assert.Equal("Мой сайт", p[2].Name);
        Assert.False(p[2].WaitingYes);
    }

    [Theory]
    [InlineData("ТЗ ✅ ждёт «да»", true)] [InlineData("Дизайн ✅ ждет \"да\"", true)] [InlineData("Выпуск ✅ ждёт “да”", true)]
    [InlineData("Дизайн ✅ ждёт да", true)]
    [InlineData("Разработка", false)] [InlineData("Готово", false)] [InlineData("ждёт ответа", false)] [InlineData("ТЗ ✅", false)]
    public void WaitingYes(string stage, bool expected) => Assert.Equal(expected, ProjectsReadme.IsWaitingYes(stage));

    [Fact]
    public void FallsBackToBranchColumn()
    {
        var md = "| Имя | Тип | Этап | Ветка |\n|---|---|---|---|\n| Х | Сайт | Бриф | `x-site` |\n";
        Assert.Equal("x-site", ProjectsReadme.Parse(md).Single().Slug);
    }

    [Fact]
    public void NoTableMeansEmpty()
    {
        Assert.Empty(ProjectsReadme.Parse("просто текст\n\n- пункт"));
        Assert.Empty(ProjectsReadme.Parse(""));
        Assert.Empty(ProjectsReadme.Parse("| a | b | c |\n|---|---|---|\n| 1 | 2 | 3 |"));
    }

    [Fact]
    public void LimitsTo20Projects()
    {
        var sb = new StringBuilder("| Имя | Папка | Тип | Этап | Ветка |\n|---|---|---|---|---|\n");
        for (var i = 0; i < 30; i++) sb.Append($"| P{i} | `p{i}` | T | Бриф | `p{i}` |\n");
        Assert.Equal(20, ProjectsReadme.Parse(sb.ToString()).Count);
    }

    [Fact]
    public void DecodesContentsApi()
    {
        var b64 = Convert.ToBase64String(Encoding.UTF8.GetBytes("# Привет\n"));
        var json = "{\"encoding\":\"base64\",\"content\":\"" + b64[..8] + "\\n" + b64[8..] + "\\n\"}";
        Assert.Equal("# Привет\n", ProjectsReadme.DecodeContents(json));
        Assert.Null(ProjectsReadme.DecodeContents("{\"content\":\"!!!\",\"encoding\":\"base64\"}"));
        Assert.Null(ProjectsReadme.DecodeContents("{\"content\":\"AAAA\",\"encoding\":\"none\"}"));
        Assert.Null(ProjectsReadme.DecodeContents("[]"));
        Assert.Null(ProjectsReadme.DecodeContents("x"));
    }
}

public class StudioServiceTests
{
    private static string Contents(string md) => "{\"encoding\":\"base64\",\"content\":\"" + Convert.ToBase64String(Encoding.UTF8.GetBytes(md)) + "\"}";
    private const string Repo = "o/r";
    private const string MainMd = "| Имя | Папка | Тип | Этап | Ветка |\n|---|---|---|---|---|\n| Один | `one` | T | Разработка | `one` |\n| Два | `two` | T | Готово (1.0) | `two` |\n";
    private const string BranchMd = "| Имя | Папка | Тип | Этап | Ветка |\n|---|---|---|---|---|\n| Один | `one` | T | Дизайн ✅ ждёт «да» | `one` |\n";

    private static (StudioService svc, FakeGh gh, FakeTime time) Make(ClaudeSessionScanner? scanner = null)
    {
        var gh = new FakeGh();
        gh.Answers[GhEndpoints.Runs(Repo)] = GhResult.Success(GhTests.Wrap(GhTests.RunJson("W", ".github/workflows/one.yml", "completed", "success", "2026-12-06T10:00:00Z")));
        gh.Answers[GhEndpoints.Readme(Repo, "main")] = GhResult.Success(Contents(MainMd));
        gh.Answers[GhEndpoints.Readme(Repo, "one")] = GhResult.Success(Contents(BranchMd));
        var time = new FakeTime();
        return (new StudioService(gh, scanner, () => Repo, time, new ListLog()), gh, time);
    }

    [Fact]
    public async Task CollectsRunsAndProjectsWithBranchStage()
    {
        var (svc, gh, _) = Make();
        var snap = await svc.RefreshAsync();
        Assert.True(snap.Gh.Ok);
        Assert.Null(snap.Gh.Error);
        Assert.Single(snap.Gh.Runs);
        Assert.Equal(2, snap.Projects.Count);
        var one = snap.Projects.Single(p => p.Slug == "one");
        Assert.Equal("Дизайн ✅ ждёт «да»", one.Stage);
        Assert.True(one.WaitingYes);
        Assert.Equal("Готово (1.0)", snap.Projects.Single(p => p.Slug == "two").Stage);
        Assert.DoesNotContain(GhEndpoints.Readme(Repo, "two"), gh.Calls); // готовый проект: ветку не читаем
        Assert.Same(snap, svc.Last);
    }

    [Fact]
    public async Task ReadmeIsCached()
    {
        var (svc, gh, time) = Make();
        await svc.RefreshAsync();
        var first = gh.Calls.Count;
        time.Advance(TimeSpan.FromSeconds(30));
        await svc.RefreshAsync();
        Assert.Equal(first + 1, gh.Calls.Count); // только runs
        time.Advance(TimeSpan.FromSeconds(200));
        await svc.RefreshAsync();
        Assert.True(gh.Calls.Count > first + 2);
    }

    [Fact]
    public async Task GhMissingGivesOkFalseWithMessage()
    {
        var (svc, gh, _) = Make();
        gh.Answers[GhEndpoints.Runs(Repo)] = GhResult.Missing;
        var snap = await svc.RefreshAsync();
        Assert.False(snap.Gh.Ok);
        Assert.Contains("gh не найден", snap.Gh.Error);
        Assert.Empty(snap.Gh.Runs);
        Assert.Empty(snap.Projects);
        Assert.Single(gh.Calls); // дальше не ходим
    }

    [Fact]
    public async Task NotLoggedInMessage()
    {
        var (svc, gh, _) = Make();
        gh.Answers[GhEndpoints.Runs(Repo)] = GhResult.Fail(4, "To get started with GitHub CLI, please run:  gh auth login");
        Assert.Contains("gh auth login", (await svc.RefreshAsync()).Gh.Error);
    }

    [Fact]
    public async Task BadRepoSettingNeverCallsGh()
    {
        var gh = new FakeGh();
        var svc = new StudioService(gh, null, () => "bad repo;x", new FakeTime(), new ListLog());
        var snap = await svc.RefreshAsync();
        Assert.False(snap.Gh.Ok);
        Assert.Empty(gh.Calls);
    }

    [Fact]
    public async Task ReadmeFailureKeepsLastProjects()
    {
        var (svc, gh, time) = Make();
        await svc.RefreshAsync();
        time.Advance(TimeSpan.FromSeconds(300));
        gh.Answers[GhEndpoints.Readme(Repo, "main")] = GhResult.Fail(1, "HTTP 500");
        var snap = await svc.RefreshAsync();
        Assert.True(snap.Gh.Ok);
        Assert.Equal(2, snap.Projects.Count);
    }

    [Fact]
    public async Task StudioMessageShape()
    {
        var (svc, gh, _) = Make();
        var j = Env.J(ProtocolSession.BuildStudio(await svc.RefreshAsync()));
        Assert.Equal("studio", j.GetProperty("t").GetString());
        var g = j.GetProperty("gh");
        Assert.True(g.GetProperty("ok").GetBoolean());
        Assert.False(g.TryGetProperty("error", out _));
        var run = g.GetProperty("runs")[0];
        foreach (var f in new[] { "project", "name", "branch", "status", "conclusion", "startedAt", "updatedAt" }) Assert.True(run.TryGetProperty(f, out _), f);
        var pr = j.GetProperty("projects")[0];
        foreach (var f in new[] { "slug", "name", "stage", "waitingYes" }) Assert.True(pr.TryGetProperty(f, out _), f);
        Assert.Equal(JsonValueKind.Array, j.GetProperty("sessions").ValueKind);

        gh.Answers[GhEndpoints.Runs(Repo)] = GhResult.Missing;
        var bad = Env.J(ProtocolSession.BuildStudio(await svc.RefreshAsync()));
        Assert.False(bad.GetProperty("gh").GetProperty("ok").GetBoolean());
        Assert.True(bad.GetProperty("gh").TryGetProperty("error", out _));
    }

    [Fact]
    public async Task StudioSentAtEntryOnlyWhenAvailable()
    {
        var (svc, _, _) = Make();
        var e = new Env();
        AgentContext Ctx() => new()
        {
            AgentName = "T", AgentVersion = "1.0.0", Pin = e.Pin, Devices = e.Devices, Limiter = e.Limiter, Confirmations = e.Confirm,
            Tiles = e.Tiles, Audio = e.Audio, Power = e.Power, Launcher = e.Launcher, Log = e.Log, Time = e.Time, Studio = svc, CertSha256Hex = Env.CertHex,
        };
        ProtocolSession NewS() { var s = new ProtocolSession(Ctx(), System.Net.IPAddress.Parse("192.168.1.50")); s.Start(); return s; }

        var pino1 = e.Pin.Open();
        var o1 = NewS().Handle($$"""{"t":"pair","pin":"{{pino1}}","cb":"{{Env.Cb(pino1)}}","device":"P"}""");
        Assert.Equal(new[] { "paired", "catalog" }, o1.Messages.Select(Env.Type));
        await svc.RefreshAsync();
        var pino2 = e.Pin.Open();
        var o2 = NewS().Handle($$"""{"t":"pair","pin":"{{pino2}}","cb":"{{Env.Cb(pino2)}}","device":"P2"}""");
        Assert.Equal(new[] { "paired", "catalog", "studio" }, o2.Messages.Select(Env.Type));
    }
}

public class ClaudeSessionTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "pkp-sessions-" + Guid.NewGuid().ToString("N"));
    private readonly FakeTime _time = new();

    public ClaudeSessionTests() => Directory.CreateDirectory(_root);
    public void Dispose() { try { Directory.Delete(_root, true); } catch { } }

    private static string UserLine(string text, string cwd = @"C:\Users\D\ai-studio", string branch = "pk-panel", string ts = "2026-01-01T11:30:00.000Z") =>
        JsonSerializer.Serialize(new { type = "user", cwd, gitBranch = branch, timestamp = ts, message = new { role = "user", content = text } });

    private string Write(string dir, string name, IEnumerable<string> lines, TimeSpan age)
    {
        var d = Path.Combine(_root, dir);
        Directory.CreateDirectory(d);
        var f = Path.Combine(d, name);
        File.WriteAllLines(f, lines);
        File.SetLastWriteTimeUtc(f, (_time.GetUtcNow() - age).UtcDateTime);
        return f;
    }

    private ClaudeSessionScanner Scanner() => new(_root, _time, new ListLog());

    [Fact]
    public void FindsRecentSessionWithProjectFromBranchAndTitle()
    {
        Write("C--Users-D-ai-studio", "a.jsonl", new[] { "{\"type\":\"summary\"}", UserLine("Проект: ПК-панель. Задача: сделать плитки") }, TimeSpan.FromMinutes(2));
        var s = Assert.Single(Scanner().Scan());
        Assert.Equal("pk-panel", s.Project);
        Assert.Equal("pc", s.Where);
        Assert.Equal("Проект: ПК-панель. Задача: сделать плитки", s.Title);
        Assert.Equal(2, s.IdleMinutes);
        Assert.Equal(28, s.ActiveMinutes); // с 11:30 до последней записи в 11:58
    }

    [Fact]
    public void OldFilesAreSkipped()
    {
        Write("p", "old.jsonl", new[] { UserLine("hi") }, TimeSpan.FromMinutes(11));
        Write("p", "new.jsonl", new[] { UserLine("hello") }, TimeSpan.FromMinutes(9));
        var s = Assert.Single(Scanner().Scan());
        Assert.Equal("hello", s.Title);
    }

    [Fact]
    public void OnlyJsonlAtTopLevelOfProjectDir()
    {
        Write("p", "a.txt", new[] { "x" }, TimeSpan.FromMinutes(1));
        Write(Path.Combine("p", "sub"), "b.jsonl", new[] { UserLine("nested") }, TimeSpan.FromMinutes(1));
        Assert.Empty(Scanner().Scan());
    }

    [Fact]
    public void MissingRootIsEmpty() =>
        Assert.Empty(new ClaudeSessionScanner(Path.Combine(_root, "nope"), _time).Scan());

    [Fact]
    public void NewestFirstAndAtMostTen()
    {
        for (var i = 0; i < 14; i++) Write("p", $"s{i}.jsonl", new[] { UserLine("t" + i, cwd: @"C:\work\app" + i) }, TimeSpan.FromSeconds(10 + i));
        var res = Scanner().Scan();
        Assert.Equal(10, res.Count);
        Assert.Equal("app0", res[0].Project);
    }

    [Fact]
    public void TitleIsCutTo60AndSecretsRemoved()
    {
        var text = "token=ghp_abcdefghijklmnopqrstuvwxyz0123456789 and password: hunter2 sk-ant-api03-ABCDEFGH " + new string('я', 100);
        var head = ClaudeSessionParser.ParseHead(new[] { UserLine(text) });
        Assert.DoesNotContain("ghp_", head.Title);
        Assert.DoesNotContain("hunter2", head.Title);
        Assert.DoesNotContain("sk-ant", head.Title);
        Assert.True(head.Title!.Length <= 60);
    }

    [Theory]
    [InlineData("ключ ghp_ABCDEFGH1234")] [InlineData("Authorization: Bearer abc.def.ghi")] [InlineData("https://user:pass@host/x")]
    [InlineData("123456789:AAHdqTcvCH1vGWJxfSeofSAs0K5PALDsaw")] [InlineData("AKIAIOSFODNN7EXAMPLE")]
    [InlineData("0123456789abcdef0123456789abcdef0123")]
    public void ScrubberRemovesSecrets(string text)
    {
        var r = SecretScrubber.Scrub(text);
        Assert.Contains("***", r);
        Assert.DoesNotContain("ghp_ABC", r); Assert.DoesNotContain("pass@", r); Assert.DoesNotContain("AKIAIOSFODNN7", r);
        Assert.DoesNotContain("0123456789abcdef", r); Assert.DoesNotContain("AAHdq", r);
    }

    [Fact]
    public void ScrubberKeepsNormalText() =>
        Assert.Equal("Сделать плитки для ПК-панели и проверить сборку", SecretScrubber.Scrub("Сделать плитки для ПК-панели и проверить сборку"));

    [Fact]
    public void TitleSkipsServiceMessagesAndMeta()
    {
        var lines = new[]
        {
            JsonSerializer.Serialize(new { type = "user", isMeta = true, message = new { role = "user", content = "meta text" } }),
            UserLine("<command-name>/clear</command-name>"),
            UserLine("<system-reminder>x</system-reminder>"),
            JsonSerializer.Serialize(new { type = "user", message = new { role = "user", content = new object[] { new { type = "tool_result", content = "r" } } } }),
            JsonSerializer.Serialize(new { type = "user", message = new { role = "user", content = new object[] { new { type = "text", text = "  настоящий   вопрос " } } } }),
        };
        Assert.Equal("настоящий вопрос", ClaudeSessionParser.ParseHead(lines).Title);
    }

    [Fact]
    public void BrokenLinesAreSkipped()
    {
        var head = ClaudeSessionParser.ParseHead(new[] { "{oops", "", "[1,2]", "null", UserLine("ok") });
        Assert.Equal("ok", head.Title);
    }

    [Fact]
    public void NoUserMessageGivesEmptyTitle()
    {
        Write("p", "a.jsonl", new[] { "{\"type\":\"summary\",\"cwd\":\"C:\\\\x\\\\myapp\"}" }, TimeSpan.FromMinutes(1));
        var s = Assert.Single(Scanner().Scan());
        Assert.Equal("", s.Title);
        Assert.Equal("myapp", s.Project);
    }

    [Theory]
    [InlineData(@"C:\Users\D\ai-studio", "pk-panel", "x", "pk-panel")]
    [InlineData(@"C:\Users\D\ai-studio", "main", "x", "ai-studio")]
    [InlineData(@"C:\Users\D\ai-studio", null, "x", "ai-studio")]
    [InlineData(@"C:\Users\D\ai-studio\projects\moy-sait", "main", "x", "moy-sait")]
    [InlineData(@"/home/u/ai-studio", "ai-office", "x", "ai-office")]
    [InlineData(@"C:\Work\Мой Проект", "feature", "x", "Мой Проект")]
    [InlineData(null, null, "C--Users-D-ai-studio", "ai-studio")]
    [InlineData(null, null, "C--Work-calc", "calc")]
    public void ProjectName(string? cwd, string? branch, string dir, string expected) =>
        Assert.Equal(expected, ClaudeSessionParser.ProjectName(cwd, branch, dir));

    [Fact]
    public void UnreadableFileIsSkippedNotFatal()
    {
        var f = Write("p", "a.jsonl", new[] { UserLine("x") }, TimeSpan.FromMinutes(1));
        Write("p", "b.jsonl", new[] { UserLine("y") }, TimeSpan.FromMinutes(1));
        // Файл, который пишет другой процесс, читается (FileShare.ReadWrite).
        using var writer = new FileStream(f, FileMode.Append, FileAccess.Write, FileShare.ReadWrite);
        Assert.Equal(2, Scanner().Scan().Count);
    }
}
