using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace PkPanel.Agent.Core;

public static class TileKinds
{
    public const string App = "app", Steam = "steam", Url = "url", Folder = "folder", Store = "store";
    public static readonly string[] All = { App, Steam, Url, Folder, Store };
}

public sealed class Tile
{
    [JsonPropertyName("id")] public string Id { get; set; } = "";
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("kind")] public string Kind { get; set; } = "";
    [JsonPropertyName("target")] public string Target { get; set; } = "";
    /// <summary>PNG 128x128 в base64 или null.</summary>
    [JsonPropertyName("iconPng")] public string? IconPng { get; set; }

    public Tile Clone() => (Tile)MemberwiseClone();
}

public static partial class TileValidator
{
    public const int MaxIconBase64Length = 300_000;
    public const int MaxTiles = 60;

    [GeneratedRegex(@"^[A-Za-z0-9_-]{1,64}\z")] private static partial Regex IdRegex();
    [GeneratedRegex(@"^steam://rungameid/[0-9]{1,12}\z")] private static partial Regex SteamRegex();
    [GeneratedRegex(@"^[A-Za-z]:\\")] private static partial Regex DriveRegex();

    public static bool IsValidId(string? id) => id is not null && IdRegex().IsMatch(id);

    /// <summary>Есть ли на ПК то, что открывает плитка. url, steam и store — всегда да; app — файл; folder — папка.</summary>
    public static bool IsAvailable(Tile t, IFileProbe probe) => t.Kind switch
    {
        TileKinds.App => probe.FileExists(t.Target),
        TileKinds.Folder => probe.DirectoryExists(t.Target),
        _ => true,
    };

    public static string SteamUrl(string appId) => "steam://rungameid/" + appId;

    /// <summary>
    /// Полная проверка перед запуском и сохранением из окна: форма И существование файла/папки.
    /// Возвращает текст ошибки или null.
    /// </summary>
    public static string? Validate(Tile? t, IFileProbe probe)
    {
        var shape = ValidateShape(t);
        if (shape is not null) return shape;
        return t!.Kind switch
        {
            TileKinds.App => probe.FileExists(t.Target) ? null : "файл не найден",
            TileKinds.Folder => probe.DirectoryExists(t.Target) ? null : "папка не найдена",
            _ => null,
        };
    }

    /// <summary>
    /// Только форма: id, название, цель допустимого вида, значок. Наличие файла не проверяется:
    /// плитка с пропавшим файлом остаётся в списке (available=false), а не пропадает из tiles.json.
    /// </summary>
    public static string? ValidateShape(Tile? t)
    {
        if (t is null) return "пустая плитка";
        if (!IsValidId(t.Id)) return "неверный id";
        if (string.IsNullOrWhiteSpace(t.Name) || t.Name.Length > 60 || t.Name.Any(char.IsControl)) return "неверное название";
        if (t.Target is null || t.Target.Length is 0 or > 2000 || t.Target.Any(char.IsControl)) return "неверная цель";

        string? err = t.Kind switch
        {
            TileKinds.App => ValidateApp(t.Target),
            TileKinds.Steam => SteamRegex().IsMatch(t.Target) ? null : "неверная ссылка Steam",
            TileKinds.Url => ValidateUrl(t.Target),
            TileKinds.Folder => ValidatePath(t.Target),
            TileKinds.Store => StoreAppRules.IsValidAumid(t.Target) ? null : "неверный идентификатор приложения Магазина",
            _ => "неизвестный вид плитки",
        };
        if (err is not null) return err;
        return ValidateIcon(t.IconPng);
    }

    /// <summary>Полный путь вида C:\dir\file; без «..», без UNC и без служебных символов.</summary>
    public static string? ValidatePath(string path)
    {
        if (!DriveRegex().IsMatch(path)) return "нужен полный путь вида C:\\...";
        if (path.IndexOfAny(new[] { '<', '>', '"', '|', '?', '*' }) >= 0 || path.IndexOf(':', 2) >= 0) return "недопустимые символы в пути";
        if (path.Split('\\', '/').Any(seg => seg == ".." || seg == ".")) return "путь с «..»";
        return null;
    }

    private static string? ValidateApp(string target)
    {
        var e = ValidatePath(target);
        if (e is not null) return e;
        var ext = Path.GetExtension(target).ToLowerInvariant();
        if (ext is not (".exe" or ".lnk")) return "только .exe и .lnk";
        return null;
    }

    private static string? ValidateUrl(string target)
    {
        if (!Uri.TryCreate(target, UriKind.Absolute, out var u)) return "неверная ссылка";
        if (u.Scheme != Uri.UriSchemeHttp && u.Scheme != Uri.UriSchemeHttps) return "только http и https";
        if (string.IsNullOrEmpty(u.Host) || !string.IsNullOrEmpty(u.UserInfo)) return "неверная ссылка";
        if (!target.StartsWith("http://", StringComparison.OrdinalIgnoreCase) && !target.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            return "только http и https";
        return null;
    }

    private static string? ValidateIcon(string? icon)
    {
        if (string.IsNullOrEmpty(icon)) return null;
        if (icon.Length > MaxIconBase64Length) return "значок слишком большой";
        try
        {
            var b = Convert.FromBase64String(icon);
            byte[] sig = { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };
            if (b.Length < 8 || !b.AsSpan(0, 8).SequenceEqual(sig)) return "значок не PNG";
        }
        catch (FormatException) { return "значок не base64"; }
        return null;
    }
}

public sealed record TilesLoadResult(List<Tile> Tiles, List<string> Errors);

/// <summary>tiles.json: {version:1, tiles:[...]}. Хранит текущий набор плиток, уведомляет об изменении.</summary>
public sealed class TileCatalog
{
    private const long MaxFileBytes = 8 * 1024 * 1024;

    private readonly string? _path;
    private readonly IFileProbe _probe;
    private readonly IAgentLog _log;
    private readonly object _lock = new();
    private List<Tile> _tiles = new();

    public event Action? Changed;

    public TileCatalog(string? path, IFileProbe? probe = null, IAgentLog? log = null)
    {
        _path = path;
        _probe = probe ?? new RealFileProbe();
        _log = log ?? NullLog.Instance;
    }

    public IFileProbe Probe => _probe;

    public IReadOnlyList<Tile> Tiles
    {
        get { lock (_lock) { return _tiles.Select(t => t.Clone()).ToList(); } }
    }

    /// <summary>Строка «id=0/1», меняется, когда файл или папка плитки появились или исчезли.</summary>
    public string AvailabilitySignature()
    {
        var tiles = Tiles;
        return string.Join("|", tiles.Select(t => t.Id + "=" + (TileValidator.IsAvailable(t, _probe) ? "1" : "0")));
    }

    public Tile? Find(string id)
    {
        lock (_lock) { return _tiles.FirstOrDefault(t => t.Id == id)?.Clone(); }
    }

    private sealed class FileModel
    {
        [JsonPropertyName("version")] public int Version { get; set; } = 1;
        [JsonPropertyName("tiles")] public List<Tile> Tiles { get; set; } = new();
    }

    /// <summary>Разобрать JSON. Плитки неверной формы отбрасываются и попадают в Errors. Существование файлов не проверяется.</summary>
    public static TilesLoadResult Parse(string json)
    {
        var errors = new List<string>();
        var result = new List<Tile>();
        FileModel? m;
        try { m = JsonSerializer.Deserialize<FileModel>(json); }
        catch (JsonException e) { errors.Add("tiles.json: " + e.Message); return new(result, errors); }
        if (m is null || m.Version != 1) { errors.Add("tiles.json: неподдерживаемая версия"); return new(result, errors); }

        var ids = new HashSet<string>();
        foreach (var t in m.Tiles ?? new())
        {
            if (result.Count >= TileValidator.MaxTiles) { errors.Add("слишком много плиток"); break; }
            var err = TileValidator.ValidateShape(t);
            if (err is null && !ids.Add(t.Id)) err = "повторяющийся id";
            if (err is not null) { errors.Add($"плитка «{t?.Id}»: {err}"); continue; }
            result.Add(t!);
        }
        return new(result, errors);
    }

    public TilesLoadResult Load()
    {
        TilesLoadResult r;
        if (_path is null || !File.Exists(_path)) r = new(new(), new());
        else
        {
            try
            {
                if (new FileInfo(_path).Length > MaxFileBytes) r = new(new(), new() { "tiles.json слишком большой" });
                else r = Parse(File.ReadAllText(_path));
            }
            catch (IOException e) { r = new(new(), new() { "tiles.json: " + e.Message }); }
        }
        foreach (var e in r.Errors) _log.Warn(e);
        lock (_lock) { _tiles = r.Tiles; }
        Changed?.Invoke();
        return r;
    }

    /// <summary>Заменить набор плиток (окно настроек). Бросает ArgumentException, если есть плитка неверной формы. Наличие файлов проверяет окно (TileValidator.Validate).</summary>
    public void Replace(IEnumerable<Tile> tiles)
    {
        var list = tiles.Select(t => t.Clone()).ToList();
        if (list.Count > TileValidator.MaxTiles) throw new ArgumentException("слишком много плиток");
        var ids = new HashSet<string>();
        foreach (var t in list)
        {
            var err = TileValidator.ValidateShape(t);
            if (err is null && !ids.Add(t.Id)) err = "повторяющийся id";
            if (err is not null) throw new ArgumentException($"плитка «{t.Name}»: {err}");
        }
        if (_path is not null)
        {
            var dir = Path.GetDirectoryName(_path);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            var tmp = _path + ".tmp";
            File.WriteAllText(tmp, JsonSerializer.Serialize(new FileModel { Tiles = list }, new JsonSerializerOptions { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping }));
            File.Move(tmp, _path, true);
        }
        lock (_lock) { _tiles = list; }
        Changed?.Invoke();
    }

    public static string NewTileId() => "t" + AgentCrypto.NewId();
}
