using System.Runtime.InteropServices;
using PkPanel.Agent.Core;
using PkPanel.Agent.Win.Native;

namespace PkPanel.Agent.Win;

/// <summary>
/// Открывает плитку без прав администратора: просит запустить процесс explorer (IShellDispatch2.ShellExecute).
/// Process.Start из агента для плиток запрещён: он унаследовал бы права администратора.
/// Если explorer недоступен — отказ (запасного пути через Process.Start нет).
/// </summary>
internal sealed class ShellLauncher : ITileLauncher
{
    private static readonly Guid ClsidShellWindows = new("9BA05972-F6A8-11CF-A442-00A0C90A8F39");
    private static readonly Guid SidTopLevelBrowser = new("4C96BE40-915C-11CF-99D3-00AA004AE837");
    private static readonly Guid IidShellBrowser = new("000214E2-0000-0000-C000-000000000046");
    private static readonly Guid IidDispatch = new("00020400-0000-0000-C000-000000000046");

    private readonly IAgentLog _log;
    public ShellLauncher(IAgentLog log) => _log = log;

    public void Open(Tile tile)
    {
        // Ещё раз проверяем то, что запускаем (защита на случай ошибок выше по цепочке).
        var err = TileValidator.Validate(tile, new RealFileProbe());
        if (err is not null) throw new InvalidOperationException("плитка не прошла проверку: " + err);

        // store: только проверенный по формату AUMID, префикс shell:AppsFolder\ добавляем сами.
        string file = tile.Kind == TileKinds.Store
            ? StoreAppRules.LaunchTarget(tile.Target) ?? throw new InvalidOperationException("неверный идентификатор приложения Магазина")
            : tile.Target;
        string dir = tile.Kind == TileKinds.App ? (Path.GetDirectoryName(tile.Target) ?? "") : "";

        // Не держим цикл приёма сообщений: запуск идёт в фоне (STA-поток), сбой и таймаут пишутся в журнал.
        var id = tile.Id; var kind = tile.Kind;
        _ = Task.Run(async () =>
        {
            Exception? failure = null;
            var th = new Thread(() =>
            {
                try { ShellExecuteViaExplorer(file, dir); }
                catch (Exception e) { failure = e; }
            });
            th.SetApartmentState(ApartmentState.STA);
            th.IsBackground = true;
            th.Start();
            var joined = await Task.Run(() => th.Join(TimeSpan.FromSeconds(10)));
            if (!joined) _log.Warn($"Плитка «{LogText.Escape(id)}»: explorer не ответил за 10 с");
            else if (failure is not null) _log.Warn($"Плитка «{LogText.Escape(id)}»: не удалось открыть через explorer: {LogText.Escape(failure.Message)}");
            else _log.Info($"Открыта плитка «{LogText.Escape(id)}» ({kind})");
        });
    }

    private static void ShellExecuteViaExplorer(string file, string dir)
    {
        var shellWindowsType = Type.GetTypeFromCLSID(ClsidShellWindows) ?? throw new InvalidOperationException("ShellWindows недоступен");
        var shellWindowsObj = Activator.CreateInstance(shellWindowsType)!;
        object? viewDisp = null, desktop = null, browserObj = null; IShellView? view = null;
        try
        {
            var shellWindows = (IShellWindows)shellWindowsObj;
            object loc = 0;          // CSIDL_DESKTOP
            object locRoot = null!;  // VT_EMPTY
            const int SWC_DESKTOP = 0x8;
            const int SWFO_NEEDDISPATCH = 0x1;
            desktop = shellWindows.FindWindowSW(ref loc, ref locRoot, SWC_DESKTOP, out _, SWFO_NEEDDISPATCH);

            var sp = (IComServiceProvider)desktop;
            var sid = SidTopLevelBrowser; var iid = IidShellBrowser;
            var hr = sp.QueryService(ref sid, ref iid, out browserObj);
            if (hr != 0) Marshal.ThrowExceptionForHR(hr);

            var browser = (IShellBrowser)browserObj;
            hr = browser.QueryActiveShellView(out view);
            if (hr != 0) Marshal.ThrowExceptionForHR(hr);

            var iidDisp = IidDispatch;
            hr = view.GetItemObject(0 /* SVGIO_BACKGROUND */, ref iidDisp, out viewDisp);
            if (hr != 0) Marshal.ThrowExceptionForHR(hr);

            dynamic folderView = viewDisp;
            dynamic shell = folderView.Application;
            shell.ShellExecute(file, "", dir, "open", 1);
        }
        finally
        {
            foreach (var o in new object?[] { viewDisp, view, browserObj, desktop, shellWindowsObj })
                if (o is not null && Marshal.IsComObject(o)) { try { Marshal.FinalReleaseComObject(o); } catch { } }
        }
    }
}
