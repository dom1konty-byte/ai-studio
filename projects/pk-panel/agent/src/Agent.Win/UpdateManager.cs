using System.Diagnostics;
using System.Net;
using System.Net.Http.Headers;
using System.Security.AccessControl;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Text.Json;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

/// <summary>
/// Автообновление: раз в час смотрит релизы репозитория (тег pk-panel-agent-vX.Y.Z, asset setup.exe + .sha256),
/// сообщает трею. Скачивает и запускает установщик (/VERYSILENT) сам (autoUpdate=true, по умолчанию) или после подтверждения в трее.
/// Скачивание: только HTTPS с github.com / objects.githubusercontent.com / release-assets.githubusercontent.com, редиректы проверяются вручную,
/// файл кладётся в %ProgramData%\PkPanel\updates (запись только у администраторов) и сверяется с SHA-256 из релиза.
/// </summary>
internal sealed class UpdateManager
{
    private const long MaxInstallerBytes = 300L * 1024 * 1024;
    private const int MaxHops = 5;

    private readonly IAgentLog _log;
    private readonly Version _current;
    private readonly HttpClient _http;
    private readonly SemaphoreSlim _busy = new(1, 1);

    public UpdateManager(IAgentLog log, string currentVersion)
    {
        _log = log;
        _current = AgentUpdates.ParseVersion(currentVersion) ?? new Version(1, 0, 0);
        var handler = new SocketsHttpHandler { AllowAutoRedirect = false, ConnectTimeout = TimeSpan.FromSeconds(15) };
        _http = new HttpClient(handler) { Timeout = TimeSpan.FromMinutes(10) };
        _http.DefaultRequestHeaders.UserAgent.Add(new ProductInfoHeaderValue("PkPanelAgent", currentVersion));
    }

    /// <summary>Найдено обновление (вызывается из фонового потока).</summary>
    public event Action<UpdateOffer>? Available;

    public UpdateOffer? Pending { get; private set; }

    /// <summary>Репозиторий обновлений (константа, не настройка).</summary>
    public static string Repo => AgentUpdates.Repo;
    public Version CurrentVersion => _current;

    private static string StatePath => AppPaths.UpdateState;
    private static string UpdatesDir => AppPaths.UpdatesDir;

    /// <summary>Через минуту после старта и дальше раз в час.</summary>
    public async Task RunAsync(CancellationToken ct)
    {
        try
        {
            // Найденное ранее обновление не теряем при перезапуске агента.
            var stored = LoadState().ValidOffer(_current);
            if (stored is not null) { Pending = stored; Available?.Invoke(stored); }
            await Task.Delay(TimeSpan.FromMinutes(1), ct);
            using var timer = new PeriodicTimer(TimeSpan.FromHours(1));
            do
            {
                try { await CheckIfDueAsync(ct); }
                catch (OperationCanceledException) { throw; }
                catch (Exception e) { FileLog.Crash("update-check", e); }
            } while (await timer.WaitForNextTickAsync(ct));
        }
        catch (OperationCanceledException) { }
    }

    private async Task CheckIfDueAsync(CancellationToken ct)
    {
        var last = LoadState().LastCheck;
        if (!AgentUpdates.IsDue(last, DateTimeOffset.UtcNow)) return;
        var offer = await CheckAsync(ct);
        if (offer is not null && Pending?.Version != offer.Version)
        {
            Pending = offer;
            Available?.Invoke(offer);
        }
    }

    /// <summary>Один запрос к GitHub. Время проверки запоминается, только если ответ получен.</summary>
    public async Task<UpdateOffer?> CheckAsync(CancellationToken ct)
    {
        var repo = Repo;
        var url = new Uri($"https://api.github.com/repos/{repo}/releases?per_page=100");
        using var req = new HttpRequestMessage(HttpMethod.Get, url);
        req.Headers.Accept.ParseAdd("application/vnd.github+json");
        using var res = await _http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
        if (!res.IsSuccessStatusCode)
        {
            _log.Warn($"Проверка обновлений: GitHub ответил {(int)res.StatusCode}");
            return null;
        }
        var text = await ReadLimitedStringAsync(res, 2 * 1024 * 1024, ct);
        var offer = AgentUpdates.PickLatest(text, _current, repo);
        var st = LoadState();
        st.LastCheck = DateTimeOffset.UtcNow; st.Offer = UpdateState.From(offer);
        SaveState(st);
        _log.Info(offer is null ? "Обновлений нет" : $"Доступно обновление {offer.Version}");
        return offer;
    }

    /// <summary>Забыть найденное обновление: следующая проверка предложит его снова (повтор после неудачной установки).</summary>
    public void ForgetPending() => Pending = null;
    public void SetPending(UpdateOffer o) => Pending = o;

    /// <summary>Версия, до которой агент только что обновился (установщик запускали мы). Один раз: запись сбрасывается.</summary>
    public string? TakeInstalledNotice()
    {
        var st = LoadState();
        if (string.IsNullOrEmpty(st.Installing)) return null;
        var v = AgentUpdates.ParseVersion(st.Installing);
        st.Installing = null;
        SaveState(st);
        return v is not null && v == _current ? _current.ToString() : null;
    }

    /// <summary>Скачать, сверить SHA-256 и запустить установщик. true — установщик запущен.</summary>
    public async Task<bool> InstallAsync(UpdateOffer offer, CancellationToken ct)
    {
        if (!await _busy.WaitAsync(0, ct)) return false;
        try
        {
            var repo = Repo;
            if (!AgentUpdates.IsExpectedAssetUrl(offer.InstallerUrl, repo) || !AgentUpdates.IsExpectedAssetUrl(offer.ShaUrl, repo))
            {
                _log.Warn("Обновление отклонено: адрес не из репозитория");
                return false;
            }

            var shaText = Encoding.UTF8.GetString(await DownloadAsync(offer.ShaUrl, 4096, ct));
            var expected = AgentUpdates.ParseSha256(shaText);
            if (expected is null) { _log.Warn("Обновление отклонено: нет SHA-256 в релизе"); return false; }

            var dir = PrepareDir();
            var file = Path.Combine(dir, $"setup-{offer.Version}-{Guid.NewGuid():N}.exe");
            try
            {
                // 1. Скачиваем в новый файл (CreateNew: чужой файл не перезаписать).
                using (var fs = new FileStream(file, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                    await DownloadToAsync(offer.InstallerUrl, fs, MaxInstallerBytes, ct);

                // 2. Открываем только на чтение без права записи/удаления другим и проверяем хеш уже на этом дескрипторе.
                using var rd = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read);
                var actual = Convert.ToHexString(await SHA256.HashDataAsync(rd, ct)).ToLowerInvariant();
                if (actual != expected) { _log.Warn("Обновление отклонено: SHA-256 не совпал"); return false; }

                // 3. Запускаем, пока файл удерживается открытым.
                var st = LoadState();
                st.Installing = offer.Version.ToString();
                SaveState(st);
                var psi = new ProcessStartInfo(file) { UseShellExecute = false };
                psi.ArgumentList.Add("/VERYSILENT");
                psi.ArgumentList.Add("/SUPPRESSMSGBOXES");
                psi.ArgumentList.Add("/NORESTART");
                Process.Start(psi);
                _log.Info($"Запущен установщик {offer.Version}");
                return true;
            }
            catch
            {
                try { File.Delete(file); } catch { }
                throw;
            }
        }
        finally { _busy.Release(); }
    }

    private async Task<byte[]> DownloadAsync(Uri url, int max, CancellationToken ct)
    {
        using var ms = new MemoryStream();
        await DownloadToAsync(url, ms, max, ct);
        return ms.ToArray();
    }

    private async Task DownloadToAsync(Uri url, Stream dest, long max, CancellationToken ct)
    {
        var current = url;
        for (var hop = 0; hop <= MaxHops; hop++)
        {
            if (!AgentUpdates.IsAllowedHost(current)) throw new InvalidOperationException("Адрес вне белого списка: " + current.Host);
            using var req = new HttpRequestMessage(HttpMethod.Get, current);
            using var res = await _http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
            if (res.StatusCode is HttpStatusCode.MovedPermanently or HttpStatusCode.Found or HttpStatusCode.SeeOther
                or HttpStatusCode.TemporaryRedirect or HttpStatusCode.PermanentRedirect)
            {
                var loc = res.Headers.Location;
                if (loc is null) throw new InvalidOperationException("Редирект без адреса");
                current = loc.IsAbsoluteUri ? loc : new Uri(current, loc);
                continue;
            }
            res.EnsureSuccessStatusCode();
            if (res.Content.Headers.ContentLength is { } len && len > max) throw new InvalidOperationException("Файл слишком большой");
            await using var src = await res.Content.ReadAsStreamAsync(ct);
            var buf = new byte[81920];
            long total = 0;
            int n;
            while ((n = await src.ReadAsync(buf, ct)) > 0)
            {
                total += n;
                if (total > max) throw new InvalidOperationException("Файл слишком большой");
                await dest.WriteAsync(buf.AsMemory(0, n), ct);
            }
            return;
        }
        throw new InvalidOperationException("Слишком много перенаправлений");
    }

    private static async Task<string> ReadLimitedStringAsync(HttpResponseMessage res, int max, CancellationToken ct)
    {
        await using var s = await res.Content.ReadAsStreamAsync(ct);
        using var ms = new MemoryStream();
        var buf = new byte[16384];
        int n;
        while ((n = await s.ReadAsync(buf, ct)) > 0)
        {
            if (ms.Length + n > max) throw new InvalidOperationException("Ответ слишком большой");
            ms.Write(buf, 0, n);
        }
        return Encoding.UTF8.GetString(ms.ToArray());
    }

    /// <summary>Папка обновлений: наследование прав выключено, полный доступ только у SYSTEM и администраторов.</summary>
    private string PrepareDir()
    {
        var dir = UpdatesDir;
        var sec = new DirectorySecurity();
        sec.SetAccessRuleProtection(true, false);
        var flags = InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit;
        sec.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null), FileSystemRights.FullControl, flags, PropagationFlags.None, AccessControlType.Allow));
        sec.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null), FileSystemRights.FullControl, flags, PropagationFlags.None, AccessControlType.Allow));
        var di = new DirectoryInfo(dir);
        if (!di.Exists) di.Create(sec); else di.SetAccessControl(sec);
        // Старые установщики убираем.
        foreach (var f in di.EnumerateFiles("setup-*.exe"))
        {
            try { if (DateTime.UtcNow - f.LastWriteTimeUtc > TimeSpan.FromHours(1)) f.Delete(); } catch { }
        }
        return dir;
    }

    private static UpdateState LoadState()
    {
        try { return File.Exists(StatePath) ? JsonSerializer.Deserialize<UpdateState>(File.ReadAllText(StatePath)) ?? new UpdateState() : new UpdateState(); }
        catch (Exception e) when (e is JsonException or IOException) { return new UpdateState(); }
    }

    private static void SaveState(UpdateState s)
    {
        try { AppPaths.Ensure(); File.WriteAllText(StatePath, JsonSerializer.Serialize(s)); } catch { }
    }
}
