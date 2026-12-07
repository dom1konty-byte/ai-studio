using System.Drawing;
using PkPanel.Agent.Core;
using Windows.Media.Control;
using Manager = Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager;
using Session = Windows.Media.Control.GlobalSystemMediaTransportControlsSession;

namespace PkPanel.Agent.Win;

/// <summary>«Что играет»: системные медиа-сессии Windows (Spotify, браузеры, Яндекс Музыка и любые программы с SMTC).</summary>
internal sealed class WinMediaBackend : IMediaBackend
{
    private const int CoverMax = 256;
    private const long MaxThumbBytes = 8 * 1024 * 1024;
    /// <summary>Любой вызов WinRT медиа ограничен 3 секундами: зависшая программа не должна вешать «Что играет».</summary>
    private static readonly TimeSpan CallTimeout = TimeSpan.FromSeconds(3);

    private static Task<T> Limited<T>(Windows.Foundation.IAsyncOperation<T> op, CancellationToken ct) =>
        op.AsTask(ct).WaitAsync(CallTimeout, ct);

    private readonly IAgentLog _log;
    private Manager? _mgr;
    private readonly SemaphoreSlim _init = new(1, 1);

    public event Action? Changed;

    public WinMediaBackend(IAgentLog log) => _log = log;

    private async Task<Manager?> GetManagerAsync()
    {
        if (_mgr is not null) return _mgr;
        await _init.WaitAsync();
        try
        {
            if (_mgr is not null) return _mgr;
            var m = await Manager.RequestAsync().AsTask().WaitAsync(TimeSpan.FromSeconds(10));
            m.SessionsChanged += (_, _) => Changed?.Invoke();
            m.CurrentSessionChanged += (_, _) => Changed?.Invoke();
            _mgr = m;
            return m;
        }
        catch (Exception e)
        {
            _log.Warn("Медиа-менеджер Windows недоступен: " + e.Message);
            return null;
        }
        finally { _init.Release(); }
    }

    public async Task<IReadOnlyList<MediaSessionSnapshot>> ReadSessionsAsync(CancellationToken ct)
    {
        var mgr = await GetManagerAsync();
        if (mgr is null) return Array.Empty<MediaSessionSnapshot>();
        var current = mgr.GetCurrentSession()?.SourceAppUserModelId;
        var list = new List<MediaSessionSnapshot>();
        foreach (var s in mgr.GetSessions())
        {
            ct.ThrowIfCancellationRequested();
            try
            {
                var pb = s.GetPlaybackInfo();
                var tl = s.GetTimelineProperties();
                var props = await Limited(s.TryGetMediaPropertiesAsync(), ct);
                var c = pb.Controls;
                var start = tl.StartTime;
                var dur = tl.EndTime - start;
                if (dur < TimeSpan.Zero) dur = TimeSpan.Zero;
                var pos = tl.Position - start;
                if (pos < TimeSpan.Zero) pos = TimeSpan.Zero;
                var upd = tl.LastUpdatedTime;
                var artist = string.IsNullOrWhiteSpace(props.Artist) ? props.AlbumArtist : props.Artist;
                list.Add(new MediaSessionSnapshot(
                    s.SourceAppUserModelId, props.Title, artist, Map(pb.PlaybackStatus),
                    pos, dur, upd.Year >= 2000 ? upd : null, pb.PlaybackRate ?? 1.0,
                    c.IsPlayPauseToggleEnabled, c.IsPlayEnabled, c.IsPauseEnabled, c.IsNextEnabled, c.IsPreviousEnabled,
                    c.IsPlaybackPositionEnabled, s.SourceAppUserModelId == current));
            }
            catch (OperationCanceledException) { throw; }
            catch (Exception e) { _log.Warn($"Медиа-сессия {LogText.Escape(s.SourceAppUserModelId)}: {LogText.Escape(e.Message)}"); }
        }
        return list;
    }

    private static MediaStatus Map(GlobalSystemMediaTransportControlsSessionPlaybackStatus s) => s switch
    {
        GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing => MediaStatus.Playing,
        GlobalSystemMediaTransportControlsSessionPlaybackStatus.Paused => MediaStatus.Paused,
        GlobalSystemMediaTransportControlsSessionPlaybackStatus.Stopped => MediaStatus.Stopped,
        GlobalSystemMediaTransportControlsSessionPlaybackStatus.Changing => MediaStatus.Changing,
        GlobalSystemMediaTransportControlsSessionPlaybackStatus.Opened => MediaStatus.Opened,
        _ => MediaStatus.Closed,
    };

    private async Task<Session?> FindAsync(string appId)
    {
        var mgr = await GetManagerAsync();
        return mgr?.GetSessions().FirstOrDefault(s => s.SourceAppUserModelId == appId);
    }

    public async Task<string?> GetCoverPngAsync(string appId, CancellationToken ct)
    {
        var s = await FindAsync(appId);
        if (s is null) return null;
        var props = await Limited(s.TryGetMediaPropertiesAsync(), ct);
        if (props.Thumbnail is null) return null;
        using var rs = await Limited(props.Thumbnail.OpenReadAsync(), ct);
        if (rs.Size == 0 || rs.Size > MaxThumbBytes) return null;
        using var input = rs.AsStreamForRead();
        using var ms = new MemoryStream();
        await input.CopyToAsync(ms, ct).WaitAsync(CallTimeout, ct);
        ms.Position = 0;
        using var img = Image.FromStream(ms);
        return IconHelper.ToPngFit(img, CoverMax);
    }

    public async Task<bool> TryControlAsync(string appId, MediaAction action, CancellationToken ct)
    {
        var s = await FindAsync(appId);
        if (s is null) return false;
        try
        {
        return action switch
        {
            MediaAction.Prev => await Limited(s.TrySkipPreviousAsync(), ct),
            MediaAction.PlayPause => await Limited(s.TryTogglePlayPauseAsync(), ct),
            MediaAction.Next => await Limited(s.TrySkipNextAsync(), ct),
            _ => false,
        };
        }
        catch (TimeoutException) { _log.Warn("Медиа: команда не выполнена за 3 с"); return false; }
    }

    public async Task<bool> TrySeekAsync(string appId, TimeSpan position, CancellationToken ct)
    {
        var s = await FindAsync(appId);
        if (s is null) return false;
        // Позиция относительно начала дорожки; в системный вызов — абсолютная (StartTime + позиция), в тиках по 100 нс.
        var abs = s.GetTimelineProperties().StartTime + position;
        try { return await Limited(s.TryChangePlaybackPositionAsync(abs.Ticks), ct); }
        catch (TimeoutException) { _log.Warn("Медиа: перемотка не выполнена за 3 с"); return false; }
    }
}
