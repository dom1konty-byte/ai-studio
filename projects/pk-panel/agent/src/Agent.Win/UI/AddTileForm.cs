using PkPanel.Agent.Core;
using PkPanel.Agent.Win.Native;

namespace PkPanel.Agent.Win.UI;

/// <summary>
/// Окно «Добавить плитку»: выбор из списка (программы меню «Пуск», приложения Магазина, игры Steam), сайт, папка.
/// Пути и идентификаторы вручную не вводятся; .exe вручную — запасной вариант внизу.
/// </summary>
internal sealed class AddTileForm : Form
{
    private sealed record Item(string Text, Func<Tile> Make);

    private readonly TabControl _tabs = new() { Dock = DockStyle.Fill };
    private readonly TextBox _search = new() { Dock = DockStyle.Fill, PlaceholderText = "Поиск по названию…" };
    private readonly ListBox _programs = NewList(), _store = NewList(), _steam = NewList();
    private readonly List<Item> _programItems = new(), _storeItems = new(), _steamItems = new();
    private readonly TextBox _siteName = new() { Width = 360 }, _siteUrl = new() { Width = 360 };
    private readonly PictureBox _iconBox = new() { Size = new Size(48, 48), SizeMode = PictureBoxSizeMode.Zoom, BorderStyle = BorderStyle.FixedSingle };
    private readonly Label _status = new() { AutoSize = true, ForeColor = SystemColors.GrayText };
    private bool _programsLoaded, _storeLoaded;

    public Tile? Result { get; private set; }

    private static ListBox NewList() => new() { Dock = DockStyle.Fill, IntegralHeight = false, HorizontalScrollbar = true };

    public AddTileForm()
    {
        Text = "Добавить плитку";
        StartPosition = FormStartPosition.CenterParent;
        ShowInTaskbar = false; MinimizeBox = false;
        MinimumSize = new Size(560, 480);
        ClientSize = new Size(640, 520);
        Font = new Font("Segoe UI", 9.5f);

        var root = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 4, Padding = new Padding(10) };
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 34));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 56));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 30));
        root.Controls.Add(_search, 0, 0);

        AddListTab("Программы", _programs);
        AddListTab("Магазин Microsoft", _store);
        AddListTab("Игры Steam", _steam);
        _tabs.TabPages.Add(BuildSiteTab());
        _tabs.TabPages.Add(BuildFolderTab());
        root.Controls.Add(_tabs, 0, 1);

        var bar = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 4, RowCount = 1 };
        bar.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 56));
        bar.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        bar.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 110));
        bar.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 90));
        _iconBox.Anchor = AnchorStyles.Left;
        var add = new Button { Text = "Добавить", Dock = DockStyle.Fill, Margin = new Padding(3, 8, 3, 8) };
        add.Click += (_, _) => Accept();
        var cancel = new Button { Text = "Отмена", Dock = DockStyle.Fill, Margin = new Padding(3, 8, 3, 8), DialogResult = DialogResult.Cancel };
        bar.Controls.Add(_iconBox, 0, 0); bar.Controls.Add(_status, 1, 0); bar.Controls.Add(add, 2, 0); bar.Controls.Add(cancel, 3, 0);
        _status.Anchor = AnchorStyles.Left;
        root.Controls.Add(bar, 0, 2);
        AcceptButton = add; CancelButton = cancel;

        var manual = new LinkLabel { Text = "Не нашли программу в списке? Выбрать .exe вручную (Обзор…)", AutoSize = true, Font = new Font(Font.FontFamily, 8f), Anchor = AnchorStyles.Left };
        manual.LinkClicked += (_, _) => BrowseExe();
        root.Controls.Add(manual, 0, 3);
        Controls.Add(root);

        _search.TextChanged += (_, _) => RefreshLists();
        _tabs.SelectedIndexChanged += (_, _) => { _search.Enabled = _tabs.SelectedIndex <= 2; _search.Focus(); LoadIfNeeded(); UpdatePreview(); };
        foreach (var l in new[] { _programs, _store, _steam })
        {
            l.SelectedIndexChanged += (_, _) => UpdatePreview();
            l.DoubleClick += (_, _) => Accept();
        }
        Shown += (_, _) => { LoadSteam(); LoadIfNeeded(); _search.Focus(); };
    }

    private void AddListTab(string title, ListBox list)
    {
        var page = new TabPage(title);
        page.Controls.Add(list);
        _tabs.TabPages.Add(page);
    }

    private TabPage BuildSiteTab()
    {
        var p = new TabPage("Сайт");
        p.Controls.Add(new Label { Text = "Название:", Location = new Point(14, 22), AutoSize = true });
        _siteName.Location = new Point(110, 18); _siteName.MaxLength = 60;
        p.Controls.Add(new Label { Text = "Ссылка:", Location = new Point(14, 62), AutoSize = true });
        _siteUrl.Location = new Point(110, 58); _siteUrl.MaxLength = 1000;
        p.Controls.AddRange(new Control[] { _siteName, _siteUrl });
        return p;
    }

    private TabPage BuildFolderTab()
    {
        var p = new TabPage("Папка");
        var b = new Button { Text = "Выбрать папку…", Location = new Point(14, 18), Size = new Size(160, 32) };
        b.Click += (_, _) => PickFolder();
        p.Controls.Add(b);
        return p;
    }

    // ---- загрузка списков (COM только в STA-потоке, UI не блокируется) ----

    private void LoadSteam()
    {
        try
        {
            foreach (var g in SteamLocator.FindInstalledGames())
            {
                var game = g;
                _steamItems.Add(new Item($"{game.Name}  ({game.AppId})", () => new Tile { Id = TileCatalog.NewTileId(), Kind = TileKinds.Steam, Name = Cut(game.Name), Target = TileValidator.SteamUrl(game.AppId) }));
            }
        }
        catch { }
        RefreshLists();
    }

    private void LoadIfNeeded()
    {
        if (_tabs.SelectedIndex == 0 && !_programsLoaded) { _programsLoaded = true; Background("Ищу программы…", ScanPrograms); }
        else if (_tabs.SelectedIndex == 1 && !_storeLoaded) { _storeLoaded = true; Background("Ищу приложения Магазина…", ScanStore); }
    }

    private void Background(string status, Func<List<Item>> work)
    {
        _status.Text = status;
        var target = _tabs.SelectedIndex == 0 ? _programItems : _storeItems;
        var th = new Thread(() =>
        {
            List<Item> items;
            try { items = work(); } catch { items = new(); }
            try
            {
                if (IsDisposed || !IsHandleCreated) return;
                BeginInvoke(() => { target.AddRange(items); _status.Text = items.Count == 0 ? "Ничего не найдено." : ""; RefreshLists(); });
            }
            catch (InvalidOperationException) { }
        }) { IsBackground = true };
        th.SetApartmentState(ApartmentState.STA);
        th.Start();
    }

    private static List<Item> ScanPrograms()
    {
        var fs = new WinStartMenuFs();
        var lnks = AppCatalogLogic.CollectShortcuts(WinStartMenuFs.Roots(), fs);
        return AppCatalogLogic.BuildPrograms(lnks, new ShellLinkResolver())
            .Select(p => new Item(p.Name, () => new Tile { Id = TileCatalog.NewTileId(), Kind = TileKinds.App, Name = Cut(p.Name), Target = p.LnkPath }))
            .ToList();
    }

    private static List<Item> ScanStore() =>
        AppCatalogLogic.FilterStoreApps(new AppsFolderSource().Enumerate())
            .Select(a => new Item(a.Name, () => new Tile { Id = TileCatalog.NewTileId(), Kind = TileKinds.Store, Name = Cut(a.Name), Target = a.Aumid }))
            .ToList();

    private static string Cut(string s) => s.Length > 60 ? s[..60] : s;

    // ---- список и поиск ----

    private readonly Dictionary<ListBox, List<Item>> _shown = new();

    private void RefreshLists()
    {
        Fill(_programs, _programItems); Fill(_store, _storeItems); Fill(_steam, _steamItems);
        UpdatePreview();
    }

    private void Fill(ListBox box, List<Item> all)
    {
        var shown = AppCatalogLogic.Search(all, i => i.Text, _search.Text);
        _shown[box] = shown;
        box.BeginUpdate();
        box.Items.Clear();
        foreach (var i in shown) box.Items.Add(i.Text);
        box.EndUpdate();
    }

    private Item? SelectedItem()
    {
        var box = _tabs.SelectedIndex switch { 0 => _programs, 1 => _store, 2 => _steam, _ => null };
        if (box is null || box.SelectedIndex < 0 || !_shown.TryGetValue(box, out var list) || box.SelectedIndex >= list.Count) return null;
        return list[box.SelectedIndex];
    }

    private void UpdatePreview()
    {
        _iconBox.Image?.Dispose();
        _iconBox.Image = null;
        var item = SelectedItem();
        if (item is null) return;
        try { _iconBox.Image = IconHelper.Decode(IconHelper.Auto(item.Make())); } catch { }
    }

    // ---- результат ----

    private void Accept()
    {
        Tile? t = null;
        switch (_tabs.SelectedIndex)
        {
            case <= 2:
                t = SelectedItem()?.Make();
                if (t is null) { Warn("Выберите пункт в списке."); return; }
                break;
            case 3:
                var url = _siteUrl.Text.Trim();
                if (url.Length > 0 && !url.Contains("://")) url = "https://" + url;
                if (string.IsNullOrWhiteSpace(_siteName.Text)) { Warn("Введите название."); return; }
                t = new Tile { Id = TileCatalog.NewTileId(), Kind = TileKinds.Url, Name = _siteName.Text.Trim(), Target = url };
                break;
            default:
                PickFolder();
                return;
        }
        Finish(t);
    }

    private void PickFolder()
    {
        using var d = new FolderBrowserDialog();
        if (d.ShowDialog(this) != DialogResult.OK) return;
        var name = Path.GetFileName(d.SelectedPath.TrimEnd('\\'));
        if (string.IsNullOrWhiteSpace(name)) name = d.SelectedPath;
        Finish(new Tile { Id = TileCatalog.NewTileId(), Kind = TileKinds.Folder, Name = Cut(name), Target = d.SelectedPath });
    }

    private void BrowseExe()
    {
        using var d = new OpenFileDialog { Filter = "Программы и ярлыки (*.exe;*.lnk)|*.exe;*.lnk", CheckFileExists = true };
        if (d.ShowDialog(this) != DialogResult.OK) return;
        Finish(new Tile { Id = TileCatalog.NewTileId(), Kind = TileKinds.App, Name = Cut(Path.GetFileNameWithoutExtension(d.FileName)), Target = d.FileName });
    }

    private void Finish(Tile t)
    {
        t.IconPng = IconHelper.Auto(t);
        var err = TileValidator.Validate(t, new RealFileProbe());
        if (err is not null) { Warn("Плитку нельзя добавить: " + err + "."); return; }
        Result = t;
        DialogResult = DialogResult.OK;
        Close();
    }

    private void Warn(string text) => MessageBox.Show(this, text, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
}
