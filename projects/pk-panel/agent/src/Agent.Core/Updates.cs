using System.Text.Json;
using System.Text.RegularExpressions;

namespace PkPanel.Agent.Core;

/// <summary>Предложение обновления. ShaUrl — файл с контрольной суммой SHA-256 рядом с установщиком.</summary>
public sealed record UpdateOffer(Version Version, string Tag, Uri InstallerUrl, Uri ShaUrl, string InstallerName, long Size);

public static partial class AgentUpdates
{
    /// <summary>
    /// Репозиторий обновлений зашит в код: его нельзя подменить через settings.json (иначе чужой setup.exe запустился бы от администратора).
    /// Настройка studioRepo относится только к «Студии».
    /// </summary>
    public const string Repo = "dom1konty-byte/ai-studio";
    public const string TagPrefix = "pk-panel-agent-v";
    /// <summary>Проверка раз в час (чуть меньше часа: тик таймера не должен «не дотянуть» до порога).</summary>
    public static readonly TimeSpan CheckInterval = TimeSpan.FromMinutes(55);

    /// <summary>Хосты, с которых разрешено качать (GitHub отдаёт файлы релиза с редиректом на эти адреса).</summary>
    public static readonly string[] AllowedHosts =
    {
        "github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com",
    };

    [GeneratedRegex(@"^pk-panel-agent-v(\d{1,4})\.(\d{1,4})\.(\d{1,4})\z")] private static partial Regex TagRx();
    /// <summary>Общий релиз сборки: pk-panel-v&lt;N&gt; (APK + установщик агента) → версия агента 1.0.N.</summary>
    [GeneratedRegex(@"^pk-panel-v(\d{1,6})\z")] private static partial Regex CombinedTagRx();
    [GeneratedRegex(@"^[0-9a-fA-F]{64}\b")] private static partial Regex ShaRx();

    /// <summary>Тег строго вида pk-panel-v12 (общий релиз → 1.0.12) или старый pk-panel-agent-v1.2.3. Иначе null.</summary>
    public static Version? ParseTag(string? tag)
    {
        if (tag is null) return null;
        var c = CombinedTagRx().Match(tag);
        if (c.Success) return new Version(1, 0, int.Parse(c.Groups[1].Value));
        var m = TagRx().Match(tag);
        return m.Success ? new Version(int.Parse(m.Groups[1].Value), int.Parse(m.Groups[2].Value), int.Parse(m.Groups[3].Value)) : null;
    }

    /// <summary>Версия агента "1.0.0" → Version (null при мусоре).</summary>
    public static Version? ParseVersion(string? v)
    {
        if (v is null) return null;
        var core = v.Split('+', '-')[0];
        return Version.TryParse(core, out var r) ? Normalize(r) : null;
    }

    private static Version Normalize(Version v) => new(v.Major, Math.Max(0, v.Minor), Math.Max(0, v.Build));

    public static bool IsNewer(Version candidate, Version current) => Normalize(candidate) > Normalize(current);

    public static bool IsDue(DateTimeOffset? lastCheck, DateTimeOffset now) =>
        lastCheck is null || now - lastCheck.Value >= CheckInterval || lastCheck.Value > now.AddHours(1);

    /// <summary>https, порт 443, без логина, хост из белого списка.</summary>
    public static bool IsAllowedHost(Uri? u) =>
        u is not null && u.IsAbsoluteUri && u.Scheme == Uri.UriSchemeHttps && u.Port == 443 && string.IsNullOrEmpty(u.UserInfo)
        && AllowedHosts.Contains(u.IdnHost.ToLowerInvariant());

    /// <summary>Первая ссылка из релиза: github.com/&lt;repo&gt;/releases/download/...</summary>
    public static bool IsExpectedAssetUrl(Uri? u, string repo) =>
        IsAllowedHost(u) && u!.IdnHost.Equals("github.com", StringComparison.OrdinalIgnoreCase)
        && u.AbsolutePath.StartsWith($"/{repo}/releases/download/", StringComparison.OrdinalIgnoreCase);

    /// <summary>
    /// Самая новая версия выше текущей из ответа GET /repos/{repo}/releases. Нужны asset setup.exe
    /// (или *Setup*.exe) и рядом файл «&lt;имя&gt;.sha256». Черновики и чужие теги пропускаются.
    /// </summary>
    public static UpdateOffer? PickLatest(string releasesJson, Version current, string repo)
    {
        if (!GhEndpoints.IsValidRepo(repo)) return null;
        JsonDocument doc;
        try { doc = JsonDocument.Parse(releasesJson, new JsonDocumentOptions { MaxDepth = 16 }); }
        catch (JsonException) { return null; }
        using (doc)
        {
            if (doc.RootElement.ValueKind != JsonValueKind.Array) return null;
            UpdateOffer? best = null;
            foreach (var rel in doc.RootElement.EnumerateArray())
            {
                if (rel.ValueKind != JsonValueKind.Object) continue;
                if (rel.TryGetProperty("draft", out var d) && d.ValueKind == JsonValueKind.True) continue;
                var tag = Str(rel, "tag_name");
                var ver = ParseTag(tag);
                if (ver is null || !IsNewer(ver, current) || (best is not null && ver <= best.Version)) continue;
                if (!rel.TryGetProperty("assets", out var assets) || assets.ValueKind != JsonValueKind.Array) continue;

                var list = assets.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.Object).Select(x =>
                    new Asset(Str(x, "name"), Str(x, "browser_download_url"), x.TryGetProperty("size", out var sz) && sz.TryGetInt64(out var l) ? l : 0)).ToList();
                var inst = list.FirstOrDefault(x => x.Name is not null && x.Name.Equals("setup.exe", StringComparison.OrdinalIgnoreCase))
                    ?? list.FirstOrDefault(x => x.Name is not null && x.Name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && x.Name.Contains("setup", StringComparison.OrdinalIgnoreCase));
                if (inst?.Name is null) continue;
                var shaAsset = list.FirstOrDefault(x => x.Name is not null && x.Name.Equals(inst.Name + ".sha256", StringComparison.OrdinalIgnoreCase));
                if (shaAsset is null) continue;
                if (!Uri.TryCreate(inst.Url, UriKind.Absolute, out var exe) || !Uri.TryCreate(shaAsset.Url, UriKind.Absolute, out var sha)) continue;
                if (!IsExpectedAssetUrl(exe, repo) || !IsExpectedAssetUrl(sha, repo)) continue;
                best = new UpdateOffer(ver, tag!, exe, sha, inst.Name, inst.Size);
            }
            return best;
        }
    }

    /// <summary>Файл .sha256: «hex» или «hex  имя» (как у sha256sum). Возвращает hex в нижнем регистре.</summary>
    public static string? ParseSha256(string text)
    {
        var first = text.Split('\n').Select(l => l.Trim()).FirstOrDefault(l => l.Length > 0);
        if (first is null) return null;
        first = first.TrimStart('﻿');
        return ShaRx().IsMatch(first) ? first[..64].ToLowerInvariant() : null;
    }

    private sealed record Asset(string? Name, string? Url, long Size);

    private static string? Str(JsonElement e, string n) => e.TryGetProperty(n, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
}

/// <summary>Содержимое update.json: время последней проверки и найденное, но ещё не установленное обновление.</summary>
public sealed class UpdateState
{
    [System.Text.Json.Serialization.JsonPropertyName("lastCheck")] public DateTimeOffset? LastCheck { get; set; }
    [System.Text.Json.Serialization.JsonPropertyName("offer")] public StoredOffer? Offer { get; set; }
    /// <summary>Версия, установщик которой запущен. После перезапуска, если текущая версия совпала, агент показывает «Агент обновлён до X».</summary>
    [System.Text.Json.Serialization.JsonPropertyName("installing")] public string? Installing { get; set; }

    public sealed class StoredOffer
    {
        [System.Text.Json.Serialization.JsonPropertyName("version")] public string? Version { get; set; }
        [System.Text.Json.Serialization.JsonPropertyName("tag")] public string? Tag { get; set; }
        [System.Text.Json.Serialization.JsonPropertyName("installerUrl")] public string? InstallerUrl { get; set; }
        [System.Text.Json.Serialization.JsonPropertyName("shaUrl")] public string? ShaUrl { get; set; }
        [System.Text.Json.Serialization.JsonPropertyName("name")] public string? Name { get; set; }
        [System.Text.Json.Serialization.JsonPropertyName("size")] public long Size { get; set; }
    }

    public static StoredOffer? From(UpdateOffer? o) => o is null ? null : new StoredOffer
    {
        Version = o.Version.ToString(), Tag = o.Tag, InstallerUrl = o.InstallerUrl.AbsoluteUri, ShaUrl = o.ShaUrl.AbsoluteUri,
        Name = o.InstallerName, Size = o.Size,
    };

    /// <summary>Сохранённое предложение, если оно ещё новее текущей версии и адреса из репозитория обновлений. Иначе null.</summary>
    public UpdateOffer? ValidOffer(Version current)
    {
        var o = Offer;
        if (o is null) return null;
        var tagVer = AgentUpdates.ParseTag(o.Tag);
        if (tagVer is null || !Version.TryParse(o.Version, out _) || AgentUpdates.ParseVersion(o.Version) != tagVer) return null;
        if (!AgentUpdates.IsNewer(tagVer, current)) return null;
        if (!Uri.TryCreate(o.InstallerUrl, UriKind.Absolute, out var exe) || !Uri.TryCreate(o.ShaUrl, UriKind.Absolute, out var sha)) return null;
        if (!AgentUpdates.IsExpectedAssetUrl(exe, AgentUpdates.Repo) || !AgentUpdates.IsExpectedAssetUrl(sha, AgentUpdates.Repo)) return null;
        if (string.IsNullOrWhiteSpace(o.Name) || o.Name.Any(char.IsControl) || o.Size < 0) return null;
        return new UpdateOffer(tagVer, o.Tag!, exe, sha, o.Name, o.Size);
    }
}
