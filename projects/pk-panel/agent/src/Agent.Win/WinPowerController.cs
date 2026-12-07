using System.Diagnostics;
using PkPanel.Agent.Core;
using PkPanel.Agent.Win.Native;

namespace PkPanel.Agent.Win;

/// <summary>Фиксированные вызовы. Никаких параметров снаружи.</summary>
internal sealed class WinPowerController : IPowerController
{
    private readonly IAgentLog _log;
    public WinPowerController(IAgentLog log) => _log = log;

    public void Lock()
    {
        if (!Win32.LockWorkStation()) throw new InvalidOperationException("LockWorkStation не сработал");
    }

    public void Sleep()
    {
        // Небольшая пауза, чтобы телефон успел получить ответ до засыпания.
        Task.Run(async () =>
        {
            await Task.Delay(700);
            try { Win32.SetSuspendState(false, false, false); }
            catch (Exception e) { _log.Warn("Сон не удался: " + e.Message); }
        });
    }

    public void Shutdown()
    {
        var exe = Path.Combine(Environment.SystemDirectory, "shutdown.exe");
        var psi = new ProcessStartInfo(exe, "/s /t 5")
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden,
        };
        using var p = Process.Start(psi);
    }
}
