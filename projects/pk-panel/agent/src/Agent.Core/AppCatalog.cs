using System.Text.RegularExpressions;

namespace PkPanel.Agent.Core;

/// <summary>Правила для приложений Microsoft Store (kind «store»).</summary>
public static partial class StoreAppRules
{
    public const int MaxAumidLength = 256;

    // PackageFamilyName (имя + «_» + 13 символов издателя) + «!» + идентификатор приложения. Только эти символы: ни пробелов, ни слэшей, ни кавычек.
    [GeneratedRegex(@"^[A-Za-z0-9._-]+_[a-z0-9]{13}![A-Za-z0-9._-]+\z")] private static partial Regex AumidRegex();

    public static bool IsValidAumid(string? aumid) =>
        aumid is not null && aumid.Length <= MaxAumidLength && AumidRegex().IsMatch(aumid);

    /// <summary>Строка для запуска через оболочку: shell:AppsFolder\&lt;AUMID&gt;. Для неверного AUMID — null.</summary>
    public static string? LaunchTarget(string? aumid) => IsValidAumid(aumid) ? @"shell:AppsFolder\" + aumid : null;
}

public sealed record StoreApp(string Name, string Aumid);

/// <summary>Источник списка приложений из shell:AppsFolder (в Windows — COM, в тестах — подмена).</summary>
public interface IStoreAppSource
{
    IEnumerable<StoreApp> Enumerate();
}

/// <summary>Программа из меню «Пуск»: имя ярлыка, путь к .lnk и цель ярлыка (если удалось узнать).</summary>
public sealed record StartMenuProgram(string Name, string LnkPath, string? Target);

/// <summary>Чтение цели ярлыка без запуска (IShellLinkW). null — цель неизвестна.</summary>
public interface IShortcutResolver
{
    string? ResolveTarget(string lnkPath);
}

/// <summary>Обход папок меню «Пуск». Реализация не должна заходить в reparse points (ссылки, junction).</summary>
public interface IStartMenuFs
{
    IEnumerable<string> SubDirectories(string dir);
    IEnumerable<string> ShortcutFiles(string dir);
}

public static partial class AppCatalogLogic
{
    public const int MaxDepth = 8;
    public const int MaxShortcuts = 5000;

    [GeneratedRegex(@"(^|[\s_-])help($|[\s_-])", RegexOptions.IgnoreCase)] private static partial Regex HelpWord();

    private static readonly string[] BadNameParts =
    {
        "uninstall", "удаление", "удалить", "справк", "readme", "read me", "read-me", "release notes", "license", "лицензи", "documentation", "руководство пользователя", "user guide",
    };
    private static readonly HashSet<string> BadTargetExt = new(StringComparer.OrdinalIgnoreCase)
    {
        ".url", ".txt", ".chm", ".pdf", ".htm", ".html", ".rtf", ".doc", ".docx", ".md", ".log", ".ini", ".xml", ".hlp", ".mht",
    };

    private static readonly char[] Seps = { '\\', '/' };

    // Свой разбор пути по «\»: поведение не зависит от ОС (в тестах на Linux тоже работает).
    private static string BaseName(string path)
    {
        var f = path[(path.LastIndexOfAny(Seps) + 1)..];
        var dot = f.LastIndexOf('.');
        return dot > 0 ? f[..dot] : f;
    }

    /// <summary>Нужен ли пункт в списке по имени ярлыка (деинсталляторы, справка, readme — нет).</summary>
    public static bool IsNameAllowed(string name)
    {
        if (string.IsNullOrWhiteSpace(name)) return false;
        foreach (var bad in BadNameParts)
            if (name.Contains(bad, StringComparison.OrdinalIgnoreCase)) return false;
        if (HelpWord().IsMatch(name)) return false;
        return true;
    }

    /// <summary>Цель ярлыка допустима: неизвестная — да; известная — не документ/ссылка и не папка (нет расширения).</summary>
    public static bool IsTargetAllowed(string? target)
    {
        if (string.IsNullOrWhiteSpace(target)) return true;
        var file = target[(target.LastIndexOfAny(Seps) + 1)..];
        var dot = file.LastIndexOf('.');
        var ext = dot < 0 ? "" : file[dot..];
        if (string.IsNullOrEmpty(ext)) return false;
        if (BadTargetExt.Contains(ext)) return false;
        if (file.StartsWith("unins", StringComparison.OrdinalIgnoreCase) || file.StartsWith("uninst", StringComparison.OrdinalIgnoreCase)) return false;
        return true;
    }

    /// <summary>Собрать пути .lnk из корней меню «Пуск»: рекурсивно, с ограничением глубины и количества.</summary>
    public static List<string> CollectShortcuts(IEnumerable<string> roots, IStartMenuFs fs)
    {
        var result = new List<string>();
        foreach (var root in roots)
        {
            if (string.IsNullOrWhiteSpace(root)) continue;
            Walk(root, 0);
        }
        return result;

        void Walk(string dir, int depth)
        {
            if (result.Count >= MaxShortcuts) return;
            IEnumerable<string> files;
            try { files = fs.ShortcutFiles(dir).ToList(); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return; }
            foreach (var f in files)
            {
                if (result.Count >= MaxShortcuts) return;
                if (f.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase)) result.Add(f);
            }
            if (depth >= MaxDepth) return;
            IEnumerable<string> subs;
            try { subs = fs.SubDirectories(dir).ToList(); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return; }
            foreach (var d in subs) Walk(d, depth + 1);
        }
    }

    /// <summary>Отфильтровать ярлыки, определить цели, схлопнуть дубли (имя + цель), отсортировать по имени. Пути .lnk должны проходить проверку плитки.</summary>
    public static List<StartMenuProgram> BuildPrograms(IEnumerable<string> lnkPaths, IShortcutResolver resolver)
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var list = new List<StartMenuProgram>();
        foreach (var lnk in lnkPaths)
        {
            var name = BaseName(lnk);
            if (!IsNameAllowed(name)) continue;
            if (name.Length > 60) name = name[..60];
            if (TileValidator.ValidatePath(lnk) is not null || !lnk.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase)) continue;
            string? target;
            try { target = resolver.ResolveTarget(lnk); } catch { target = null; }
            if (!IsTargetAllowed(target)) continue;
            if (!seen.Add(name + "|" + (string.IsNullOrWhiteSpace(target) ? lnk : target))) continue;
            list.Add(new StartMenuProgram(name, lnk, string.IsNullOrWhiteSpace(target) ? null : target));
        }
        return list.OrderBy(p => p.Name, StringComparer.CurrentCultureIgnoreCase).ToList();
    }

    /// <summary>Только приложения Магазина (AUMID с «!» и верного вида), без дублей по AUMID, с непустым именем.</summary>
    public static List<StoreApp> FilterStoreApps(IEnumerable<StoreApp> apps)
    {
        var seen = new HashSet<string>(StringComparer.Ordinal);
        var list = new List<StoreApp>();
        foreach (var a in apps)
        {
            if (a is null || !StoreAppRules.IsValidAumid(a.Aumid) || string.IsNullOrWhiteSpace(a.Name) || a.Name.Any(char.IsControl)) continue;
            if (!seen.Add(a.Aumid)) continue;
            list.Add(a.Name.Length > 60 ? a with { Name = a.Name[..60] } : a);
        }
        return list.OrderBy(a => a.Name, StringComparer.CurrentCultureIgnoreCase).ToList();
    }

    /// <summary>Фильтр списка по части имени (без учёта регистра). Пустой запрос — всё.</summary>
    public static List<T> Search<T>(IEnumerable<T> items, Func<T, string> name, string? query)
    {
        var q = (query ?? "").Trim();
        return q.Length == 0 ? items.ToList() : items.Where(i => name(i).Contains(q, StringComparison.CurrentCultureIgnoreCase)).ToList();
    }
}
