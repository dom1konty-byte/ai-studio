using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

/// <summary>agent.log с ротацией по 1 МБ (одна копия .1) и crash.log.</summary>
internal sealed class FileLog : IAgentLog
{
    private const long MaxBytes = 1024 * 1024;
    private static readonly object Gate = new();

    public void Info(string message) => Write("INFO", message);
    public void Warn(string message) => Write("WARN", message);

    private static void Write(string level, string message)
    {
        try
        {
            lock (Gate)
            {
                AppPaths.Ensure();
                var path = AppPaths.AgentLog;
                var fi = new FileInfo(path);
                if (fi.Exists && fi.Length > MaxBytes)
                {
                    File.Move(path, path + ".1", true);
                }
                var clean = message.Replace('\r', ' ').Replace('\n', ' ');
                File.AppendAllText(path, $"{DateTime.Now:yyyy-MM-dd HH:mm:ss} {level} {clean}{Environment.NewLine}");
            }
        }
        catch { /* лог не должен ронять агента */ }
    }

    public static void Crash(string where, Exception? e)
    {
        try
        {
            lock (Gate)
            {
                AppPaths.Ensure();
                var fi = new FileInfo(AppPaths.CrashLog);
                if (fi.Exists && fi.Length > MaxBytes) File.Move(AppPaths.CrashLog, AppPaths.CrashLog + ".1", true);
                File.AppendAllText(AppPaths.CrashLog,
                    $"{DateTime.Now:yyyy-MM-dd HH:mm:ss} [{where}] {e}{Environment.NewLine}{Environment.NewLine}");
            }
        }
        catch { }
    }
}
