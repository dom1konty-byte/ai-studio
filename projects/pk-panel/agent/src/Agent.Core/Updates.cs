using System.Text.Json;
using System.Text.RegularExpressions;

namespace PkPanel.Agent.Core;

/// <summary>Предложение обновления. ShaUrl — файл с контрольной суммой SHA-256 рядом с установщиком.</summary>
public sealed record UpdateOffer(Version Version, string Tag, Uri InstallerUrl, Uri ShaUrl, string InstallerName, long Size);

public static partial class AgentUpdates
{
    public const string TagPrefix = "pk-panel-agent-v";
    public static readonly TimeSpan CheckInterval = TimeSpan.FromHours(24);

    /// <summary>Хосты, с которых разрешено качать (GitHub отдаёт файлы релиза с редиректом на эти адреса).</summary>
    public static readonly string[] AllowedHosts =
    {
        "github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com",
    };

    [GeneratedRegex(@"^pk-panel-agent-v(\d{1,4})\.(\d{1,4})\.(\d{1,4})\z")] private static partial Regex TagRx();
    [GeneratedRegex(@"^[0-9a-fA-F]{64}\b")] private static partial Regex ShaRx();

    /// <summary>Тег строго вида pk-panel-agent-v1.2.3. Иначе null.</summary>
    public static Version? ParseTag(string? tag)
    {
        if (tag is null) return null;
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
