using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win.UI;

/// <summary>Окно настроек плиток (~720×480): список с перестановкой, предпросмотр, вкладка «Общее».</summary>
internal sealed class TilesForm : Form
{
    private static readonly Dictionary<string, Color> KindColors = new()
    {
        [TileKinds.Steam] = Color.FromArgb(0x6F, 0xA8, 0xDC),
        [TileKinds.App] = Color.FromArgb(0xE0, 0xBF, 0x5F),
        [TileKinds.Url] = Color.FromArgb(0x7F, 0xC8, 0xA6),
        [TileKinds.Folder] = Color.FromArgb(0xD9, 0x93, 0x7A),
        [TileKinds.Store] = Color.FromArgb(0xE0, 0xBF, 0x5F),
    };
    private static readonly Dictionary<string, string> KindNames = new()
    {
        [TileKinds.Steam] = "Игра Steam", [TileKinds.App] = "Программа", [TileKinds.Url] = "Сайт", [TileKinds.Folder] = "Папка", [TileKinds.Store] = "Приложение Магазина",
    };

    private readonly AgentHost _host;
    private readonly List<Tile> _tiles;
    private readonly ListBox _list = new() { Dock = DockStyle.Fill, IntegralHeight = false, AllowDrop = true };
    private readonly Panel _preview = new() { Size = new Size(170, 130), BackColor = Color.FromArgb(0x1C, 0x1E, 0x20) };
    private int _dragIndex = -1;
    // Кеш для отрисовки: шрифты и значки создаются один раз (иначе GDI-объекты текут при каждой перерисовке).
    private Font? _smallFont, _previewFont;
    private readonly Dictionary<string, Image?> _icons = new();

    private Image? IconFor(string? png)
    {
        if (string.IsNullOrEmpty(png)) return null;
        if (!_icons.TryGetValue(png, out var img)) _icons[png] = img = IconHelper.Decode(png);
        return img;
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _smallFont?.Dispose(); _previewFont?.Dispose();
            foreach (var i in _icons.Values) i?.Dispose();
            _icons.Clear();
        }
        base.Dispose(disposing);
    }

    public TilesForm(AgentHost host)
    {
        _host = host;
        _tiles = host.Context.Tiles.Tiles.ToList();
        Text = "ПК-панель: плитки";
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(720, 480);
        MinimumSize = new Size(640, 420);
        Font = new Font("Segoe UI", 9.5f);

        var tabs = new TabControl { Dock = DockStyle.Fill };
        var tabTiles = new TabPage("Плитки");
        var tabGeneral = new TabPage("Общее");
        var tabClaude = new TabPage("Claude");
        tabs.TabPages.Add(tabTiles); tabs.TabPages.Add(tabGeneral); tabs.TabPages.Add(tabClaude);

        // --- плитки ---
        var split = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 1, Padding = new Padding(8) };
        split.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 60));
        split.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 40));

        var left = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 2 };
        left.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        left.RowStyles.Add(new RowStyle(SizeType.Absolute, 40));
        left.Controls.Add(_list, 0, 0);

        var buttons = new FlowLayoutPanel { Dock = DockStyle.Fill, FlowDirection = FlowDirection.LeftToRight };
        Button B(string text, Action a, int w = 84) { var b = new Button { Text = text, Width = w, Height = 30 }; b.Click += (_, _) => a(); return b; }
        buttons.Controls.AddRange(new Control[]
        {
            B("Добавить", Add), B("Изменить", Edit), B("Удалить", Remove), B("▲", () => MoveSelected(-1), 36), B("▼", () => MoveSelected(1), 36),
        });
        left.Controls.Add(buttons, 0, 1);

        var right = new Panel { Dock = DockStyle.Fill, Padding = new Padding(12, 0, 0, 0) };
        _preview.Location = new Point(16, 8);
        _preview.Paint += PaintPreview;
        var help = new Label
        {
            Text = "Так плитка выглядит на телефоне.\nПорядок в списке — порядок на телефоне. Меняйте кнопками ▲ ▼ или перетаскиванием.\nПосле «Сохранить» телефон обновится сразу.",
            Location = new Point(16, 150), Size = new Size(230, 120),
        };
        right.Controls.AddRange(new Control[] { _preview, help });

        split.Controls.Add(left, 0, 0);
        split.Controls.Add(right, 1, 0);
        tabTiles.Controls.Add(split);

        _list.DrawMode = DrawMode.OwnerDrawFixed;
        _list.ItemHeight = 36;
        _list.DrawItem += DrawItem;
        _list.SelectedIndexChanged += (_, _) => _preview.Invalidate();
        _list.DoubleClick += (_, _) => Edit();
        _list.MouseDown += (_, e) => _dragIndex = _list.IndexFromPoint(e.Location);
        _list.MouseMove += (_, e) =>
        {
            if (e.Button == MouseButtons.Left && _dragIndex >= 0 && _list.IndexFromPoint(e.Location) != _dragIndex)
                _list.DoDragDrop(_dragIndex, DragDropEffects.Move);
        };
        _list.DragOver += (_, e) => e.Effect = DragDropEffects.Move;
        _list.DragDrop += (_, e) =>
        {
            var to = _list.IndexFromPoint(_list.PointToClient(new Point(e.X, e.Y)));
            if (_dragIndex < 0 || _dragIndex >= _tiles.Count) return;
            if (to < 0) to = _tiles.Count - 1;
            var t = _tiles[_dragIndex]; _tiles.RemoveAt(_dragIndex); _tiles.Insert(to, t);
            _dragIndex = -1;
            Reload(to);
        };

        // --- общее ---
        var general = new Label
        {
            Location = new Point(16, 16), Size = new Size(640, 260),
            Text = $"Порт: {host.Settings.Port}\n" +
                   $"Имя ПК: {host.Settings.Name}\n" +
                   $"Отпечаток сертификата (SHA-256):\n{CertificateStore.Pretty(host.CertFingerprint)}\n\n" +
                   "Только домашняя сеть: агент принимает соединения лишь из подсетей активных сетевых подключений этого ПК (частные адреса) и с самого ПК.\n" +
                   "Автозапуск с Windows настраивает установщик (задача планировщика «PkPanelAgent»).\n" +
                   "Журналы: " + AppPaths.Dir,
        };
        var pinBtn = new Button { Text = "Показать PIN для нового телефона", Location = new Point(16, 290), Size = new Size(260, 32) };
        pinBtn.Click += (_, _) => { using var f = new PinForm(host); f.ShowDialog(this); };
        var auto = new CheckBox
        {
            Text = "Ставить обновления агента автоматически (тихо, без вопроса)", Location = new Point(16, 334), Size = new Size(560, 24),
            Checked = host.Settings.AutoUpdate,
        };
        auto.CheckedChanged += (_, _) =>
        {
            host.Settings.AutoUpdate = auto.Checked;
            try { host.Settings.Save(); }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { MessageBox.Show(this, "Не удалось записать настройки: " + e.Message, Text); }
        };
        tabGeneral.Controls.AddRange(new Control[] { general, pinBtn, auto });

        // --- Claude: аккаунты ---
        var accHelp = new Label
        {
            Text = "Аккаунты Claude Code: по ним показываются сессии и лимиты.\nВторой аккаунт: запускайте Claude Code с переменной CLAUDE_CONFIG_DIR=<папка> и войдите там.",
            Dock = DockStyle.Bottom, Height = 44, ForeColor = Color.Gray, Font = new Font("Segoe UI", 8.5f), Padding = new Padding(8, 0, 8, 0),
        };
        var accButtons = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 40, Padding = new Padding(4) };
        Button AB(string text, Action a) { var b = new Button { Text = text, Width = 110, Height = 30 }; b.Click += (_, _) => a(); return b; }
        accButtons.Controls.Add(AB("Добавить…", AddAccount));
        accButtons.Controls.Add(AB("Удалить", RemoveAccount));
        _accounts.Dock = DockStyle.Fill;
        tabClaude.Controls.Add(_accounts);
        tabClaude.Controls.Add(accButtons);
        tabClaude.Controls.Add(accHelp);
        ReloadAccounts();

        // --- низ ---
        var bottom = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 46, FlowDirection = FlowDirection.RightToLeft, Padding = new Padding(8) };
        var close = new Button { Text = "Закрыть", Width = 96, Height = 30, DialogResult = DialogResult.Cancel };
        var save = new Button { Text = "Сохранить", Width = 110, Height = 30 };
        save.Click += (_, _) => Save();
        bottom.Controls.Add(close); bottom.Controls.Add(save);
        CancelButton = close;

        Controls.Add(tabs);
        Controls.Add(bottom);
        Reload(0);
    }

    private readonly ListBox _accounts = new() { IntegralHeight = false };

    private void ReloadAccounts()
    {
        _accounts.Items.Clear();
        foreach (var a in _host.Settings.Accounts) _accounts.Items.Add($"{a.Name} — {a.ResolvedDir()}");
    }

    private void SaveAccounts(IEnumerable<ClaudeAccount> list)
    {
        try { _host.Settings.SetAccounts(list); _host.Settings.Save(); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            MessageBox.Show(this, "Не удалось записать настройки: " + e.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        ReloadAccounts();
    }

    private void AddAccount()
    {
        var cur = _host.Settings.Accounts.ToList();
        if (cur.Count >= ClaudeAccount.MaxAccounts) { MessageBox.Show(this, $"Не больше {ClaudeAccount.MaxAccounts} аккаунтов.", Text); return; }
        using var f = new AccountForm();
        if (f.ShowDialog(this) != DialogResult.OK || f.Result is null) return;
        if (cur.Any(a => a.Name.Equals(f.Result.Name, StringComparison.OrdinalIgnoreCase))) { MessageBox.Show(this, "Аккаунт с таким именем уже есть.", Text); return; }
        cur.Add(f.Result);
        SaveAccounts(cur);
    }

    private void RemoveAccount()
    {
        var i = _accounts.SelectedIndex;
        var cur = _host.Settings.Accounts.ToList();
        if (i < 0 || i >= cur.Count) return;
        if (MessageBox.Show(this, $"Убрать аккаунт «{cur[i].Name}» из списка? Файлы Claude Code не удаляются.", Text, MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
        cur.RemoveAt(i);
        SaveAccounts(cur); // пустой список → снова один «Основной»
    }

    private void Reload(int select)
    {
        _list.BeginUpdate();
        _list.Items.Clear();
        foreach (var t in _tiles) _list.Items.Add(t.Name);
        _list.EndUpdate();
        if (_tiles.Count > 0) _list.SelectedIndex = Math.Clamp(select, 0, _tiles.Count - 1);
        _preview.Invalidate();
    }

    private Tile? Selected => _list.SelectedIndex >= 0 && _list.SelectedIndex < _tiles.Count ? _tiles[_list.SelectedIndex] : null;

    private void Add()
    {
        using var f = new AddTileForm();
        if (f.ShowDialog(this) != DialogResult.OK || f.Result is null) return;
        _tiles.Add(f.Result);
        Reload(_tiles.Count - 1);
    }

    private void Edit()
    {
        var i = _list.SelectedIndex;
        if (Selected is null) return;
        using var f = new TileEditForm(Selected);
        if (f.ShowDialog(this) != DialogResult.OK) return;
        _tiles[i] = f.Result;
        Reload(i);
    }

    private void Remove()
    {
        var i = _list.SelectedIndex;
        if (Selected is null) return;
        if (MessageBox.Show(this, $"Удалить плитку «{Selected.Name}»?", Text, MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
        _tiles.RemoveAt(i);
        Reload(i);
    }

    private void MoveSelected(int delta)
    {
        var i = _list.SelectedIndex; var j = i + delta;
        if (i < 0 || j < 0 || j >= _tiles.Count) return;
        (_tiles[i], _tiles[j]) = (_tiles[j], _tiles[i]);
        Reload(j);
    }

    private void Save()
    {
        try
        {
            _host.Context.Tiles.Replace(_tiles);
            MessageBox.Show(this, "Сохранено. Телефон обновится сразу.", Text, MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
        catch (ArgumentException e)
        {
            MessageBox.Show(this, "Не удалось сохранить: " + e.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        catch (IOException e)
        {
            MessageBox.Show(this, "Не удалось записать файл: " + e.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }

    private void DrawItem(object? sender, DrawItemEventArgs e)
    {
        e.DrawBackground();
        if (e.Index < 0 || e.Index >= _tiles.Count) return;
        var t = _tiles[e.Index];
        using var stripe = new SolidBrush(KindColors.GetValueOrDefault(t.Kind, Color.Gray));
        e.Graphics.FillRectangle(stripe, e.Bounds.X + 2, e.Bounds.Y + 4, 4, e.Bounds.Height - 8);
        var icon = IconFor(t.IconPng);
        if (icon is not null) e.Graphics.DrawImage(icon, e.Bounds.X + 12, e.Bounds.Y + 4, 28, 28);
        using var fg = new SolidBrush(e.ForeColor);
        e.Graphics.DrawString(t.Name, e.Font ?? Font, fg, e.Bounds.X + 48, e.Bounds.Y + 3);
        using var dim = new SolidBrush(Color.Gray);
        e.Graphics.DrawString(KindNames.GetValueOrDefault(t.Kind, t.Kind), _smallFont ??= new Font(Font.FontFamily, 8f), dim, e.Bounds.X + 48, e.Bounds.Y + 20);
        e.DrawFocusRectangle();
    }

    private void PaintPreview(object? sender, PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        var t = Selected;
        if (t is null)
        {
            using var dim = new SolidBrush(Color.Gray);
            g.DrawString("Плиток нет", Font, dim, 40, 55);
            return;
        }
        var color = KindColors.GetValueOrDefault(t.Kind, Color.Gray);
        using (var stripe = new SolidBrush(color)) g.FillRectangle(stripe, 0, 0, 4, _preview.Height);
        var icon = IconFor(t.IconPng);
        if (icon is not null) g.DrawImage(icon, (_preview.Width - 64) / 2, 18, 64, 64);
        using var text = new SolidBrush(Color.FromArgb(0xE8, 0xE6, 0xE1));
        using var fmt = new StringFormat { Alignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter };
        g.DrawString(t.Name, _previewFont ??= new Font(Font.FontFamily, 10f), text, new RectangleF(8, 92, _preview.Width - 16, 32), fmt);
    }
}
