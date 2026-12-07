using System.Drawing.Drawing2D;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win.UI;

/// <summary>Значок у часов и его меню.</summary>
internal sealed class TrayApp : ApplicationContext
{
    private readonly AgentHost _host;
    private readonly IAgentLog _log;
    private readonly NotifyIcon _icon;
    private readonly SynchronizationContext _ui;
    private readonly UpdateManager _updates;
    private bool _installing;
    private bool _balloonIsUpdate;
    private PinForm? _pinForm;
    private TilesForm? _tilesForm;

    public TrayApp(AgentHost host, IAgentLog log, UpdateManager updates)
    {
        _host = host; _log = log; _updates = updates;
        _ui = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();

        var menu = new ContextMenuStrip();
        menu.Opening += (_, _) => Rebuild(menu);
        _icon = new NotifyIcon
        {
            Icon = MakeIcon(),
            Text = "ПК-панель",
            ContextMenuStrip = menu,
            Visible = true,
        };
        _icon.DoubleClick += (_, _) => ShowTiles();
        _icon.BalloonTipClicked += (_, _) => { if (_balloonIsUpdate && _updates.Pending is { } o) ConfirmUpdate(o); };
        _icon.BalloonTipClosed += (_, _) => _balloonIsUpdate = false;
        _updates.Available += o => Post(() =>
        {
            if (_host.Settings.AutoUpdate) { StartInstall(o, auto: true); return; }
            _balloonIsUpdate = true;
            _icon.ShowBalloonTip(10000, "ПК-панель", $"Доступно обновление {o.Version}. Нажмите, чтобы установить.", ToolTipIcon.Info);
        });
        Rebuild(menu);
        // Только что обновились: сообщаем один раз.
        if (_updates.TakeInstalledNotice() is { } done) Notify($"Агент обновлён до {done}");
    }

    public void Post(Action a) => _ui.Post(_ => a(), null);

    public void Notify(string text)
    {
        _balloonIsUpdate = false;
        _icon.ShowBalloonTip(5000, "ПК-панель", text, ToolTipIcon.Info);
    }

    private void Rebuild(ContextMenuStrip menu)
    {
        menu.Items.Clear();
        var head = new ToolStripMenuItem($"ПК-панель · порт {_host.Settings.Port}") { Enabled = false };
        menu.Items.Add(head);
        menu.Items.Add(new ToolStripSeparator());
        if (_updates.Pending is { } upd)
            menu.Items.Add($"Доступно обновление {upd.Version} — установить…", null, (_, _) => ConfirmUpdate(upd));
        menu.Items.Add("Проверить обновления", null, (_, _) => CheckNow());
        menu.Items.Add("Показать PIN для нового телефона", null, (_, _) => ShowPin());
        menu.Items.Add("Настройки плиток…", null, (_, _) => ShowTiles());

        var phones = new ToolStripMenuItem("Телефоны");
        var connected = _host.Connected();
        var devices = _host.Context.Devices.List();
        if (devices.Count == 0) phones.DropDownItems.Add(new ToolStripMenuItem("Нет подключённых телефонов") { Enabled = false });
        foreach (var d in devices)
        {
            var on = connected.Any(c => c.DeviceId == d.Id);
            var item = new ToolStripMenuItem($"{d.Name}{(on ? " — на связи" : "")}");
            item.DropDownItems.Add("Отозвать", null, (_, _) => Revoke(d));
            phones.DropDownItems.Add(item);
        }
        if (devices.Count > 0)
        {
            phones.DropDownItems.Add(new ToolStripSeparator());
            phones.DropDownItems.Add("Отозвать все телефоны", null, (_, _) => RevokeAll());
        }
        menu.Items.Add(phones);

        menu.Items.Add("Открыть папку с журналами", null, (_, _) =>
        {
            try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"), $"\"{AppPaths.Dir}\"") { UseShellExecute = true }); }
            catch (Exception e) { _log.Warn("Не удалось открыть папку: " + e.Message); }
        });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Выход", null, (_, _) => ExitApp());
    }

    private void CheckNow()
    {
        Notify("Проверяю обновления…");
        _ = Task.Run(async () =>
        {
            UpdateOffer? offer = null; var failed = false;
            try { offer = await _updates.CheckAsync(CancellationToken.None); }
            catch (Exception e) { failed = true; _log.Warn("Проверка обновлений: " + e.GetType().Name); }
            Post(() =>
            {
                if (failed) { Notify("Не удалось проверить обновления."); return; }
                if (offer is null) { Notify($"Установлена последняя версия ({_updates.CurrentVersion})."); return; }
                _updates.SetPending(offer);
                if (_host.Settings.AutoUpdate) StartInstall(offer, auto: true);
                else ConfirmUpdate(offer);
            });
        });
    }

    /// <summary>Подтверждение в трее (только при выключенном автообновлении), затем скачивание и тихая установка.</summary>
    private void ConfirmUpdate(UpdateOffer offer)
    {
        if (_installing) return;
        if (MessageBox.Show($"Доступно обновление {offer.Version} (сейчас {_updates.CurrentVersion}).\nИсточник: github.com/{UpdateManager.Repo}\nТег: {offer.Tag}\n\nУстановщик запустится с правами администратора. Установить?\nАгент ненадолго перезапустится.", "ПК-панель",
                MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
        StartInstall(offer, auto: false);
    }

    /// <summary>Скачать, сверить SHA-256 и запустить установщик. Он сам закроет агента (--quit) и запустит новую версию.</summary>
    private void StartInstall(UpdateOffer offer, bool auto)
    {
        if (_installing) return;
        _installing = true;
        if (!auto) Notify("Скачиваю обновление…");
        _log.Info($"Установка обновления {offer.Version}{(auto ? " (автоматически)" : "")}");
        _ = Task.Run(async () =>
        {
            var ok = false;
            try { ok = await _updates.InstallAsync(offer, CancellationToken.None); }
            catch (Exception e) { _log.Warn("Обновление не установлено: " + e.Message); FileLog.Crash("update-install", e); }
            Post(() =>
            {
                _installing = false;
                if (ok) return;
                _updates.ForgetPending(); // следующая часовая проверка попробует снова
                if (!auto) Notify("Обновление не удалось. Подробности в agent.log.");
            });
        });
    }

    private void ShowPin()
    {
        if (_pinForm is { IsDisposed: false }) { _pinForm.Activate(); return; }
        _pinForm = new PinForm(_host);
        _pinForm.FormClosed += (_, _) => _pinForm = null;
        _pinForm.Show();
    }

    private void ShowTiles()
    {
        if (_tilesForm is { IsDisposed: false }) { _tilesForm.Activate(); return; }
        _tilesForm = new TilesForm(_host);
        _tilesForm.FormClosed += (_, _) => _tilesForm = null;
        _tilesForm.Show();
    }

    private void Revoke(DeviceInfo d)
    {
        if (MessageBox.Show($"Отозвать телефон «{d.Name}»? Ему придётся подключаться заново по PIN.", "ПК-панель",
                MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
        _host.Context.Devices.Revoke(d.Id);
        _log.Info($"Телефон «{d.Name}» отозван из меню");
    }

    private void RevokeAll()
    {
        if (MessageBox.Show("Отозвать все телефоны? Им придётся подключаться заново по PIN.", "ПК-панель",
                MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
        _host.Context.Devices.RevokeAll();
        _log.Info("Все телефоны отозваны из меню");
    }

    public void ExitApp()
    {
        _icon.Visible = false;
        _icon.Dispose();
        _pinForm?.Close();
        _tilesForm?.Close();
        ExitThread();
    }

    /// <summary>Значок рисуется кодом, файлов иконки не нужно.</summary>
    private static Icon MakeIcon()
    {
        using var bmp = new Bitmap(32, 32);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Color.Transparent);
            using var bg = new SolidBrush(Color.FromArgb(0x1C, 0x1E, 0x20));
            using var path = new GraphicsPath();
            path.AddArc(0, 0, 10, 10, 180, 90); path.AddArc(21, 0, 10, 10, 270, 90);
            path.AddArc(21, 21, 10, 10, 0, 90); path.AddArc(0, 21, 10, 10, 90, 90);
            path.CloseFigure();
            g.FillPath(bg, path);
            var colors = new[] { Color.FromArgb(0x6F, 0xA8, 0xDC), Color.FromArgb(0xE0, 0xBF, 0x5F), Color.FromArgb(0x7F, 0xC8, 0xA6), Color.FromArgb(0xD9, 0x93, 0x7A) };
            for (var i = 0; i < 4; i++)
            {
                using var b = new SolidBrush(colors[i]);
                g.FillRectangle(b, 5 + (i % 2) * 11, 5 + (i / 2) * 11, 9, 9);
            }
        }
        var h = bmp.GetHicon();
        using var tmp = Icon.FromHandle(h);
        var icon = (Icon)tmp.Clone();
        Native.NativeMethodsIcon.DestroyIcon(h);
        return icon;
    }
}
