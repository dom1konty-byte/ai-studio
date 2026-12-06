using System.Security.Cryptography.X509Certificates;
using PkPanel.Agent.Core;
using PkPanel.Agent.Win.UI;

namespace PkPanel.Agent.Win;

internal static class Program
{
    // Одиночный экземпляр — только по своему мьютексу (урок: не по классу окна).
    private const string MutexName = @"Global\PkPanelAgent.Single.6f2d1c";
    private const string QuitEventName = @"Global\PkPanelAgent.Quit.6f2d1c";

    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Contains("--quit")) return SignalQuit();

        Mutex? mutex = null;
        try
        {
            mutex = new Mutex(true, MutexName, out var created);
            if (!created) { mutex.Dispose(); return 0; }
        }
        catch (UnauthorizedAccessException) { return 0; } // мьютекс уже есть у экземпляра с другими правами
        catch (Exception e) { FileLog.Crash("mutex", e); return 1; }

        var log = new FileLog();
        try
        {
            AppPaths.Ensure();
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
            Application.ThreadException += (_, e) => { FileLog.Crash("ui-thread", e.Exception); log.Warn("Сбой интерфейса: " + e.Exception.Message); };
            AppDomain.CurrentDomain.UnhandledException += (_, e) => FileLog.Crash("domain", e.ExceptionObject as Exception);
            TaskScheduler.UnobservedTaskException += (_, e) => { FileLog.Crash("task", e.Exception); e.SetObserved(); };

            ApplicationConfiguration.Initialize();
            log.Info($"Агент {AgentHost.Version} запускается");

            var settings = AgentSettings.LoadOrCreate();
            var cert = CertificateStore.LoadOrCreate(log);
            var probe = new RealFileProbe();
            var tiles = new TileCatalog(AppPaths.Tiles, probe, log);
            tiles.Load();

            var audio = new WinAudioController();
            var media = new MediaService(new WinMediaBackend(log), TimeProvider.System, log);
            var studio = new StudioService(new GhCli(log), new ClaudeSessionScanner(ClaudeSessionScanner.DefaultRoot(), TimeProvider.System, log),
                () => settings.Repo, TimeProvider.System, log);
            using var sensors = new WinSensorProvider(log);
            var ctx = new AgentContext
            {
                AgentName = settings.Name,
                AgentVersion = AgentHost.Version,
                Pin = new PinManager(),
                Devices = new DeviceStore(AppPaths.Devices, TimeProvider.System, log),
                Limiter = new AuthLimiter(),
                Confirmations = new ConfirmationManager(),
                Tiles = tiles,
                Audio = audio,
                Power = new WinPowerController(log),
                Launcher = new ShellLauncher(log),
                Media = media,
                Studio = studio,
                Log = log,
            };

            var host = new AgentHost(settings, ctx, sensors, audio, cert, log);
            var updates = new UpdateManager(log, () => settings.Repo, AgentHost.Version);
            var tray = new TrayApp(host, log, updates);
            using var updatesCts = new CancellationTokenSource();
            _ = Task.Run(() => updates.RunAsync(updatesCts.Token));

            try { Task.Run(() => host.StartAsync()).GetAwaiter().GetResult(); }
            catch (Exception e)
            {
                FileLog.Crash("start", e);
                log.Warn("Сервер не запустился: " + e.Message);
                tray.Notify("Сервер не запустился (порт " + settings.Port + " занят?). Подробности в agent.log.");
            }

            var udp = new UdpResponder(settings, log);
            udp.Start();

            // Сигнал «выйти» от установщика (--quit при обновлении).
            EventWaitHandle? quit = null;
            try
            {
                quit = new EventWaitHandle(false, EventResetMode.ManualReset, QuitEventName);
                var q = quit;
                new Thread(() => { try { q.WaitOne(); tray.Post(tray.ExitApp); } catch (ObjectDisposedException) { } }) { IsBackground = true }.Start();
            }
            catch (Exception e) { log.Warn("Событие выхода не создано: " + e.Message); }

            Application.Run(tray);

            updatesCts.Cancel();
            udp.Dispose();
            quit?.Dispose();
            Task.Run(async () => await host.DisposeAsync()).Wait(TimeSpan.FromSeconds(5));
            cert.Dispose();
            log.Info("Агент остановлен");
            return 0;
        }
        catch (Exception e)
        {
            FileLog.Crash("main", e);
            return 1;
        }
        finally
        {
            try { mutex.ReleaseMutex(); } catch { }
            mutex.Dispose();
        }
    }

    private static int SignalQuit()
    {
        try
        {
            using var ev = EventWaitHandle.OpenExisting(QuitEventName);
            ev.Set();
            return 0;
        }
        catch (WaitHandleCannotBeOpenedException) { return 0; } // агент не запущен
        catch (Exception e) { FileLog.Crash("quit", e); return 1; }
    }
}
