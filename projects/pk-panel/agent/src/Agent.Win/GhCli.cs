using System.Diagnostics;
using System.Text;
using PkPanel.Agent.Core;
using PkPanel.Agent.Win.Native;

namespace PkPanel.Agent.Win;

/// <summary>
/// Запуск `gh api &lt;endpoint&gt;` без оболочки, аргументы отдельными элементами. Только эндпоинты из белого списка (GhEndpoints.IsAllowed), только чтение.
/// Агент работает с правами администратора, поэтому gh берётся ТОЛЬКО по фиксированному пути
/// %ProgramFiles%\GitHub CLI\gh.exe (и %ProgramW6432%): PATH не просматривается. Перед запуском проверяется подпись Authenticode
/// (WinVerifyTrust) и что организация издателя точно «GitHub, Inc.». Окружение процесса чистое: только то, что нужно gh.
/// Вход gh хранится в Windows Credential Manager и в %APPDATA% пользователя: агент работает от того же пользователя
/// (задача планировщика при входе), поэтому USERPROFILE/APPDATA/LOCALAPPDATA передаются и вход виден.
/// </summary>
internal sealed class GhCli : IGhClient
{
    private static readonly TimeSpan Timeout = TimeSpan.FromSeconds(15);
    private const int MaxOutputChars = 4 * 1024 * 1024;

    private readonly IAgentLog _log;
    private string? _verifiedPath;
    private (DateTime Written, long Length) _verifiedStamp;

    public GhCli(IAgentLog log) => _log = log;

    public async Task<GhResult> ApiAsync(string endpoint, CancellationToken ct)
    {
        if (!GhEndpoints.IsAllowed(endpoint))
        {
            _log.Warn("gh: эндпоинт вне белого списка отклонён");
            return GhResult.Fail(2, "bad endpoint");
        }
        var exe = LocateVerified();
        if (exe is null) return GhResult.Missing;

        var psi = new ProcessStartInfo(exe)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
            WorkingDirectory = Path.GetDirectoryName(exe)!,
        };
        psi.ArgumentList.Add("api");
        psi.ArgumentList.Add(endpoint);
        ApplyCleanEnvironment(psi);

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
                // Читатели должны закончиться, иначе их исключения останутся необработанными.
                try { await Task.WhenAll(outTask, errTask).WaitAsync(TimeSpan.FromSeconds(2)); } catch { }
                if (ct.IsCancellationRequested) throw;
                return GhResult.Timeout;
            }
        }
        catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException or IOException)
        {
            _log.Warn("gh не запустился: " + LogText.Escape(e.Message));
            _verifiedPath = null;
            return GhResult.Missing;
        }
    }

    /// <summary>Чистое окружение: без PATH, HTTPS_PROXY, GH_TOKEN и прочего, что мог подложить пользователь.</summary>
    internal static void ApplyCleanEnvironment(ProcessStartInfo psi)
    {
        psi.Environment.Clear();
        void Set(string name, string? value) { if (!string.IsNullOrEmpty(value)) psi.Environment[name] = value; }
        Set("SystemRoot", Environment.GetEnvironmentVariable("SystemRoot") ?? Environment.GetFolderPath(Environment.SpecialFolder.Windows));
        Set("USERPROFILE", Environment.GetEnvironmentVariable("USERPROFILE") ?? Environment.GetFolderPath(Environment.SpecialFolder.UserProfile));
        Set("APPDATA", Environment.GetEnvironmentVariable("APPDATA") ?? Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData));
        Set("LOCALAPPDATA", Environment.GetEnvironmentVariable("LOCALAPPDATA") ?? Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData));
        Set("ProgramData", Environment.GetEnvironmentVariable("ProgramData") ?? Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData));
        AppPaths.Ensure();
        Set("TEMP", AppPaths.Tmp);
        Set("TMP", AppPaths.Tmp);
        psi.Environment["GH_NO_UPDATE_NOTIFIER"] = "1";
        psi.Environment["GH_PROMPT_DISABLED"] = "1";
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

    /// <summary>Путь к gh после проверки подписи. Результат проверки помнится, пока файл не изменился.</summary>
    private string? LocateVerified()
    {
        foreach (var path in CandidatePaths())
        {
            FileInfo fi;
            try { fi = new FileInfo(path); if (!fi.Exists) continue; }
            catch (Exception) { continue; }

            var stamp = (fi.LastWriteTimeUtc, fi.Length);
            if (_verifiedPath == path && _verifiedStamp == stamp) return path;

            if (!WinTrust.IsSigned(path)) { _log.Warn("gh: подпись файла недействительна или её нет, gh не запущен"); continue; }
            var subject = WinTrust.SignerSubject(path);
            if (subject is null || !System.Text.RegularExpressions.Regex.IsMatch(subject, @"(^|,\s*)O=""?GitHub, Inc\.""?(\s*,|$)"))
            {
                _log.Warn("gh: издатель подписи не GitHub, gh не запущен");
                continue;
            }
            _verifiedPath = path; _verifiedStamp = stamp;
            _log.Info("gh: " + path);
            return path;
        }
        return null;
    }

    /// <summary>Только Program Files (64-бит и обычный). PATH не используется.</summary>
    internal static IEnumerable<string> CandidatePaths()
    {
        var roots = new List<string>();
        foreach (var r in new[] { Environment.GetEnvironmentVariable("ProgramW6432"), Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles) })
            if (!string.IsNullOrEmpty(r) && !roots.Contains(r, StringComparer.OrdinalIgnoreCase)) roots.Add(r);
        return roots.Select(r => Path.Combine(r, "GitHub CLI", "gh.exe"));
    }
}
