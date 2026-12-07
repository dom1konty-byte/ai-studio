using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

namespace PkPanel.Agent.Win.Native;

/// <summary>Крупная иконка файла через IShellItemImageFactory (до 256 px, как в проводнике), без потери прозрачности.</summary>
internal static class ShellIcon
{
    [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellItemImageFactory
    {
        [PreserveSig] int GetImage(NativeSize size, uint flags, out IntPtr phbm);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeSize { public int cx, cy; }

    [StructLayout(LayoutKind.Sequential)]
    private struct BITMAP
    {
        public int bmType, bmWidth, bmHeight, bmWidthBytes;
        public ushort bmPlanes, bmBitsPixel;
        public IntPtr bmBits;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct BITMAPINFO
    {
        public uint biSize;
        public int biWidth, biHeight;
        public ushort biPlanes, biBitCount;
        public uint biCompression, biSizeImage;
        public int biXPelsPerMeter, biYPelsPerMeter;
        public uint biClrUsed, biClrImportant;
        public uint colors; // место под одну запись палитры, нужен для GetDIBits
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = true)]
    private static extern int SHCreateItemFromParsingName(string path, IntPtr pbc, ref Guid riid, out IShellItemImageFactory ppv);

    [DllImport("gdi32.dll")] private static extern int GetObject(IntPtr h, int cb, out BITMAP bmp);
    [DllImport("gdi32.dll")] private static extern bool DeleteObject(IntPtr h);
    [DllImport("gdi32.dll")] private static extern int GetDIBits(IntPtr hdc, IntPtr hbm, uint start, uint lines, byte[]? bits, ref BITMAPINFO bmi, uint usage);
    [DllImport("user32.dll")] private static extern IntPtr GetDC(IntPtr hwnd);
    [DllImport("user32.dll")] private static extern int ReleaseDC(IntPtr hwnd, IntPtr hdc);

    private const uint SIIGBF_ICONONLY = 0x04;

    /// <summary>Иконка файла размером size×size или null.</summary>
    public static Bitmap? Get(string path, int size)
    {
        var iid = typeof(IShellItemImageFactory).GUID;
        IShellItemImageFactory? f = null;
        IntPtr hbm = IntPtr.Zero;
        try
        {
            if (SHCreateItemFromParsingName(path, IntPtr.Zero, ref iid, out f) != 0 || f is null) return null;
            if (f.GetImage(new NativeSize { cx = size, cy = size }, SIIGBF_ICONONLY, out hbm) != 0 || hbm == IntPtr.Zero) return null;
            return ToBitmap(hbm);
        }
        catch (Exception e) when (e is COMException or DllNotFoundException or EntryPointNotFoundException or InvalidCastException) { return null; }
        finally
        {
            if (hbm != IntPtr.Zero) DeleteObject(hbm);
            if (f is not null) Marshal.ReleaseComObject(f);
        }
    }

    private static Bitmap? ToBitmap(IntPtr hbm)
    {
        if (GetObject(hbm, Marshal.SizeOf<BITMAP>(), out var bm) == 0 || bm.bmWidth <= 0 || bm.bmHeight == 0) return null;
        var w = bm.bmWidth; var h = Math.Abs(bm.bmHeight);
        if (w > 1024 || h > 1024) return null;

        var bmi = new BITMAPINFO { biSize = 40, biWidth = w, biHeight = -h, biPlanes = 1, biBitCount = 32 }; // отрицательная высота = строки сверху вниз
        var data = new byte[w * h * 4];
        var hdc = GetDC(IntPtr.Zero);
        try
        {
            if (GetDIBits(hdc, hbm, 0, (uint)h, data, ref bmi, 0) == 0) return null;
        }
        finally { ReleaseDC(IntPtr.Zero, hdc); }

        // Оболочка отдаёт предумноженную прозрачность. Если прозрачности нет совсем — делаем картинку непрозрачной.
        var anyAlpha = false;
        for (var i = 3; i < data.Length; i += 4) if (data[i] != 0) { anyAlpha = true; break; }
        for (var i = 0; i < data.Length; i += 4)
        {
            if (!anyAlpha) { data[i + 3] = 255; continue; }
            var a = data[i + 3];
            if (a is 0 or 255) continue;
            data[i] = (byte)Math.Min(255, data[i] * 255 / a);
            data[i + 1] = (byte)Math.Min(255, data[i + 1] * 255 / a);
            data[i + 2] = (byte)Math.Min(255, data[i + 2] * 255 / a);
        }

        var bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb);
        var bd = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        try
        {
            for (var y = 0; y < h; y++)
                Marshal.Copy(data, y * w * 4, bd.Scan0 + y * bd.Stride, w * 4);
        }
        finally { bmp.UnlockBits(bd); }
        return bmp;
    }
}
