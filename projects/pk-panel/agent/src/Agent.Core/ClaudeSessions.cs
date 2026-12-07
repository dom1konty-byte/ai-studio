using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace PkPanel.Agent.Core;

/// <summary>Убирает из текста похожее на секреты: токены, пароли, длинные случайные строки.</summary>
public static class SecretScrubber
{
    private static readonly Regex[] Patterns =
    {
        new(@"\b(?:ghp|gho|ghu|ghs|ghr|github_pat)_[A-Za-z0-9_]{4,}", RegexOptions.Compiled),
        new(@"\bsk-[A-Za-z0-9_\-]{6,}", RegexOptions.Compiled),
        new(@"\bxox[abprs]-[A-Za-z0-9\-]{6,}", RegexOptions.Compiled),
        new(@"\bAKIA[0-9A-Z]{8,}", RegexOptions.Compiled),
        new(@"\bAIza[0-9A-Za-z_\-]{10,}", RegexOptions.Compiled),
        new(@"\b\d{6,}:[A-Za-z0-9_\-]{20,}", RegexOptions.Compiled),                      // токен Telegram-бота
        new(@"://[^/\s:@]+:[^/\s@]+@", RegexOptions.Compiled),                              // пароль в адресе
        new(@"(?i)\bbearer\s+\S+", RegexOptions.Compiled),
        new(@"(?i)\b(?:token|password|passwd|pwd|secret|api[_-]?key|пароль|токен|ключ)\s*[:=]\s*\S+", RegexOptions.Compiled),
        new(@"[A-Za-z0-9+/_=\-]{32,}", RegexOptions.Compiled),                              // длинные случайные строки
    };

    public static string Scrub(string text)
    {
        foreach (var rx in Patterns) text = rx.Replace(text, "***");
        return text;
    }
}

public sealed record ClaudeSessionHead(string? Cwd, string? Branch, DateTimeOffset? FirstTimestamp, string? Title);

public static class ClaudeSessionParser
{
    public const int TitleLength = 60;
    private const int MaxLines = 80;

    /// <summary>Разбор начала файла сессии (jsonl). Битые и слишком длинные строки пропускаются.</summary>
    public static ClaudeSessionHead ParseHead(IEnumerable<string> lines)
    {
        string? cwd = null, branch = null, title = null;
        DateTimeOffset? first = null;
        var n = 0;
        foreach (var line in lines)
        {
            if (++n > MaxLines) break;
            if (line.Length is 0 or > 200_000) continue;
            JsonDocument doc;
            try { doc = JsonDocument.Parse(line, new JsonDocumentOptions { MaxDepth = 16 }); }
            catch (JsonException) { continue; }
            using (doc)
            {
                var r = doc.RootElement;
                if (r.ValueKind != JsonValueKind.Object) continue;
                cwd ??= Str(r, "cwd");
                branch ??= Str(r, "gitBranch");
                if (first is null && Str(r, "timestamp") is { } ts &&
                    DateTimeOffset.TryParse(ts, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var t))
                    first = t.ToUniversalTime();
                if (title is null && Str(r, "type") == "user" && !Bool(r, "isMeta") && !Bool(r, "isSidechain"))
                    title = TitleFrom(r);
            }
            if (cwd is not null && branch is not null && first is not null && title is not null) break;
        }
        return new ClaudeSessionHead(cwd, branch, first, title);
    }

    private static string? TitleFrom(JsonElement r)
    {
        if (!r.TryGetProperty("message", out var m) || m.ValueKind != JsonValueKind.Object) return null;
        if (!m.TryGetProperty("content", out var c)) return null;
        string? text = null;
        if (c.ValueKind == JsonValueKind.String) text = c.GetString();
        else if (c.ValueKind == JsonValueKind.Array)
        {
            foreach (var part in c.EnumerateArray())
                if (part.ValueKind == JsonValueKind.Object && Str(part, "type") == "text") { text = Str(part, "text"); break; }
        }
        if (string.IsNullOrWhiteSpace(text)) return null;
        text = text.Trim();
        if (text.StartsWith('<') || text.StartsWith("Caveat:", StringComparison.Ordinal)) return null; // служебные обёртки
        if (text.Length > 2000) text = text[..2000];
        text = Regex.Replace(SecretScrubber.Scrub(text), @"\s+", " ").Trim();
        if (text.Length > TitleLength) text = text[..TitleLength];
        return SecretScrubber.Scrub(text).Trim(); // повторно: обрезка могла оставить кусок токена
    }

    private static string? Str(JsonElement e, string n) => e.TryGetProperty(n, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
    private static bool Bool(JsonElement e, string n) => e.TryGetProperty(n, out var v) && v.ValueKind == JsonValueKind.True;

    /// <summary>Проект сессии: slug ветки, если работа внутри ai-studio; иначе последняя часть пути.</summary>
    public static string ProjectName(string? cwd, string? branch, string dirName)
    {
        var segs = (cwd ?? "").Replace('\\', '/').Split('/', StringSplitOptions.RemoveEmptyEntries);
        if (segs.Length > 0)
        {
            var iStudio = Array.FindIndex(segs, s => s.Equals("ai-studio", StringComparison.OrdinalIgnoreCase));
            if (iStudio >= 0)
            {
                if (iStudio + 2 < segs.Length && segs[iStudio + 1].Equals("projects", StringComparison.OrdinalIgnoreCase) && GhEndpoints.IsValidSlug(segs[iStudio + 2]))
                    return segs[iStudio + 2];
                if (branch is not null && branch is not ("main" or "master" or "HEAD") && GhEndpoints.IsValidSlug(branch)) return branch;
                return "ai-studio";
            }
            return Short(segs[^1]);
        }
        // Папка вида C--Users-Name-ai-studio: путь восстановить нельзя (дефис = разделитель или буква).
        if (dirName.Contains("ai-studio", StringComparison.OrdinalIgnoreCase)) return "ai-studio";
        var tail = dirName.Split('-', StringSplitOptions.RemoveEmptyEntries).LastOrDefault();
        return Short(tail ?? dirName);
    }

    private static string Short(string s)
    {
        s = new string(s.Where(c => !char.IsControl(c)).ToArray()).Trim();
        return s.Length > 40 ? s[..40] : s;
    }
}

/// <summary>Активные сессии Claude Code на этом ПК: %USERPROFILE%\.claude\projects\*\*.jsonl, изменённые недавно. Только чтение файлов.</summary>
public sealed class ClaudeSessionScanner
{
    public static readonly TimeSpan ActiveWindow = TimeSpan.FromMinutes(10);
    private const int MaxSessions = 10;
    private const int MaxFilesChecked = 400;
    private const int HeadBytes = 128 * 1024;

    private readonly Func<IReadOnlyList<(string Account, string Root)>> _roots;
    private readonly TimeProvider _time;
    private readonly IAgentLog _log;

    /// <summary>Одна папка projects (имя аккаунта пустое).</summary>
    public ClaudeSessionScanner(string projectsRoot, TimeProvider? time = null, IAgentLog? log = null)
        : this(() => new[] { ("", projectsRoot) }, time, log) { }

    /// <summary>Несколько аккаунтов: для каждого читается &lt;dir&gt;\projects. Список берётся при каждом Scan (настройки можно менять на ходу).</summary>
    public ClaudeSessionScanner(Func<IReadOnlyList<ClaudeAccount>> accounts, TimeProvider? time = null, IAgentLog? log = null)
        : this(() => ClaudeAccount.Normalize(accounts()).Select(a => (a.Name, Path.Combine(a.ResolvedDir(), "projects"))).ToList(), time, log) { }

    private ClaudeSessionScanner(Func<IReadOnlyList<(string Account, string Root)>> roots, TimeProvider? time, IAgentLog? log)
    {
        _roots = roots;
        _time = time ?? TimeProvider.System;
        _log = log ?? NullLog.Instance;
    }

    public static string DefaultRoot() =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".claude", "projects");

    public IReadOnlyList<StudioSession> Scan()
    {
        var all = new List<StudioSession>();
        foreach (var (account, root) in _roots()) all.AddRange(ScanRoot(account, root));
        return all.OrderBy(x => x.IdleMinutes).Take(MaxSessions).ToList();
    }

    private List<StudioSession> ScanRoot(string account, string root)
    {
        var result = new List<StudioSession>();
        if (!Directory.Exists(root) || IsReparsePoint(root)) return result;
        var now = _time.GetUtcNow();

        var files = new List<(string Dir, string Path, DateTimeOffset Written)>();
        try
        {
            foreach (var dir in Directory.EnumerateDirectories(root))
            {
                if (IsReparsePoint(dir)) continue; // junction/симлинк не открываем: он может вести куда угодно
                foreach (var f in Directory.EnumerateFiles(dir, "*.jsonl", SearchOption.TopDirectoryOnly))
                {
                    if (files.Count >= MaxFilesChecked) break;
                    DateTimeOffset w;
                    if (IsReparsePoint(f)) continue;
                    try { w = new DateTimeOffset(File.GetLastWriteTimeUtc(f), TimeSpan.Zero); }
                    catch (IOException) { continue; }
                    if (now - w <= ActiveWindow && w - now < TimeSpan.FromMinutes(5)) files.Add((Path.GetFileName(dir), f, w));
                }
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { _log.Warn("Сессии Claude: " + e.Message); }

        foreach (var (dir, path, written) in files.OrderByDescending(x => x.Written).Take(MaxSessions))
        {
            ClaudeSessionHead head;
            try { head = ClaudeSessionParser.ParseHead(ReadHeadLines(path)); }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { continue; } // не читается — пропускаем
            var idle = (int)Math.Max(0, Math.Floor((now - written).TotalMinutes));
            var active = head.FirstTimestamp is { } f0 && written > f0 ? (int)Math.Min(24 * 60, Math.Floor((written - f0).TotalMinutes)) : 0;
            result.Add(new StudioSession(
                ClaudeSessionParser.ProjectName(head.Cwd, head.Branch, dir),
                head.Title ?? "",
                "pc", active, idle, account));
        }
        return result;
    }

    private static bool IsReparsePoint(string path)
    {
        try { return (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return true; }
    }

    /// <summary>Первые 128 КБ файла. Файл открыт с разрешением записи другим: сессия его сейчас пишет.</summary>
    private static List<string> ReadHeadLines(string path)
    {
        using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        var buf = new byte[HeadBytes];
        var n = 0;
        int r;
        while (n < buf.Length && (r = fs.Read(buf, n, buf.Length - n)) > 0) n += r;
        var truncated = n == buf.Length && fs.Position < fs.Length;
        var text = new UTF8Encoding(false, false).GetString(buf, 0, n);
        var lines = text.Split('\n').Select(l => l.TrimEnd('\r')).ToList();
        if (truncated && lines.Count > 0) lines.RemoveAt(lines.Count - 1); // последняя строка оборвана
        return lines;
    }
}
