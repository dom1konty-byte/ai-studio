using System.Runtime.InteropServices;
using System.Text;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win.Native;

/// <summary>Обход меню «Пуск»: reparse points (ссылки, junction) пропускаются и не открываются.</summary>
internal sealed class WinStartMenuFs : IStartMenuFs
{
    public static IEnumerable<string> Roots()
    {
        var common = Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms);
        var user = Environment.GetFolderPath(Environment.SpecialFolder.Programs);
        foreach (var r in new[] { common, user })
            if (!string.IsNullOrEmpty(r) && Directory.Exists(r) && !IsReparse(r)) yield return r;
    }

    private static bool IsReparse(string path)
    {
        try { return (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0; }
        catch { return true; }
    }

    public IEnumerable<string> SubDirectories(string dir) =>
        Directory.EnumerateDirectories(dir).Where(d => !IsReparse(d));

    public IEnumerable<string> ShortcutFiles(string dir) =>
        Directory.EnumerateFiles(dir, "*.lnk").Where(f => !IsReparse(f));
}

/// <summary>Цель ярлыка через IShellLinkW. Ярлык только читается: Resolve() не вызывается, ничего не запускается и не ищется.</summary>
internal sealed class ShellLinkResolver : IShortcutResolver
{
    [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellLinkW
    {
        [PreserveSig] int GetPath([MarshalAs(UnmanagedType.LPWStr)] StringBuilder file, int max, IntPtr findData, uint flags);
        [PreserveSig] int GetIDList(out IntPtr pidl);
        [PreserveSig] int SetIDList(IntPtr pidl);
        [PreserveSig] int GetDescription([MarshalAs(UnmanagedType.LPWStr)] StringBuilder name, int max);
        [PreserveSig] int SetDescription([MarshalAs(UnmanagedType.LPWStr)] string name);
        [PreserveSig] int GetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] StringBuilder dir, int max);
        [PreserveSig] int SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string dir);
        [PreserveSig] int GetArguments([MarshalAs(UnmanagedType.LPWStr)] StringBuilder args, int max);
        [PreserveSig] int SetArguments([MarshalAs(UnmanagedType.LPWStr)] string args);
        [PreserveSig] int GetHotkey(out short hotkey);
        [PreserveSig] int SetHotkey(short hotkey);
        [PreserveSig] int GetShowCmd(out int cmd);
        [PreserveSig] int SetShowCmd(int cmd);
        [PreserveSig] int GetIconLocation([MarshalAs(UnmanagedType.LPWStr)] StringBuilder path, int max, out int icon);
        [PreserveSig] int SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string path, int icon);
        [PreserveSig] int SetRelativePath([MarshalAs(UnmanagedType.LPWStr)] string path, uint reserved);
        [PreserveSig] int Resolve(IntPtr hwnd, uint flags);
        [PreserveSig] int SetPath([MarshalAs(UnmanagedType.LPWStr)] string file);
    }

    [ComImport, Guid("0000010B-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IPersistFile
    {
        [PreserveSig] int GetClassID(out Guid clsid);
        [PreserveSig] int IsDirty();
        [PreserveSig] int Load([MarshalAs(UnmanagedType.LPWStr)] string file, uint mode);
        [PreserveSig] int Save([MarshalAs(UnmanagedType.LPWStr)] string file, [MarshalAs(UnmanagedType.Bool)] bool remember);
        [PreserveSig] int SaveCompleted([MarshalAs(UnmanagedType.LPWStr)] string file);
        [PreserveSig] int GetCurFile([MarshalAs(UnmanagedType.LPWStr)] out string file);
    }

    private static readonly Guid ClsidShellLink = new("00021401-0000-0000-C000-000000000046");
    private const uint STGM_READ = 0;

    /// <summary>Вызывать из STA-потока.</summary>
    public string? ResolveTarget(string lnkPath)
    {
        object? obj = null;
        try
        {
            var t = Type.GetTypeFromCLSID(ClsidShellLink);
            if (t is null) return null;
            obj = Activator.CreateInstance(t);
            if (obj is null) return null;
            if (((IPersistFile)obj).Load(lnkPath, STGM_READ) != 0) return null;
            var sb = new StringBuilder(1024);
            if (((IShellLinkW)obj).GetPath(sb, sb.Capacity, IntPtr.Zero, 0) != 0) return null;
            var s = sb.ToString();
            return s.Length == 0 ? null : s;
        }
        catch (Exception e) when (e is COMException or InvalidCastException or InvalidOperationException) { return null; }
        finally { if (obj is not null && Marshal.IsComObject(obj)) Marshal.FinalReleaseComObject(obj); }
    }
}

/// <summary>Список приложений из shell:AppsFolder (FOLDERID_AppsFolder), AUMID — свойство System.AppUserModel.ID.</summary>
internal sealed class AppsFolderSource : IStoreAppSource
{
    [StructLayout(LayoutKind.Sequential)]
    private struct PropertyKey { public Guid Fmtid; public uint Pid; }

    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellItem
    {
        [PreserveSig] int BindToHandler(IntPtr pbc, ref Guid bhid, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out object ppv);
        [PreserveSig] int GetParent(out IntPtr ppsi);
        [PreserveSig] int GetDisplayName(uint sigdn, out IntPtr name);
        [PreserveSig] int GetAttributes(uint mask, out uint attrs);
        [PreserveSig] int Compare(IntPtr psi, uint hint, out int order);
    }

    // Порядок методов = таблица виртуальных методов IShellItem2. Нужен только GetString, остальные — заглушки.
    [ComImport, Guid("7e9fb0d3-919f-4307-ab2e-9b1860310c93"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellItem2 : IShellItem
    {
        [PreserveSig] int GetPropertyStore(uint flags, ref Guid riid, out IntPtr ppv);
        [PreserveSig] int GetPropertyStoreWithCreateObject(uint flags, IntPtr punk, ref Guid riid, out IntPtr ppv);
        [PreserveSig] int GetPropertyStoreForKeys(IntPtr keys, uint count, uint flags, ref Guid riid, out IntPtr ppv);
        [PreserveSig] int GetPropertyDescriptionList(ref PropertyKey key, ref Guid riid, out IntPtr ppv);
        [PreserveSig] int Update(IntPtr pbc);
        [PreserveSig] int GetProperty(ref PropertyKey key, IntPtr ppropvar);
        [PreserveSig] int GetCLSID(ref PropertyKey key, out Guid clsid);
        [PreserveSig] int GetFileTime(ref PropertyKey key, out long ft);
        [PreserveSig] int GetInt32(ref PropertyKey key, out int value);
        [PreserveSig] int GetString(ref PropertyKey key, out IntPtr value);
    }

    [ComImport, Guid("70629033-e363-4a28-a567-0db78006e6d7"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IEnumShellItems
    {
        [PreserveSig] int Next(uint celt, [MarshalAs(UnmanagedType.Interface)] out IShellItem item, out uint fetched);
        [PreserveSig] int Skip(uint celt);
        [PreserveSig] int Reset();
        [PreserveSig] int Clone(out IntPtr ppenum);
    }

    [DllImport("shell32.dll", PreserveSig = true)]
    private static extern int SHGetKnownFolderItem(ref Guid rfid, uint flags, IntPtr token, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out IShellItem ppv);

    private static Guid FolderIdAppsFolder = new("1e87508d-89c2-42f0-8a7e-645a0f50ca58");
    private static Guid BhidEnumItems = new("94f60519-2850-4924-aa5a-d15e84868039");
    private static Guid IidEnumShellItems = new("70629033-e363-4a28-a567-0db78006e6d7");
    private static Guid IidShellItem = new("43826d1e-e718-42ee-bc55-a1e261c37bfe");
    private static readonly Guid PkeyAumidFmt = new("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
    private const uint SIGDN_NORMALDISPLAY = 0;
    private const int MaxItems = 3000;

    /// <summary>Вызывать из STA-потока. Фильтр по формату AUMID делает AppCatalogLogic.FilterStoreApps.</summary>
    public IEnumerable<StoreApp> Enumerate()
    {
        var result = new List<StoreApp>();
        IShellItem? folder = null;
        object? enumObj = null;
        try
        {
            var rfid = FolderIdAppsFolder; var iid = IidShellItem;
            if (SHGetKnownFolderItem(ref rfid, 0, IntPtr.Zero, ref iid, out folder) != 0 || folder is null) return result;
            var bhid = BhidEnumItems; var iidEnum = IidEnumShellItems;
            if (folder.BindToHandler(IntPtr.Zero, ref bhid, ref iidEnum, out enumObj) != 0 || enumObj is not IEnumShellItems en) return result;
            while (result.Count < MaxItems && en.Next(1, out var item, out var fetched) == 0 && fetched == 1 && item is not null)
            {
                try
                {
                    var aumid = GetAumid(item);
                    var name = GetName(item);
                    if (aumid is not null && name is not null) result.Add(new StoreApp(name, aumid));
                }
                finally { Marshal.ReleaseComObject(item); }
            }
        }
        catch (Exception e) when (e is COMException or InvalidCastException or DllNotFoundException or EntryPointNotFoundException) { }
        finally
        {
            if (enumObj is not null && Marshal.IsComObject(enumObj)) Marshal.ReleaseComObject(enumObj);
            if (folder is not null) Marshal.ReleaseComObject(folder);
        }
        return result;
    }

    private static string? GetAumid(IShellItem item)
    {
        if (item is not IShellItem2 i2) return null;
        var key = new PropertyKey { Fmtid = PkeyAumidFmt, Pid = 5 };
        return TakeString(i2.GetString(ref key, out var p), p);
    }

    private static string? GetName(IShellItem item) => TakeString(item.GetDisplayName(SIGDN_NORMALDISPLAY, out var p), p);

    private static string? TakeString(int hr, IntPtr p)
    {
        if (hr != 0 || p == IntPtr.Zero) return null;
        try { return Marshal.PtrToStringUni(p); }
        finally { Marshal.FreeCoTaskMem(p); }
    }
}
