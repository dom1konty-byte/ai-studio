namespace PkPanel.Agent.Core;

/// <summary>
/// Перенос данных агента из старой папки (%APPDATA%\PkPanel) в новую (%ProgramData%\PkPanel).
/// Старая папка принадлежит обычному пользователю, поэтому ей нельзя доверять: junction/симлинк не открываем,
/// копируем только свои файлы (обычные, не ссылки), после копирования старые удаляем.
/// </summary>
public static class DataMigration
{
    public static readonly string[] Files =
    {
        "settings.json", "tiles.json", "devices.json", "cert.pfx", "update.json", "apps.json",
        "agent.log", "agent.log.1", "crash.log", "crash.log.1",
    };

    public static bool IsReparsePoint(string path)
    {
        try { return (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return true; }
    }

    /// <summary>Сколько файлов перенесено. 0 — переносить нечего или старая папка недоверенная.</summary>
    public static int Migrate(string oldDir, string newDir, IAgentLog log)
    {
        try
        {
            if (!Directory.Exists(oldDir)) return 0;
            if (IsReparsePoint(oldDir)) { log.Warn("Старая папка данных — ссылка (reparse point), перенос пропущен"); return 0; }
            if (IsReparsePoint(newDir)) { log.Warn("Новая папка данных — ссылка (reparse point), перенос пропущен"); return 0; }

            var moved = 0;
            foreach (var name in Files)
            {
                var src = Path.Combine(oldDir, name);
                if (!File.Exists(src)) continue;
                if (IsReparsePoint(src)) { log.Warn($"Старый файл {name} — ссылка, пропущен"); continue; }
                var dst = Path.Combine(newDir, name);
                try
                {
                    // Новые данные главнее: существующий файл не затираем.
                    if (!File.Exists(dst)) { File.Copy(src, dst, false); moved++; }
                    File.Delete(src);
                }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException)
                {
                    log.Warn($"Перенос {name}: {e.Message}");
                }
            }
            try
            {
                if (!Directory.EnumerateFileSystemEntries(oldDir).Any()) Directory.Delete(oldDir);
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
            if (moved > 0) log.Info($"Данные перенесены в новую папку: {moved} файл(ов)");
            return moved;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            log.Warn("Перенос данных: " + e.Message);
            return 0;
        }
    }
}
