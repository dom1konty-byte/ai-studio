using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win.UI;

/// <summary>Форма одной плитки: название, тип, путь/ссылка/игра Steam, значок.</summary>
internal sealed class TileEditForm : Form
{
    private static readonly (string Label, string Kind)[] Kinds =
    {
        ("Игра Steam", TileKinds.Steam), ("Программа", TileKinds.App), ("Сайт", TileKinds.Url), ("Папка", TileKinds.Folder), ("Приложение Магазина", TileKinds.Store),
    };

    private readonly TextBox _name = new();
    private readonly ComboBox _kind = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    private readonly TextBox _target = new();
    private readonly ComboBox _games = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    private readonly TextBox _steamId = new();
    private readonly Button _browse = new() { Text = "Обзор…" };
    private readonly Label _targetLabel = new() { AutoSize = true };
    private readonly Label _gamesLabel = new() { Text = "Установленные игры:", AutoSize = true };
    private readonly Label _steamIdLabel = new() { Text = "или Steam ID игры:", AutoSize = true };
    private readonly Label _iconInfo = new() { AutoSize = true };
    private readonly PictureBox _iconBox = new() { Size = new Size(48, 48), SizeMode = PictureBoxSizeMode.Zoom, BorderStyle = BorderStyle.FixedSingle };
    private string? _iconPng;
    private bool _iconCustom;
    private readonly Tile _original;
    private List<SteamGame> _steamGames = new();

    public Tile Result { get; private set; }

    public TileEditForm(Tile? tile)
    {
        _original = tile?.Clone() ?? new Tile { Id = TileCatalog.NewTileId(), Kind = TileKinds.Steam };
        Result = _original;
        Text = tile is null ? "Новая плитка" : "Изменить плитку";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false; MinimizeBox = false; ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterParent;
        ClientSize = new Size(520, 330);
        Font = new Font("Segoe UI", 9.5f);

        Controls.Add(new Label { Text = "Название:", Location = new Point(16, 18), AutoSize = true });
        _name.Location = new Point(150, 14); _name.Width = 350; _name.MaxLength = 60;
        Controls.Add(new Label { Text = "Тип:", Location = new Point(16, 54), AutoSize = true });
        _kind.Location = new Point(150, 50); _kind.Width = 200;
        foreach (var k in Kinds) _kind.Items.Add(k.Label);

        _targetLabel.Location = new Point(16, 94);
        _target.Location = new Point(150, 90); _target.Width = 260; _target.MaxLength = 1000;
        _browse.Location = new Point(420, 88); _browse.Size = new Size(80, 28);
        _browse.Click += (_, _) => Browse();

        _gamesLabel.Location = new Point(16, 94);
        _games.Location = new Point(150, 90); _games.Width = 350;
        _games.SelectedIndexChanged += (_, _) => OnGameChosen();
        _steamIdLabel.Location = new Point(16, 130);
        _steamId.Location = new Point(150, 126); _steamId.Width = 150; _steamId.MaxLength = 12;

        Controls.Add(new Label { Text = "Значок:", Location = new Point(16, 188), AutoSize = true });
        _iconBox.Location = new Point(150, 176);
        _iconInfo.Location = new Point(210, 180);
        var pick = new Button { Text = "Выбрать файл…", Location = new Point(210, 202), Size = new Size(120, 28) };
        pick.Click += (_, _) => PickIcon();
        var auto = new Button { Text = "Авто", Location = new Point(338, 202), Size = new Size(80, 28) };
        auto.Click += (_, _) => { _iconCustom = false; RefreshAutoIcon(); };

        var ok = new Button { Text = "OK", Location = new Point(332, 284), Size = new Size(80, 30), DialogResult = DialogResult.None };
        ok.Click += (_, _) => Accept();
        var cancel = new Button { Text = "Отмена", Location = new Point(420, 284), Size = new Size(80, 30), DialogResult = DialogResult.Cancel };
        AcceptButton = ok; CancelButton = cancel;

        Controls.AddRange(new Control[] { _name, _kind, _targetLabel, _target, _browse, _gamesLabel, _games, _steamIdLabel, _steamId, _iconBox, _iconInfo, pick, auto, ok, cancel });

        try { _steamGames = SteamLocator.FindInstalledGames(); } catch { }
        foreach (var g in _steamGames) _games.Items.Add($"{g.Name}  ({g.AppId})");

        _kind.SelectedIndexChanged += (_, _) => { UpdateLayout(); if (!_iconCustom) RefreshAutoIcon(); };
        _name.Text = _original.Name;
        _kind.SelectedIndex = Math.Max(0, Array.FindIndex(Kinds, k => k.Kind == _original.Kind));
        FillTarget();
        _iconPng = _original.IconPng;
        _iconCustom = _original.IconPng is not null;
        RefreshIconView();
        UpdateLayout();
    }

    private string CurrentKind => Kinds[Math.Max(0, _kind.SelectedIndex)].Kind;

    private void FillTarget()
    {
        if (_original.Kind == TileKinds.Steam)
        {
            var id = _original.Target.StartsWith("steam://rungameid/") ? _original.Target["steam://rungameid/".Length..] : "";
            _steamId.Text = id;
            var i = _steamGames.FindIndex(g => g.AppId == id);
            if (i >= 0) _games.SelectedIndex = i;
        }
        else _target.Text = _original.Target;
    }

    private void UpdateLayout()
    {
        var steam = CurrentKind == TileKinds.Steam;
        _gamesLabel.Visible = _games.Visible = _steamIdLabel.Visible = _steamId.Visible = steam;
        _targetLabel.Visible = _target.Visible = !steam;
        _browse.Visible = CurrentKind is TileKinds.App or TileKinds.Folder;
        // Идентификатор приложения Магазина выбирается только в окне «Добавить»; здесь не меняется.
        _target.ReadOnly = CurrentKind == TileKinds.Store;
        _kind.Enabled = _original.Kind != TileKinds.Store;
        _targetLabel.Text = CurrentKind switch
        {
            TileKinds.App => "Программа (.exe, .lnk):",
            TileKinds.Url => "Ссылка (http/https):",
            TileKinds.Store => "Приложение Магазина:",
            _ => "Папка:",
        };
        if (steam && _steamGames.Count == 0) _gamesLabel.Text = "Игры Steam не найдены:";
    }

    private void OnGameChosen()
    {
        if (_games.SelectedIndex < 0 || _games.SelectedIndex >= _steamGames.Count) return;
        var g = _steamGames[_games.SelectedIndex];
        _steamId.Text = g.AppId;
        if (string.IsNullOrWhiteSpace(_name.Text)) _name.Text = g.Name;
        if (!_iconCustom) RefreshAutoIcon();
    }

    private void Browse()
    {
        if (CurrentKind == TileKinds.App)
        {
            using var d = new OpenFileDialog { Filter = "Программы и ярлыки (*.exe;*.lnk)|*.exe;*.lnk", CheckFileExists = true };
            if (d.ShowDialog(this) != DialogResult.OK) return;
            _target.Text = d.FileName;
            if (string.IsNullOrWhiteSpace(_name.Text)) _name.Text = Path.GetFileNameWithoutExtension(d.FileName);
            if (!_iconCustom) RefreshAutoIcon();
        }
        else
        {
            using var d = new FolderBrowserDialog();
            if (d.ShowDialog(this) != DialogResult.OK) return;
            _target.Text = d.SelectedPath;
            if (string.IsNullOrWhiteSpace(_name.Text)) _name.Text = Path.GetFileName(d.SelectedPath.TrimEnd('\\'));
        }
    }

    private void PickIcon()
    {
        using var d = new OpenFileDialog
        {
            Filter = "Изображения и программы|*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.ico;*.exe;*.lnk|Все файлы|*.*",
            CheckFileExists = true,
        };
        if (d.ShowDialog(this) != DialogResult.OK) return;
        var png = IconHelper.FromFile(d.FileName);
        if (png is null) { MessageBox.Show(this, "Не удалось получить значок из этого файла.", Text, MessageBoxButtons.OK, MessageBoxIcon.Warning); return; }
        _iconPng = png; _iconCustom = true; RefreshIconView();
    }

    private Tile Build()
    {
        var t = _original.Clone();
        t.Name = _name.Text.Trim();
        t.Kind = CurrentKind;
        t.Target = t.Kind == TileKinds.Steam ? TileValidator.SteamUrl(_steamId.Text.Trim()) : _target.Text.Trim();
        if (t.Kind == TileKinds.Url && !t.Target.Contains("://")) t.Target = "https://" + t.Target;
        t.IconPng = _iconPng;
        return t;
    }

    private void RefreshAutoIcon()
    {
        try { _iconPng = IconHelper.Auto(Build()); } catch { _iconPng = null; }
        RefreshIconView();
    }

    private void RefreshIconView()
    {
        _iconBox.Image?.Dispose();
        _iconBox.Image = IconHelper.Decode(_iconPng);
        _iconInfo.Text = _iconPng is null ? "нет — на телефоне будет значок типа" : (_iconCustom ? "выбран вручную" : "автоматически");
    }

    private void Accept()
    {
        var t = Build();
        if (t.Kind != TileKinds.Steam && string.IsNullOrWhiteSpace(_target.Text)) { Warn("Укажите, что открывать."); return; }
        if (string.IsNullOrWhiteSpace(t.Name)) { Warn("Введите название."); return; }
        if (t.IconPng is null && !_iconCustom) t.IconPng = IconHelper.Auto(t);
        var err = TileValidator.Validate(t, new RealFileProbe());
        if (err is not null) { Warn("Плитку нельзя сохранить: " + err + "."); return; }
        Result = t;
        DialogResult = DialogResult.OK;
        Close();
    }

    private void Warn(string text) => MessageBox.Show(this, text, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
}
