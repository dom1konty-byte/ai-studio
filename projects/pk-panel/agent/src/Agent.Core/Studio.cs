using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace PkPanel.Agent.Core;

public sealed record StudioRun(string Project, string Name, string? Title, string Branch, string Status, string? Conclusion, string? StartedAt, string? UpdatedAt);

public sealed record StudioProject(string Slug, string Name, string Stage, bool WaitingYes);

/// <summary>ActiveMinutes — сколько идёт сессия (от первого сообщения до последней записи); IdleMinutes — сколько минут назад была последняя запись.</summary>
public sealed record StudioSession(string Project, string Title, string Where, int ActiveMinutes, int IdleMinutes, string Account = "");

public sealed record StudioGh(bool Ok, string? Error, IReadOnlyList<StudioRun> Runs);

public sealed record StudioSnapshot(StudioGh Gh, IReadOnlyList<StudioProject> Projects, IReadOnlyList<StudioSession> Sessions, DateTimeOffset At, IReadOnlyList<AccountLimits>? Accounts = null);

/// <summary>Результат запуска gh: подделывается в тестах.</summary>
public sealed record GhResult(bool Ok, string Output, int ExitCode, string Stderr, bool NotInstalled = false, bool TimedOut = false)
{
    public static GhResult Success(string output) => new(true, output, 0, "");
    public static GhResult Fail(int code, string stderr) => new(false, "", code, stderr);
    public static readonly GhResult Missing = new(false, "", -1, "", NotInstalled: true);
    public static readonly GhResult Timeout = new(false, "", -1, "", TimedOut: true);
}

public interface IGhClient
{
    /// <summary>gh api &lt;endpoint&gt;. Эндпоинт — только из GhEndpoints (белый список).</summary>
    Task<GhResult> ApiAsync(string endpoint, CancellationToken ct);
}

public static partial class GhEndpoints
{
    public const string DefaultRepo = "dom1konty-byte/ai-studio";

    [GeneratedRegex(@"^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})/[A-Za-z0-9_.-]{1,100}\z")] private static partial Regex RepoRx();
    [GeneratedRegex(@"^[a-z0-9-]{1,40}\z")] private static partial Regex SlugRx();
    [GeneratedRegex(@"^repos/[A-Za-z0-9-]{1,39}/[A-Za-z0-9_.-]{1,100}/(?:actions/runs\?per_page=20|contents/projects/README\.md\?ref=(?:main|[a-z0-9-]{1,40}))\z")] private static partial Regex AllowedRx();

    /// <summary>Строго owner/name.</summary>
    public static bool IsValidRepo(string? repo) =>
        repo is not null && RepoRx().IsMatch(repo) && !repo.Split('/').Any(p => p is "." or "..");

    public static bool IsValidSlug(string? slug) => slug is not null && SlugRx().IsMatch(slug);

    public static string Runs(string repo) => IsValidRepo(repo) ? $"repos/{repo}/actions/runs?per_page=20" : throw new ArgumentException("repo");

    public static string Readme(string repo, string gitRef)
    {
        if (!IsValidRepo(repo) || (gitRef != "main" && !IsValidSlug(gitRef))) throw new ArgumentException("repo/ref");
        return $"repos/{repo}/contents/projects/README.md?ref={gitRef}";
    }

    /// <summary>Исполнитель gh отказывается от всего, что не из этого списка.</summary>
    public static bool IsAllowed(string? endpoint) => endpoint is not null && AllowedRx().IsMatch(endpoint);
}

public static class GhErrors
{
    public static string Describe(GhResult r)
    {
        if (r.NotInstalled) return "gh не найден: установите GitHub CLI (в Program Files) и выполните «gh auth login»";
        if (r.TimedOut) return "gh не ответил за 15 секунд";
        var e = r.Stderr ?? "";
        if (Has(e, "gh auth login") || Has(e, "not logged in") || Has(e, "authentication") || Has(e, "HTTP 401") || Has(e, "bad credentials"))
            return "gh не вошёл в аккаунт: выполните «gh auth login» на ПК";
        if (Has(e, "rate limit")) return "лимит запросов GitHub, повторю позже";
        if (Has(e, "HTTP 404")) return "репозиторий не найден или нет доступа";
        if (Has(e, "HTTP 403")) return "GitHub отказал в доступе";
        if (Has(e, "no such host") || Has(e, "could not resolve") || Has(e, "dial tcp") || Has(e, "network") || Has(e, "timeout"))
            return "нет связи с GitHub";
        return $"gh вернул ошибку (код {r.ExitCode})";
    }

    private static bool Has(string s, string part) => s.Contains(part, StringComparison.OrdinalIgnoreCase);
}

public static class GhRuns
{
    public const int MaxRuns = 8;

    /// <summary>Разбор ответа actions/runs. null — ответ не похож на ожидаемый.</summary>
    public static List<StudioRun>? Parse(string json)
    {
        JsonDocument doc;
        try { doc = JsonDocument.Parse(json, new JsonDocumentOptions { MaxDepth = 16 }); }
        catch (JsonException) { return null; }
        using (doc)
        {
            if (doc.RootElement.ValueKind != JsonValueKind.Object ||
                !doc.RootElement.TryGetProperty("workflow_runs", out var arr) || arr.ValueKind != JsonValueKind.Array) return null;

            var list = new List<(DateTimeOffset Sort, StudioRun Run)>();
            foreach (var r in arr.EnumerateArray())
            {
                if (r.ValueKind != JsonValueKind.Object) continue;
                var name = Clean(Str(r, "name"), 80);
                var status = NormalizeStatus(Str(r, "status"));
                var updated = Time(Str(r, "updated_at"));
                var started = Time(Str(r, "run_started_at")) ?? Time(Str(r, "created_at"));
                var title = Clean(Str(r, "display_title"), 80);
                var run = new StudioRun(
                    ProjectFrom(Str(r, "path"), name),
                    name,
                    title.Length == 0 ? null : title,
                    Clean(Str(r, "head_branch"), 60),
                    status,
                    status == "completed" ? NormalizeConclusion(Str(r, "conclusion")) : null,
                    started?.ToString("yyyy-MM-ddTHH:mm:ssZ", CultureInfo.InvariantCulture),
                    updated?.ToString("yyyy-MM-ddTHH:mm:ssZ", CultureInfo.InvariantCulture));
                list.Add((updated ?? started ?? DateTimeOffset.MinValue, run));
            }
            return list.OrderByDescending(x => x.Sort).Take(MaxRuns).Select(x => x.Run).ToList();
        }
    }

    public static string NormalizeStatus(string? s) => s switch
    {
        "in_progress" => "in_progress",
        "completed" => "completed",
        _ => "queued", // queued, waiting, requested, pending
    };

    public static string? NormalizeConclusion(string? c) => c switch
    {
        "success" => "success",
        "failure" or "timed_out" or "startup_failure" => "failure",
        "cancelled" or "skipped" or "neutral" or "stale" or "action_required" => "cancelled",
        _ => null,
    };

    /// <summary>Slug проекта из имени файла workflow (.github/workflows/pk-panel.yml), иначе из названия.</summary>
    public static string ProjectFrom(string? path, string name)
    {
        if (!string.IsNullOrEmpty(path))
        {
            var p = path.Split('@')[0].Replace('\\', '/');
            var file = p[(p.LastIndexOf('/') + 1)..];
            var dot = file.LastIndexOf('.');
            if (dot > 0) file = file[..dot];
            var slug = Slugify(file);
            if (slug.Length > 0) return slug;
        }
        return Slugify(name);
    }

    public static string Slugify(string s)
    {
        var sb = new StringBuilder();
        foreach (var c in s.ToLowerInvariant())
        {
            if (c is >= 'a' and <= 'z' or >= '0' and <= '9') sb.Append(c);
            else if (sb.Length > 0 && sb[^1] != '-') sb.Append('-');
        }
        var r = sb.ToString().Trim('-');
        return r.Length > 40 ? r[..40].Trim('-') : r;
    }

    private static DateTimeOffset? Time(string? s) =>
        s is not null && DateTimeOffset.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var t) ? t.ToUniversalTime() : null;

    private static string? Str(JsonElement e, string name) =>
        e.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;

    internal static string Clean(string? s, int max)
    {
        if (string.IsNullOrEmpty(s)) return "";
        var t = new string(s.Select(c => char.IsControl(c) ? ' ' : c).ToArray()).Trim();
        return t.Length > max ? t[..max] : t;
    }
}

public static class ProjectsReadme
{
    public const int MaxProjects = 20;

    /// <summary>Достать текст README из ответа contents API ({content:"base64", encoding:"base64"}).</summary>
    public static string? DecodeContents(string json)
    {
        try
        {
            using var doc = JsonDocument.Parse(json, new JsonDocumentOptions { MaxDepth = 8 });
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) return null;
            if (!root.TryGetProperty("content", out var c) || c.ValueKind != JsonValueKind.String) return null;
            if (root.TryGetProperty("encoding", out var enc) && enc.ValueKind == JsonValueKind.String && enc.GetString() != "base64") return null;
            var b64 = new string(c.GetString()!.Where(ch => !char.IsWhiteSpace(ch)).ToArray());
            var bytes = Convert.FromBase64String(b64);
            if (bytes.Length > 256 * 1024) return null;
            return new UTF8Encoding(false, false).GetString(bytes);
        }
        catch (Exception e) when (e is JsonException or FormatException) { return null; }
    }

    private static readonly Regex Link = new(@"\[([^\]]*)\]\([^)]*\)", RegexOptions.Compiled);

    /// <summary>Таблица | Имя | Папка | Тип | Этап | Ветка | ... |. Колонки ищутся по заголовку.</summary>
    public static List<StudioProject> Parse(string markdown)
    {
        var result = new List<StudioProject>();
        int iName = -1, iFolder = -1, iStage = -1, iBranch = -1;
        var inTable = false;
        foreach (var raw in markdown.Split('\n'))
        {
            var line = raw.Trim();
            if (!line.StartsWith('|')) { inTable = false; continue; }
            var cells = SplitRow(line);
            if (cells.Count < 3) continue;
            if (cells.All(c => c.Length > 0 && c.All(ch => ch is '-' or ':' or ' '))) continue; // |---|---|

            if (!inTable)
            {
                // Строка заголовка.
                iName = IndexOf(cells, "имя"); iFolder = IndexOf(cells, "папка"); iStage = IndexOf(cells, "этап"); iBranch = IndexOf(cells, "ветка");
                inTable = iName >= 0 && iStage >= 0 && (iFolder >= 0 || iBranch >= 0);
                continue;
            }
            if (result.Count >= MaxProjects) break;

            var name = Plain(Get(cells, iName));
            var stage = Plain(Get(cells, iStage));
            var folder = Get(cells, iFolder);
            var slug = folder.Length > 0 ? SlugOf(folder) : SlugOf(Get(cells, iBranch));
            if (slug is null || name.Length == 0) continue;
            result.Add(new StudioProject(slug, Trunc(name, 60), Trunc(stage, 80), IsWaitingYes(stage)));
        }
        return result;
    }

    /// <summary>Этап содержит «ждёт «да»» (с ё/е и любыми кавычками).</summary>
    public static bool IsWaitingYes(string stage)
    {
        var s = stage.ToLowerInvariant().Replace('ё', 'е');
        foreach (var q in new[] { '«', '»', '"', '“', '”', '„', '\'' }) s = s.Replace(q.ToString(), "");
        return Regex.IsMatch(s, @"ждет\s+да(\b|$)");
    }

    private static string? SlugOf(string cell)
    {
        var t = Plain(cell).Trim('/');
        return GhEndpoints.IsValidSlug(t) ? t : null;
    }

    private static string Plain(string s)
    {
        s = Link.Replace(s, "$1");
        return s.Replace("`", "").Replace("**", "").Replace("*", "").Trim();
    }

    private static string Get(List<string> cells, int i) => i >= 0 && i < cells.Count ? cells[i] : "";
    private static int IndexOf(List<string> cells, string head) => cells.FindIndex(c => Plain(c).Equals(head, StringComparison.OrdinalIgnoreCase));
    private static string Trunc(string s, int n) => s.Length > n ? s[..n] : s;

    private static List<string> SplitRow(string line)
    {
        var t = line.Trim().Trim('|');
        return t.Split('|').Select(c => c.Trim()).ToList();
    }
}

/// <summary>Собирает данные «Студии»: gh (сборки, README проектов) и сессии Claude Code. Только чтение.</summary>
public sealed class StudioService
{
    public static readonly TimeSpan ReadmeTtl = TimeSpan.FromSeconds(120);

    private readonly IGhClient _gh;
    private readonly ClaudeSessionScanner? _sessions;
    private readonly ClaudeLimitsService? _limits;
    private readonly Func<string> _repo;
    private readonly Func<bool>? _showTitles;
    private readonly TimeProvider _time;
    private readonly IAgentLog _log;
    private readonly SemaphoreSlim _gate = new(1, 1);
    private readonly object _lock = new();

    private StudioSnapshot? _last;
    private (DateTimeOffset At, List<StudioProject> Rows)? _mainCache;
    private readonly Dictionary<string, (DateTimeOffset At, string? Stage)> _branchStage = new();
    private List<StudioProject> _lastProjects = new();

    /// <param name="showTitles">Показывать заголовки сессий Claude (настройка studioShowTitles). null или false — заголовок пустой, виден только проект.</param>
    public StudioService(IGhClient gh, ClaudeSessionScanner? sessions, Func<string> repo, TimeProvider? time = null, IAgentLog? log = null, Func<bool>? showTitles = null, ClaudeLimitsService? limits = null)
    {
        _limits = limits;
        _gh = gh; _sessions = sessions; _repo = repo; _showTitles = showTitles;
        _time = time ?? TimeProvider.System;
        _log = log ?? NullLog.Instance;
    }

    public StudioSnapshot? Last { get { lock (_lock) return _last; } }

    public async Task<StudioSnapshot> RefreshAsync(CancellationToken ct = default)
    {
        await _gate.WaitAsync(ct);
        try
        {
            var repo = _repo();
            StudioGh gh;
            var projects = new List<StudioProject>();
            if (!GhEndpoints.IsValidRepo(repo))
            {
                gh = new StudioGh(false, "неверный репозиторий в настройках (нужен формат owner/name)", Array.Empty<StudioRun>());
            }
            else
            {
                var res = await _gh.ApiAsync(GhEndpoints.Runs(repo), ct);
                if (!res.Ok) gh = new StudioGh(false, GhErrors.Describe(res), Array.Empty<StudioRun>());
                else
                {
                    var runs = GhRuns.Parse(res.Output);
                    gh = runs is null
                        ? new StudioGh(false, "неожиданный ответ GitHub", Array.Empty<StudioRun>())
                        : new StudioGh(true, null, runs);
                }
                if (gh.Ok) projects = await LoadProjectsAsync(repo, ct);
            }

            IReadOnlyList<StudioSession> sessions = Array.Empty<StudioSession>();
            try
            {
                if (_sessions is not null)
                {
                    sessions = _sessions.Scan();
                    if (!(_showTitles?.Invoke() ?? false)) sessions = sessions.Select(x => x with { Title = "" }).ToList();
                }
            }
            catch (Exception e) { _log.Warn("Сессии Claude: " + e.Message); }

            IReadOnlyList<AccountLimits> accounts = Array.Empty<AccountLimits>();
            try { if (_limits is not null) accounts = await _limits.GetAsync(ct); }
            catch (OperationCanceledException) { throw; }
            catch (Exception e) { _log.Warn("Лимиты Claude: " + e.GetType().Name); }

            var snap = new StudioSnapshot(gh, projects, sessions, _time.GetUtcNow(), accounts);
            lock (_lock) _last = snap;
            return snap;
        }
        finally { _gate.Release(); }
    }

    private async Task<List<StudioProject>> LoadProjectsAsync(string repo, CancellationToken ct)
    {
        var now = _time.GetUtcNow();
        List<StudioProject> main;
        if (_mainCache is { } c && now - c.At < ReadmeTtl) main = c.Rows;
        else
        {
            var res = await _gh.ApiAsync(GhEndpoints.Readme(repo, "main"), ct);
            var text = res.Ok ? ProjectsReadme.DecodeContents(res.Output) : null;
            if (text is null)
            {
                _log.Warn("README проектов не получен: " + (res.Ok ? "неверный ответ" : GhErrors.Describe(res)));
                return _lastProjects; // последние удачные данные
            }
            main = ProjectsReadme.Parse(text);
            _mainCache = (now, main);
        }

        // Этап в ветке проекта свежее, чем в main. Для готовых проектов ветку не читаем.
        var need = main.Where(p => !p.Stage.StartsWith("Готово", StringComparison.OrdinalIgnoreCase)).ToList();
        using var sem = new SemaphoreSlim(4);
        await Task.WhenAll(need.Select(async p =>
        {
            (DateTimeOffset At, string? Stage) cached;
            bool has;
            lock (_branchStage) has = _branchStage.TryGetValue(p.Slug, out cached);
            if (has && now - cached.At < ReadmeTtl) return;
            await sem.WaitAsync(ct);
            try
            {
                var r = await _gh.ApiAsync(GhEndpoints.Readme(repo, p.Slug), ct);
                string? stage = null;
                if (r.Ok)
                {
                    var t = ProjectsReadme.DecodeContents(r.Output);
                    stage = t is null ? null : ProjectsReadme.Parse(t).FirstOrDefault(x => x.Slug == p.Slug)?.Stage;
                }
                lock (_branchStage) _branchStage[p.Slug] = (now, stage);
            }
            catch (OperationCanceledException) { throw; }
            catch (Exception e) { _log.Warn($"README ветки {p.Slug}: {e.Message}"); }
            finally { sem.Release(); }
        }));

        var rows = new List<StudioProject>();
        foreach (var p in main)
        {
            string? stage = null;
            lock (_branchStage) { if (_branchStage.TryGetValue(p.Slug, out var b)) stage = b.Stage; }
            rows.Add(stage is null ? p : p with { Stage = stage, WaitingYes = ProjectsReadme.IsWaitingYes(stage) });
        }
        _lastProjects = rows;
        return rows;
    }
}
