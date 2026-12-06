using System.Diagnostics;
using System.Text;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

/// <summary>
/// Запуск `gh api &lt;endpoint&gt;` без оболочки, аргументы отдельными элементами. Только эндпоинты из белого списка (GhEndpoints.IsAllowed),
/// только чтение. gh ищется в Program Files и в папках PATH внутри Program Files/Windows: агент работает с правами администратора,
/// запускать exe из папки, куда пишет обычный пользователь, нельзя.
/// </summary>
internal sealed class GhCli : IGhClient
{
    private static readonly TimeSpan Timeout = TimeSpan.FromSeconds(15);
    private const int MaxOutputChars = 4 * 1024 * 1024;

    private readonly IAgentLog _log;
    private string? _path;

    public GhCli(IAgentLog log) => _log = log;

    public async Task<GhResult> ApiAsync(string endpoint, CancellationToken ct)
    {
        if (!GhEndpoints.IsAllowed(endpoint))
        {
            _log.Warn("gh: эндпоинт вне белого списка отклонён");
            return GhResult.Fail(2, "bad endpoint");
        }
        var exe = _path ??= Locate();
        if (exe is null) return GhResult.Missing;

        var psi = new ProcessStartInfo(exe)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };
        psi.ArgumentList.Add("api");
        psi.ArgumentList.Add(endpoint);
        psi.Environment["GH_PROMPT_DISABLED"] = "1";
        psi.Environment["GH_NO_UPDATE_NOTIFIER"] = "1";
        psi.Environment["NO_COLOR"] = "1";

        try
        {
            using var p = Process.Start(psi);
            if (p is null) return GhResult.Fail(-1, "start failed");
            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(Timeout);
            var outTask = ReadLimitedAsync(p.StandardOutput, cts.Token);
            var errTask = ReadLimitedAsync(p.StandardError, cts.Token);
            try
            {
                await p.WaitForExitAsync(cts.Token);
                var output = await outTask; var err = await errTask;
                return p.ExitCode == 0 ? GhResult.Success(output) : GhResult.Fail(p.ExitCode, err);
            }
            catch (OperationCanceledException)
            {
                try { p.Kill(true); } catch { }
                if (ct.IsCancellationRequested) throw;
                return GhResult.Timeout;
            }
        }
        catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException or IOException)
        {
            _log.Warn("gh не запустился: " + e.Message);
            _path = null;
            return GhResult.Missing;
        }
    }

    private static async Task<string> ReadLimitedAsync(StreamReader r, CancellationToken ct)
    {
        var sb = new StringBuilder();
        var buf = new char[8192];
        int n;
        while ((n = await r.ReadAsync(buf.AsMemory(), ct)) > 0)
        {
            if (sb.Length + n > MaxOutputChars) break;
            sb.Append(buf, 0, n);
        }
        return sb.ToString();
    }

    private string? Locate()
    {
        var secure = SecureRoots();
        var candidates = new List<string>();
        foreach (var root in new[] { Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86) })
            if (!string.IsNullOrEmpty(root)) candidates.Add(Path.Combine(root, "GitHub CLI", "gh.exe"));

        var userDirFound = false;
        foreach (var dir in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator, StringSplitOptions.RemoveEmptyEntries))
        {
            string f;
            try { f = Path.Combine(dir.Trim().Trim('"'), "gh.exe"); } catch (ArgumentException) { continue; }
            if (!Path.IsPathRooted(f)) continue;
            if (IsUnder(f, secure)) candidates.Add(f);
            else if (File.Exists(f)) userDirFound = true;
        }
        foreach (var c in candidates)
        {
            if (File.Exists(c)) { _log.Info("gh: " + c); return c; }
        }
        if (userDirFound) _log.Warn("gh найден только в папке пользователя; для безопасности агент берёт gh только из Program Files");
        return null;
    }

    private static string[] SecureRoots() => new[]
    {
        Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
        Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
        Environment.GetFolderPath(Environment.SpecialFolder.Windows),
    }.Where(s => !string.IsNullOrEmpty(s)).ToArray();

    private static bool IsUnder(string path, string[] roots)
    {
        string full;
        try { full = Path.GetFullPath(path); } catch (Exception) { return false; }
        return roots.Any(r => full.StartsWith(r.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase));
    }
}
