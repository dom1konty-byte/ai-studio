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

        string file = tile.Target;
        string dir = tile.Kind == TileKinds.App ? (Path.GetDirectoryName(tile.Target) ?? "") : "";

        Exception? failure = null;
        var th = new Thread(() =>
        {
            try { ShellExecuteViaExplorer(file, dir); }
            catch (Exception e) { failure = e; }
        });
        th.SetApartmentState(ApartmentState.STA);
        th.IsBackground = true;
        th.Start();
        if (!th.Join(TimeSpan.FromSeconds(10))) throw new TimeoutException("explorer не ответил");
        if (failure is not null) throw new InvalidOperationException("не удалось открыть через explorer: " + failure.Message, failure);
        _log.Info($"Открыта плитка «{tile.Id}» ({tile.Kind})");
    }

    private static void ShellExecuteViaExplorer(string file, string dir)
    {
        var shellWindowsType = Type.GetTypeFromCLSID(ClsidShellWindows) ?? throw new InvalidOperationException("ShellWindows недоступен");
        var shellWindowsObj = Activator.CreateInstance(shellWindowsType)!;
        object? viewDisp = null;
        try
        {
            var shellWindows = (IShellWindows)shellWindowsObj;
            object loc = 0;          // CSIDL_DESKTOP
            object locRoot = null!;  // VT_EMPTY
            const int SWC_DESKTOP = 0x8;
            const int SWFO_NEEDDISPATCH = 0x1;
            var desktop = shellWindows.FindWindowSW(ref loc, ref locRoot, SWC_DESKTOP, out _, SWFO_NEEDDISPATCH);

            var sp = (IComServiceProvider)desktop;
            var sid = SidTopLevelBrowser; var iid = IidShellBrowser;
            var hr = sp.QueryService(ref sid, ref iid, out var browserObj);
            if (hr != 0) Marshal.ThrowExceptionForHR(hr);

            var browser = (IShellBrowser)browserObj;
            hr = browser.QueryActiveShellView(out var view);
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
            if (viewDisp is not null && Marshal.IsComObject(viewDisp)) Marshal.ReleaseComObject(viewDisp);
            Marshal.ReleaseComObject(shellWindowsObj);
        }
    }
}
