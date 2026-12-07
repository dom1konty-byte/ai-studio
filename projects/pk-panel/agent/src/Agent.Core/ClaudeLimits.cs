using System.Globalization;
using System.Text;
using System.Text.Json;

namespace PkPanel.Agent.Core;

/// <summary>Аккаунт Claude Code: имя для телефона и папка конфигурации (как CLAUDE_CONFIG_DIR). В Dir допустимы %переменные%.</summary>
public sealed record ClaudeAccount(string Name, string Dir)
{
    public const int MaxAccounts = 5;
    public const string DefaultDir = @"%USERPROFILE%\.claude";

    public static ClaudeAccount Default => new("Основной", DefaultDir);

    public string ResolvedDir() => Environment.ExpandEnvironmentVariables(Dir ?? "");

    /// <summary>Имя без управляющих символов, до 40 знаков.</summary>
    public static string CleanName(string? s)
    {
        s = new string((s ?? "").Where(c => !char.IsControl(c)).ToArray()).Trim();
        return s.Length > 40 ? s[..40] : s;
    }

    /// <summary>Приводит список из настроек к допустимому виду: пустой список — один основной; без пустых и повторяющихся имён; не больше 5.</summary>
    public static IReadOnlyList<ClaudeAccount> Normalize(IEnumerable<ClaudeAccount>? list)
    {
        var res = new List<ClaudeAccount>();
        foreach (var a in list ?? Array.Empty<ClaudeAccount>())
        {
            if (a is null) continue;
            var name = CleanName(a.Name);
            var dir = (a.Dir ?? "").Trim();
            if (name.Length == 0 || dir.Length == 0 || dir.Any(char.IsControl)) continue;
            if (res.Any(x => x.Name.Equals(name, StringComparison.OrdinalIgnoreCase))) continue;
            res.Add(new ClaudeAccount(name, dir));
            if (res.Count >= MaxAccounts) break;
        }
        if (res.Count == 0) res.Add(Default);
        return res;
    }
}

/// <summary>Использованная доля лимита, 0–100, и время сброса (UTC yyyy-MM-ddTHH:mm:ssZ, null — неизвестно).</summary>
public sealed record UsageWindow(double Used, string? ResetsAt);
public sealed record UsageModelWindow(string Name, double Used, string? ResetsAt);

/// <summary>Лимиты одного аккаунта для телефона. Status: ok, expired, no_login, error. Токен сюда не попадает никогда.</summary>
public sealed record AccountLimits(string Name, string Status, [property: System.Text.Json.Serialization.JsonIgnore(Condition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingNull)] string? Message, UsageWindow? FiveHour, UsageWindow? Week, UsageModelWindow? WeekModel);

/// <summary>Разбор ответа неофициального endpoint /api/oauth/usage. Любая неожиданность — null.</summary>
public static class ClaudeUsageParser
{
    public sealed record Parsed(UsageWindow? FiveHour, UsageWindow? Week, UsageModelWindow? WeekModel);

    public static Parsed? Parse(string? json)
    {
        if (string.IsNullOrWhiteSpace(json)) return null;
        try
        {
            using var doc = JsonDocument.Parse(json, new JsonDocumentOptions { MaxDepth = 16 });
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) return null;
            var five = Window(root, "five_hour");
            var week = Window(root, "seven_day");
            var opus = Window(root, "seven_day_opus");
            var sonnet = Window(root, "seven_day_sonnet");
            UsageModelWindow? model = null;
            if (opus is not null) model = new UsageModelWindow("Opus", opus.Used, opus.ResetsAt);
            if (sonnet is not null && (model is null || sonnet.Used > model.Used)) model = new UsageModelWindow("Sonnet", sonnet.Used, sonnet.ResetsAt);
            if (five is null && week is null && model is null) return null;
            return new Parsed(five, week, model);
        }
        catch (JsonException) { return null; }
    }

    private static UsageWindow? Window(JsonElement root, string name)
    {
        if (!root.TryGetProperty(name, out var w) || w.ValueKind != JsonValueKind.Object) return null;
        if (!w.TryGetProperty("utilization", out var u)) return null;
        double used;
        if (u.ValueKind == JsonValueKind.Number) { if (!u.TryGetDouble(out used)) return null; }
        else if (u.ValueKind == JsonValueKind.String && double.TryParse(u.GetString(), NumberStyles.Float, CultureInfo.InvariantCulture, out var d)) used = d;
        else return null;
        if (double.IsNaN(used) || double.IsInfinity(used)) return null;
        used = Math.Round(Math.Clamp(used, 0, 100), 1);
        string? reset = null;
        if (w.TryGetProperty("resets_at", out var r) && r.ValueKind == JsonValueKind.String
            && DateTimeOffset.TryParse(r.GetString(), CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var t))
            reset = t.UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture);
        return new UsageWindow(used, reset);
    }
}

/// <summary>Что прочитано из .credentials.json. Токен хранится только в памяти на время запроса.</summary>
public sealed record ClaudeCredentials(string AccessToken, DateTimeOffset? ExpiresAt);

public enum CredentialsResult { Ok, Missing, NoLogin, Unreadable }

public static class ClaudeCredentialsReader
{
    public const long MaxBytes = 64 * 1024;

    /// <summary>Читает claudeAiOauth.accessToken и expiresAt. Файл-ссылка (reparse point) и файл больше 64 КБ не читаются. Ничего не пишет.</summary>
    public static CredentialsResult Read(string configDir, out ClaudeCredentials? creds)
    {
        creds = null;
        try
        {
            var path = Path.Combine(configDir, ".credentials.json");
            var fi = new FileInfo(path);
            if (!fi.Exists) return CredentialsResult.Missing;
            if ((fi.Attributes & FileAttributes.ReparsePoint) != 0 || fi.Length > MaxBytes) return CredentialsResult.Unreadable;
            byte[] bytes;
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            {
                var buf = new byte[MaxBytes + 1];
                var n = 0; int r;
                while (n < buf.Length && (r = fs.Read(buf, n, buf.Length - n)) > 0) n += r;
                if (n > MaxBytes) return CredentialsResult.Unreadable;
                bytes = buf[..n];
            }
            return ParseCredentials(Encoding.UTF8.GetString(bytes), out creds);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException)
        {
            return CredentialsResult.Unreadable;
        }
    }

    public static CredentialsResult ParseCredentials(string json, out ClaudeCredentials? creds)
    {
        creds = null;
        try
        {
            using var doc = JsonDocument.Parse(json, new JsonDocumentOptions { MaxDepth = 16 });
            if (doc.RootElement.ValueKind != JsonValueKind.Object) return CredentialsResult.Unreadable;
            if (!doc.RootElement.TryGetProperty("claudeAiOauth", out var o) || o.ValueKind != JsonValueKind.Object) return CredentialsResult.NoLogin;
            if (!o.TryGetProperty("accessToken", out var t) || t.ValueKind != JsonValueKind.String || string.IsNullOrWhiteSpace(t.GetString()))
                return CredentialsResult.NoLogin;
            var token = t.GetString()!.Trim();
            if (token.Length > 4096 || token.Any(c => c <= ' ' || c > '~')) return CredentialsResult.Unreadable; // в заголовок попадает только обычный токен
            DateTimeOffset? exp = null;
            if (o.TryGetProperty("expiresAt", out var e))
            {
                if (e.ValueKind == JsonValueKind.Number && e.TryGetInt64(out var ms))
                {
                    // миллисекунды Unix; секунды (число поменьше) тоже понимаем
                    try { exp = ms > 100_000_000_000 ? DateTimeOffset.FromUnixTimeMilliseconds(ms) : DateTimeOffset.FromUnixTimeSeconds(ms); }
                    catch (ArgumentOutOfRangeException) { }
                }
                else if (e.ValueKind == JsonValueKind.String && DateTimeOffset.TryParse(e.GetString(), CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var d)) exp = d;
            }
            creds = new ClaudeCredentials(token, exp);
            return CredentialsResult.Ok;
        }
        catch (JsonException) { return CredentialsResult.Unreadable; }
    }
}

public sealed record UsageHttpResponse(int StatusCode, string? Body);

/// <summary>Запрос лимитов. В Windows — HttpClient строго к api.anthropic.com, в тестах — подделка.</summary>
public interface IUsageHttp
{
    /// <summary>Бросает исключение при сбое сети и таймауте.</summary>
    Task<UsageHttpResponse> GetUsageAsync(string accessToken, CancellationToken ct);
}

public sealed class AnthropicUsageHttp : IUsageHttp, IDisposable
{
    public static readonly Uri Endpoint = new("https://api.anthropic.com/api/oauth/usage");
    public const int MaxBodyBytes = 256 * 1024;

    private readonly HttpClient _http;

    public AnthropicUsageHttp()
    {
        // Без редиректов: токен не должен уйти на другой хост. Таймаут 10 с.
        var handler = new SocketsHttpHandler { AllowAutoRedirect = false, ConnectTimeout = TimeSpan.FromSeconds(10), UseProxy = true };
        _http = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(10) };
    }

    public async Task<UsageHttpResponse> GetUsageAsync(string accessToken, CancellationToken ct)
    {
        using var req = new HttpRequestMessage(HttpMethod.Get, Endpoint);
        req.Headers.TryAddWithoutValidation("Authorization", "Bearer " + accessToken);
        req.Headers.TryAddWithoutValidation("anthropic-beta", "oauth-2025-04-20");
        req.Headers.TryAddWithoutValidation("User-Agent", "pk-panel-agent");
        req.Headers.TryAddWithoutValidation("Accept", "application/json");
        using var res = await _http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
        var code = (int)res.StatusCode;
        if (code != 200) return new UsageHttpResponse(code, null); // редиректы и ошибки — без чтения тела
        await using var s = await res.Content.ReadAsStreamAsync(ct);
        using var ms = new MemoryStream();
        var buf = new byte[8192];
        int n;
        while ((n = await s.ReadAsync(buf, ct)) > 0)
        {
            if (ms.Length + n > MaxBodyBytes) return new UsageHttpResponse(code, null);
            ms.Write(buf, 0, n);
        }
        return new UsageHttpResponse(code, Encoding.UTF8.GetString(ms.ToArray()));
    }

    public void Dispose() => _http.Dispose();
}

/// <summary>Лимиты всех аккаунтов. Опрос не чаще раза в 5 минут (результат, в том числе ошибка, кешируется). Токены не обновляются, не пишутся и не логируются.</summary>
public sealed class ClaudeLimitsService
{
    public static readonly TimeSpan Ttl = TimeSpan.FromMinutes(5);
    public const string MsgExpired = "Вход устарел — откройте Claude Code этого аккаунта";
    public const string MsgNoLogin = "Нет входа";
    public const string MsgError = "Лимиты недоступны";

    private readonly Func<IReadOnlyList<ClaudeAccount>> _accounts;
    private readonly IUsageHttp _http;
    private readonly TimeProvider _time;
    private readonly IAgentLog _log;
    private readonly SemaphoreSlim _gate = new(1, 1);
    private DateTimeOffset? _at;
    private string _key = "";
    private IReadOnlyList<AccountLimits> _last = Array.Empty<AccountLimits>();

    public ClaudeLimitsService(Func<IReadOnlyList<ClaudeAccount>> accounts, IUsageHttp http, TimeProvider? time = null, IAgentLog? log = null)
    {
        _accounts = accounts; _http = http;
        _time = time ?? TimeProvider.System;
        _log = log ?? NullLog.Instance;
    }

    public async Task<IReadOnlyList<AccountLimits>> GetAsync(CancellationToken ct = default)
    {
        await _gate.WaitAsync(ct);
        try
        {
            var accounts = ClaudeAccount.Normalize(_accounts());
            var key = string.Join("\n", accounts.Select(a => a.Name + "|" + a.Dir));
            var now = _time.GetUtcNow();
            if (_at is { } at && key == _key && now - at < Ttl && at <= now) return _last;

            var res = new List<AccountLimits>();
            foreach (var a in accounts) res.Add(await QueryAsync(a, now, ct));
            _last = res; _at = now; _key = key;
            return res;
        }
        finally { _gate.Release(); }
    }

    private async Task<AccountLimits> QueryAsync(ClaudeAccount a, DateTimeOffset now, CancellationToken ct)
    {
        AccountLimits Fail(string status, string msg) => new(a.Name, status, msg, null, null, null);
        try
        {
            switch (ClaudeCredentialsReader.Read(a.ResolvedDir(), out var c))
            {
                case CredentialsResult.Missing:
                case CredentialsResult.NoLogin: return Fail("no_login", MsgNoLogin);
                case CredentialsResult.Unreadable: return Fail("error", MsgError);
            }
            if (c!.ExpiresAt is { } exp && exp <= now) return Fail("expired", MsgExpired);

            var r = await _http.GetUsageAsync(c.AccessToken, ct);
            if (r.StatusCode == 401) return Fail("expired", MsgExpired);
            if (r.StatusCode != 200) { _log.Warn($"Лимиты Claude «{a.Name}»: HTTP {r.StatusCode}"); return Fail("error", MsgError); }
            var p = ClaudeUsageParser.Parse(r.Body);
            if (p is null) { _log.Warn($"Лимиты Claude «{a.Name}»: непонятный ответ"); return Fail("error", MsgError); }
            return new AccountLimits(a.Name, "ok", null, p.FiveHour, p.Week, p.WeekModel);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested) { throw; }
        catch (Exception e)
        {
            _log.Warn($"Лимиты Claude «{a.Name}»: {e.GetType().Name}"); // текст исключения не пишем
            return Fail("error", MsgError);
        }
    }
}
