using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

/// <summary>Значки плиток: любое изображение или иконка файла → PNG 128×128 (base64).</summary>
internal static class IconHelper
{
    public const int Size = 128;

    public static string? FromFile(string path)
    {
        try
        {
            if (!File.Exists(path)) return null;
            var ext = Path.GetExtension(path).ToLowerInvariant();
            if (ext is ".png" or ".jpg" or ".jpeg" or ".bmp" or ".gif")
            {
                using var img = Image.FromFile(path);
                return ToPng128(img);
            }
            if (ext == ".ico")
            {
                using var ico = new Icon(path, new Size(Size, Size));
                using var bmp = ico.ToBitmap();
                return ToPng128(bmp);
            }
            // Крупная иконка из оболочки (128×128, с прозрачностью), как в проводнике.
            using (var big = Native.ShellIcon.Get(path, Size))
                if (big is not null) return ToPng128(big);
            // Запасной путь: маленькая иконка 32×32.
            using var assoc = Icon.ExtractAssociatedIcon(path);
            if (assoc is null) return null;
            using var b = assoc.ToBitmap();
            return ToPng128(b);
        }
        catch { return null; }
    }

    /// <summary>Значок «по умолчанию» для плитки: из exe/ярлыка или обложка игры Steam.</summary>
    public static string? Auto(Tile t)
    {
        switch (t.Kind)
        {
            case TileKinds.App: return FromFile(t.Target);
            case TileKinds.Store:
                return FromStoreApp(t.Target);
            case TileKinds.Steam:
                var id = t.Target[(t.Target.LastIndexOf('/') + 1)..];
                var cover = SteamLocator.FindCoverFile(id);
                return cover is null ? null : FromCover(cover);
            default: return null;
        }
    }

    /// <summary>Значок приложения Магазина из shell:AppsFolder (128×128). Только для AUMID верного вида.</summary>
    public static string? FromStoreApp(string aumid)
    {
        var path = StoreAppRules.LaunchTarget(aumid);
        if (path is null) return null;
        try
        {
            using var big = Native.ShellIcon.Get(path, Size);
            return big is null ? null : ToPng128(big);
        }
        catch { return null; }
    }

    /// <summary>Обложка игры: пропорции сохраняются, большая сторона не больше 256 (если PNG слишком тяжёлый — 192, затем 128).</summary>
    public static string? FromCover(string path)
    {
        try
        {
            if (!File.Exists(path) || new FileInfo(path).Length > 20 * 1024 * 1024) return null;
            using var img = Image.FromFile(path);
            foreach (var max in new[] { 256, 192, 128 })
            {
                var png = ToPngFit(img, max);
                if (png.Length <= TileValidator.MaxIconBase64Length - 20_000) return png;
            }
            return ToPngFit(img, 128);
        }
        catch { return null; }
    }

    /// <summary>PNG в base64, большая сторона не больше max, пропорции сохраняются, маленькие не увеличиваются.</summary>
    public static string ToPngFit(Image src, int max)
    {
        var (w, h) = ImageMath.FitWithin(src.Width, src.Height, max);
        using var bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bmp))
        {
            g.Clear(Color.Transparent);
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.SmoothingMode = SmoothingMode.HighQuality;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.DrawImage(src, 0, 0, w, h);
        }
        using var ms = new MemoryStream();
        bmp.Save(ms, ImageFormat.Png);
        return Convert.ToBase64String(ms.ToArray());
    }

    public static string ToPng128(Image src)
    {
        using var bmp = new Bitmap(Size, Size, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bmp))
        {
            g.Clear(Color.Transparent);
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.SmoothingMode = SmoothingMode.HighQuality;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            // Вписываем целиком по центру; широкие обложки (header) обрезаем по центру до квадрата не нужно — сохраняем пропорции.
            var scale = Math.Min((float)Size / src.Width, (float)Size / src.Height);
            // Портретные/почти квадратные картинки заполняем с обрезкой, чтобы значок не был полоской.
            var ratio = (float)src.Width / src.Height;
            if (ratio is > 0.5f and < 1.1f) scale = Math.Max((float)Size / src.Width, (float)Size / src.Height);
            var w = src.Width * scale; var h = src.Height * scale;
            g.DrawImage(src, (Size - w) / 2, (Size - h) / 2, w, h);
        }
        using var ms = new MemoryStream();
        bmp.Save(ms, ImageFormat.Png);
        return Convert.ToBase64String(ms.ToArray());
    }

    public static Image? Decode(string? base64)
    {
        if (string.IsNullOrEmpty(base64)) return null;
        try { using var ms = new MemoryStream(Convert.FromBase64String(base64)); using var i = Image.FromStream(ms); return new Bitmap(i); }
        catch { return null; }
    }
}
