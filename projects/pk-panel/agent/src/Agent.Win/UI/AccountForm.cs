using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win.UI;

/// <summary>Добавление аккаунта Claude: имя и папка конфигурации (CLAUDE_CONFIG_DIR).</summary>
internal sealed class AccountForm : Form
{
    private readonly TextBox _name = new() { Left = 16, Top = 36, Width = 400 };
    private readonly TextBox _dir = new() { Left = 16, Top = 92, Width = 310 };

    public ClaudeAccount? Result { get; private set; }

    public AccountForm()
    {
        Text = "Аккаунт Claude";
        StartPosition = FormStartPosition.CenterParent;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false; MinimizeBox = false;
        ClientSize = new Size(440, 190);
        Font = new Font("Segoe UI", 9.5f);

        var browse = new Button { Text = "Обзор…", Left = 334, Top = 90, Width = 82, Height = 27 };
        browse.Click += (_, _) =>
        {
            using var d = new FolderBrowserDialog { Description = "Папка конфигурации Claude Code этого аккаунта", UseDescriptionForTitle = true, ShowNewFolderButton = false };
            if (d.ShowDialog(this) == DialogResult.OK) _dir.Text = d.SelectedPath;
        };
        var ok = new Button { Text = "Добавить", Left = 220, Top = 146, Width = 96, Height = 30 };
        var cancel = new Button { Text = "Отмена", Left = 322, Top = 146, Width = 94, Height = 30, DialogResult = DialogResult.Cancel };
        ok.Click += (_, _) => Accept();
        Controls.AddRange(new Control[]
        {
            new Label { Text = "Имя (его увидите на телефоне)", Left = 16, Top = 14, AutoSize = true },
            _name,
            new Label { Text = "Папка конфигурации", Left = 16, Top = 70, AutoSize = true },
            _dir, browse, ok, cancel,
        });
        AcceptButton = ok; CancelButton = cancel;
    }

    private void Accept()
    {
        var name = ClaudeAccount.CleanName(_name.Text);
        var dir = _dir.Text.Trim();
        if (name.Length == 0 || dir.Length == 0) { MessageBox.Show(this, "Укажите имя и папку.", Text, MessageBoxButtons.OK, MessageBoxIcon.Warning); return; }
        if (!Directory.Exists(Environment.ExpandEnvironmentVariables(dir)))
        {
            MessageBox.Show(this, "Такой папки нет.", Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }
        Result = new ClaudeAccount(name, dir);
        DialogResult = DialogResult.OK;
    }
}
