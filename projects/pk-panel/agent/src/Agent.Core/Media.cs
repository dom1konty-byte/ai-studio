namespace PkPanel.Agent.Core;

public enum MediaStatus { Closed, Opened, Changing, Stopped, Playing, Paused }

public enum MediaAction { Prev, PlayPause, Next, SeekForward20, SeekBack20 }

/// <summary>
/// Одна медиа-сессия Windows (GlobalSystemMediaTransportControls). Position и Duration — относительно начала дорожки
/// (бэкенд уже вычел StartTime). PositionUpdated — когда программа в последний раз обновила Position (null — неизвестно).
/// </summary>
public sealed record MediaSessionSnapshot(
    string AppId,
    string? Title,
    string? Artist,
    MediaStatus Status,
    TimeSpan Position,
    TimeSpan Duration,
    DateTimeOffset? PositionUpdated,
    double Rate,
    bool PlayPauseToggleEnabled,
    bool PlayEnabled,
    bool PauseEnabled,
    bool NextEnabled,
    bool PrevEnabled,
    bool SeekEnabled,
    bool IsSystemCurrent);

/// <summary>Доступ к медиа-сессиям Windows. В Agent.Win — WinRT, в тестах — подделка.</summary>
public interface IMediaBackend
{
    Task<IReadOnlyList<MediaSessionSnapshot>> ReadSessionsAsync(CancellationToken ct);
    /// <summary>Обложка текущей дорожки: PNG в base64, большая сторона не больше 256, либо null.</summary>
    Task<string?> GetCoverPngAsync(string appId, CancellationToken ct);
    Task<bool> TryControlAsync(string appId, MediaAction action, CancellationToken ct);
    /// <summary>Абсолютная позиция относительно начала дорожки.</summary>
    Task<bool> TrySeekAsync(string appId, TimeSpan position, CancellationToken ct);
    /// <summary>Что-то изменилось (сессии, трек, состояние): можно опросить заново.</summary>
    event Action? Changed;
}

/// <summary>Сообщение media. Position и Duration в секундах (число, дробная часть допустима); Duration 0 — длина неизвестна.</summary>
public sealed record MediaInfo(
    string Title, string Artist, string App, bool Playing,
    double Position, double Duration,
    bool CanPrev, bool CanNext, bool CanPlayPause, bool CanSeek);

/// <summary>Текущее состояние. CoverKey меняется при смене дорожки и когда обложка появилась позже.</summary>
public sealed record MediaState(MediaInfo Info, string AppId, string TrackKey, string CoverKey, string? CoverPng);

/// <summary>Дружелюбное имя программы по AppUserModelId.</summary>
public static class MediaAppNames
{
    private static readonly (string Needle, string Name)[] Known =
    {
        ("spotify", "Spotify"),
        ("yandex.music", "Яндекс Музыка"),
        ("yandexmusic", "Яндекс Музыка"),
        ("yandex", "Яндекс Браузер"),
        ("msedge", "Edge"),
        ("microsoftedge", "Edge"),
        ("chrome", "Chrome"),
        ("firefox", "Firefox"),
        ("308046b0af4a39cb", "Firefox"),
        ("brave", "Brave"),
        ("opera", "Opera"),
        ("vivaldi", "Vivaldi"),
        ("zunemusic", "Медиаплеер"),
        ("zunevideo", "Кино и ТВ"),
        ("wmplayer", "Windows Media Player"),
        ("mediaplayer", "Медиаплеер"),
        ("vlc", "VLC"),
        ("foobar2000", "foobar2000"),
        ("aimp", "AIMP"),
        ("applemusic", "Apple Music"),
        ("itunes", "iTunes"),
        ("tidal", "TIDAL"),
        ("deezer", "Deezer"),
        ("telegram", "Telegram"),
        ("discord", "Discord"),
    };

    public static string Friendly(string? appId)
    {
        if (string.IsNullOrWhiteSpace(appId)) return "Windows";
        var low = appId.ToLowerInvariant();
        foreach (var (needle, name) in Known)
            if (low.Contains(needle)) return name;

        var s = appId.Trim();
        var bang = s.IndexOf('!');
        if (bang > 0) s = s[..bang];
        var us = s.IndexOf('_');
        if (us > 0) s = s[..us];
        if (s.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) s = s[..^4];
        var dot = s.LastIndexOf('.');
        if (dot >= 0 && dot < s.Length - 1) s = s[(dot + 1)..];
        s = new string(s.Where(c => !char.IsControl(c)).ToArray()).Trim();
        if (s.Length == 0) return "Windows";
        if (s.Length > 40) s = s[..40];
        return char.ToUpperInvariant(s[0]) + s[1..];
    }
}

public static class MediaSessionPicker
{
    /// <summary>
    /// Выбор сессии. Берутся сессии с названием дорожки. Среди играющих: текущая в системе, затем прежняя (чтобы не прыгать),
    /// затем первая. Если никто не играет: прежняя, затем текущая в системе, затем первая.
    /// </summary>
    public static MediaSessionSnapshot? Pick(IReadOnlyList<MediaSessionSnapshot> sessions, string? lastAppId)
    {
        var cand = sessions.Where(s => s.Status != MediaStatus.Closed && !string.IsNullOrWhiteSpace(s.Title)).ToList();
        if (cand.Count == 0) return null;
        var playing = cand.Where(s => s.Status == MediaStatus.Playing).ToList();
        if (playing.Count > 0)
            return playing.FirstOrDefault(s => s.IsSystemCurrent)
                ?? playing.FirstOrDefault(s => s.AppId == lastAppId)
                ?? playing[0];
        return cand.FirstOrDefault(s => s.AppId == lastAppId)
            ?? cand.FirstOrDefault(s => s.IsSystemCurrent)
            ?? cand[0];
    }
}

public static class MediaTimeline
{
    /// <summary>Позиция сейчас, в секундах. Пока играет — добавляем время с последнего обновления, не выходя за длину.</summary>
    public static double PositionSeconds(MediaSessionSnapshot s, DateTimeOffset now)
    {
        var pos = Math.Max(0, s.Position.TotalSeconds);
        if (s.Status == MediaStatus.Playing && s.PositionUpdated is { } upd && upd.Year >= 2000)
        {
            var elapsed = (now - upd).TotalSeconds;
            if (elapsed > 0)
            {
                var rate = s.Rate is > 0 and <= 4 ? s.Rate : 1.0;
                pos += Math.Min(elapsed, 6 * 3600) * rate;
            }
        }
        var dur = s.Duration.TotalSeconds;
        if (dur > 0 && pos > dur) pos = dur;
        return Math.Round(pos, 2);
    }

    public static double DurationSeconds(MediaSessionSnapshot s) => Math.Round(Math.Max(0, s.Duration.TotalSeconds), 2);

    public static bool CanPlayPause(MediaSessionSnapshot s) =>
        s.PlayPauseToggleEnabled || (s.Status == MediaStatus.Playing ? s.PauseEnabled : s.PlayEnabled);

    /// <summary>Перемотка возможна, только если программа разрешает и длина известна.</summary>
    public static bool CanSeek(MediaSessionSnapshot s) => s.SeekEnabled && s.Duration > TimeSpan.Zero;
}

/// <summary>Логика «Что играет»: выбор сессии, позиция, проверки can*, обложка при смене дорожки, команды.</summary>
public sealed class MediaService
{
    public const int SeekSeconds = 20;
    /// <summary>Попыток получить обложку новой дорожки и пауза между ними.</summary>
    public const int MaxCoverTries = 8;
    public static readonly TimeSpan CoverRetryInterval = TimeSpan.FromSeconds(1);

    private readonly IMediaBackend _backend;
    private readonly TimeProvider _time;
    private readonly IAgentLog _log;
    private readonly object _lock = new();
    private readonly SemaphoreSlim _poll = new(1, 1);

    private MediaState? _state;
    private MediaSessionSnapshot? _snap;
    private string? _lastAppId;
    private string? _trackKey;
    private string? _cover;
    private int _coverTries;
    private DateTimeOffset _lastCoverTry;
    private string? _lastKnownHash;   // хеш последней принятой обложки (у прошлой дорожки)
    private string? _staleHash;       // хеш обложки прошлой дорожки: новую дорожку с таким хешем не принимаем

    public MediaService(IMediaBackend backend, TimeProvider? time = null, IAgentLog? log = null)
    {
        _backend = backend;
        _time = time ?? TimeProvider.System;
        _log = log ?? NullLog.Instance;
        _backend.Changed += () => Changed?.Invoke();
    }

    /// <summary>Источник сообщил об изменении: хозяин может сразу вызвать PollAsync.</summary>
    public event Action? Changed;

    public MediaState? Current { get { lock (_lock) return _state; } }

    /// <summary>Последняя команда (для тестов).</summary>
    internal Task? PendingCommand { get; private set; }

    public async Task<MediaState?> PollAsync(CancellationToken ct = default)
    {
        await _poll.WaitAsync(ct);
        try
        {
            IReadOnlyList<MediaSessionSnapshot> sessions;
            try { sessions = await _backend.ReadSessionsAsync(ct); }
            catch (OperationCanceledException) { throw; }
            catch (Exception e)
            {
                _log.Warn("Медиа: " + e.Message);
                sessions = Array.Empty<MediaSessionSnapshot>();
            }

            var pick = MediaSessionPicker.Pick(sessions, _lastAppId);
            if (pick is null)
            {
                lock (_lock) { _state = null; _snap = null; _trackKey = null; _cover = null; }
                return null;
            }

            _lastAppId = pick.AppId;
            var title = Clean(pick.Title, 200);
            var artist = Clean(pick.Artist, 200);
            var key = pick.AppId + "\n" + title + "\n" + artist;
            var now = _time.GetUtcNow();
            if (key != _trackKey)
            {
                // Новая дорожка: Windows может ещё отдавать обложку прошлой — запоминаем её хеш и не принимаем такую.
                _trackKey = key; _cover = null; _coverTries = 0; _lastCoverTry = DateTimeOffset.MinValue;
                _staleHash = _lastKnownHash;
            }

            if (_cover is null && _coverTries < MaxCoverTries && now - _lastCoverTry >= CoverRetryInterval)
            {
                _coverTries++;
                _lastCoverTry = now;
                try
                {
                    var got = await _backend.GetCoverPngAsync(pick.AppId, ct);
                    if (got is not null)
                    {
                        var h = HashOf(got);
                        // Хеш прошлой дорожки: пропускаем (ждём новую). Последняя попытка принимает любую:
                        // две дорожки одного альбома честно имеют одну обложку.
                        if (h != _staleHash || _coverTries >= MaxCoverTries) { _cover = got; _lastKnownHash = h; }
                    }
                }
                catch (OperationCanceledException) { throw; }
                catch (Exception e) { _log.Warn("Обложка: " + e.Message); }
            }

            var info = new MediaInfo(title, artist, MediaAppNames.Friendly(pick.AppId),
                pick.Status == MediaStatus.Playing,
                MediaTimeline.PositionSeconds(pick, now), MediaTimeline.DurationSeconds(pick),
                pick.PrevEnabled, pick.NextEnabled, MediaTimeline.CanPlayPause(pick), MediaTimeline.CanSeek(pick));
            var state = new MediaState(info, pick.AppId, key, key + "#" + (_cover is null ? "0" : "1"), _cover);
            lock (_lock) { _state = state; _snap = pick; }
            return state;
        }
        finally { _poll.Release(); }
    }

    /// <summary>
    /// Проверить команду по последнему состоянию и запустить её. Возвращает код ошибки или null:
    /// media_unavailable (ничего не играет), unsupported (программа не умеет).
    /// </summary>
    public string? TryCommand(MediaAction action)
    {
        MediaSessionSnapshot? s;
        lock (_lock) s = _snap;
        if (s is null) return "media_unavailable";

        switch (action)
        {
            case MediaAction.Prev when !s.PrevEnabled: return "unsupported";
            case MediaAction.Next when !s.NextEnabled: return "unsupported";
            case MediaAction.PlayPause when !MediaTimeline.CanPlayPause(s): return "unsupported";
            case MediaAction.SeekForward20 when !MediaTimeline.CanSeek(s): return "unsupported";
            case MediaAction.SeekBack20 when !MediaTimeline.CanSeek(s): return "unsupported";
        }

        var appId = s.AppId;
        if (action is MediaAction.SeekForward20 or MediaAction.SeekBack20)
        {
            var delta = action == MediaAction.SeekBack20 ? -SeekSeconds : SeekSeconds;
            var target = MediaTimeline.PositionSeconds(s, _time.GetUtcNow()) + delta;
            var dur = s.Duration.TotalSeconds;
            if (dur > 0 && target > dur) target = dur;
            if (target < 0) target = 0;
            var ts = TimeSpan.FromSeconds(target);
            PendingCommand = Run(() => _backend.TrySeekAsync(appId, ts, CancellationToken.None), action);
        }
        else
        {
            PendingCommand = Run(() => _backend.TryControlAsync(appId, action, CancellationToken.None), action);
        }
        return null;
    }

    private Task Run(Func<Task<bool>> f, MediaAction a) => Task.Run(async () =>
    {
        try { if (!await f()) _log.Warn($"Медиа: команда {a} не принята программой"); }
        catch (Exception e) { _log.Warn($"Медиа: команда {a}: {e.Message}"); }
    });

    public static bool TryParseAction(string name, out MediaAction action)
    {
        switch (name)
        {
            case "media_prev": action = MediaAction.Prev; return true;
            case "media_playpause": action = MediaAction.PlayPause; return true;
            case "media_next": action = MediaAction.Next; return true;
            case "media_seek_fwd20": action = MediaAction.SeekForward20; return true;
            case "media_seek_back20": action = MediaAction.SeekBack20; return true;
            default: action = default; return false;
        }
    }

    private static string HashOf(string cover) =>
        Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(cover)));

    private static string Clean(string? s, int max)
    {
        if (string.IsNullOrEmpty(s)) return "";
        var t = new string(s.Select(c => char.IsControl(c) ? ' ' : c).ToArray()).Trim();
        return t.Length > max ? t[..max] : t;
    }
}

public static class ImageMath
{
    /// <summary>Размер после уменьшения так, чтобы большая сторона не превышала max. Меньшие картинки не увеличиваются.</summary>
    public static (int W, int H) FitWithin(int width, int height, int max)
    {
        if (width <= 0 || height <= 0 || max <= 0) return (1, 1);
        var big = Math.Max(width, height);
        if (big <= max) return (width, height);
        var k = (double)max / big;
        return (Math.Max(1, (int)Math.Round(width * k)), Math.Max(1, (int)Math.Round(height * k)));
    }
}
