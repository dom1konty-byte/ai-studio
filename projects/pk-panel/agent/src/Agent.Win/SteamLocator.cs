using Microsoft.Win32;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

/// <summary>Установленные игры Steam и обложки из appcache\librarycache.</summary>
internal static class SteamLocator
{
    public static string? FindSteamDir()
    {
        try
        {
            using var k = Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam");
            if (k?.GetValue("SteamPath") is string p && Directory.Exists(p)) return Path.GetFullPath(p);
        }
        catch { }
        foreach (var rootKey in new[] { @"SOFTWARE\WOW6432Node\Valve\Steam", @"SOFTWARE\Valve\Steam" })
        {
            try
            {
                using var k = Registry.LocalMachine.OpenSubKey(rootKey);
                if (k?.GetValue("InstallPath") is string p && Directory.Exists(p)) return p;
            }
            catch { }
        }
        return null;
    }

    public static List<SteamGame> FindInstalledGames()
    {
        var result = new List<SteamGame>();
        var steam = FindSteamDir();
        if (steam is null) return result;

        var libs = new List<string> { steam };
        try
        {
            var vdf = Path.Combine(steam, "steamapps", "libraryfolders.vdf");
            if (File.Exists(vdf))
                foreach (var p in SteamLibraryParser.ParseLibraryPaths(File.ReadAllText(vdf)))
                    if (!libs.Contains(p, StringComparer.OrdinalIgnoreCase)) libs.Add(p);
        }
        catch { }

        foreach (var lib in libs)
        {
            try
            {
                var apps = Path.Combine(lib, "steamapps");
                if (!Directory.Exists(apps)) continue;
                foreach (var acf in Directory.EnumerateFiles(apps, "appmanifest_*.acf"))
                {
                    try
                    {
                        var g = SteamLibraryParser.ParseManifest(File.ReadAllText(acf), lib);
                        if (g is not null && !result.Any(x => x.AppId == g.AppId)) result.Add(g);
                    }
                    catch { }
                }
            }
            catch { }
        }
        return result.OrderBy(g => g.Name, StringComparer.CurrentCultureIgnoreCase).ToList();
    }

    /// <summary>Файл с обложкой/значком игры или null.</summary>
    public static string? FindCoverFile(string appId)
    {
        var steam = FindSteamDir();
        if (string.IsNullOrEmpty(appId) || steam is null || appId.Any(c => !char.IsAsciiDigit(c))) return null;
        var cache = Path.Combine(steam, "appcache", "librarycache");
        if (!Directory.Exists(cache)) return null;
        try
        {
            // Старый формат: плоские файлы.
            foreach (var name in new[] { $"{appId}_icon.jpg", $"{appId}_library_600x900.jpg", $"{appId}_header.jpg" })
            {
                var f = Path.Combine(cache, name);
                if (File.Exists(f)) return f;
            }
            // Новый формат: папка <appid> с подпапками-хешами.
            var dir = Path.Combine(cache, appId);
            if (Directory.Exists(dir))
            {
                var files = Directory.EnumerateFiles(dir, "*.*", SearchOption.AllDirectories)
                    .Where(f => f.EndsWith(".jpg", StringComparison.OrdinalIgnoreCase) || f.EndsWith(".png", StringComparison.OrdinalIgnoreCase))
                    .ToList();
                foreach (var pref in new[] { "library_600x900", "library_capsule", "header" })
                {
                    var hit = files.FirstOrDefault(f => Path.GetFileNameWithoutExtension(f).Equals(pref, StringComparison.OrdinalIgnoreCase));
                    if (hit is not null) return hit;
                }
                // Значок игры лежит под хеш-именем (40 hex).
                var icon = files.FirstOrDefault(f => Path.GetFileNameWithoutExtension(f).Length == 40);
                if (icon is not null) return icon;
                return files.FirstOrDefault();
            }
        }
        catch { }
        return null;
    }
}
