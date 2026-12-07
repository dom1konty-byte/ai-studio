using System.Text.RegularExpressions;

namespace PkPanel.Agent.Core;

public sealed record SteamGame(string AppId, string Name, string LibraryPath);

/// <summary>Разбор libraryfolders.vdf и appmanifest_*.acf (текстовый формат Valve). Без обращения к диску.</summary>
public static partial class SteamLibraryParser
{
    [GeneratedRegex("^\\s*\"path\"\\s+\"(?<v>(?:[^\"\\\\]|\\\\.)*)\"", RegexOptions.Multiline)]
    private static partial Regex PathRegex();
    [GeneratedRegex("^\\s*\"appid\"\\s+\"(?<v>[0-9]{1,12})\"", RegexOptions.Multiline | RegexOptions.IgnoreCase)]
    private static partial Regex AppIdRegex();
    [GeneratedRegex("^\\s*\"name\"\\s+\"(?<v>(?:[^\"\\\\]|\\\\.)*)\"", RegexOptions.Multiline | RegexOptions.IgnoreCase)]
    private static partial Regex NameRegex();

    public static IReadOnlyList<string> ParseLibraryPaths(string vdf) =>
        PathRegex().Matches(vdf).Select(m => Unescape(m.Groups["v"].Value)).Where(p => p.Length > 0).ToList();

    public static SteamGame? ParseManifest(string acf, string libraryPath)
    {
        var id = AppIdRegex().Match(acf);
        var name = NameRegex().Match(acf);
        if (!id.Success || !name.Success) return null;
        var n = Unescape(name.Groups["v"].Value);
        if (IsServiceApp(n)) return null;
        return new SteamGame(id.Groups["v"].Value, n, libraryPath);
    }

    private static bool IsServiceApp(string name) =>
        name.StartsWith("Steamworks Common", StringComparison.OrdinalIgnoreCase)
        || name.StartsWith("Steam Linux Runtime", StringComparison.OrdinalIgnoreCase)
        || name.StartsWith("Proton", StringComparison.OrdinalIgnoreCase)
        || name.StartsWith("Steam Controller", StringComparison.OrdinalIgnoreCase);

    private static string Unescape(string s) => s.Replace("\\\\", "\\").Replace("\\\"", "\"");
}
