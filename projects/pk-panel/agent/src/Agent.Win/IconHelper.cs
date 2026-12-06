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
            case TileKinds.Steam:
                var id = t.Target[(t.Target.LastIndexOf('/') + 1)..];
                var cover = SteamLocator.FindCoverFile(id);
                return cover is null ? null : FromFile(cover);
            default: return null;
        }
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
