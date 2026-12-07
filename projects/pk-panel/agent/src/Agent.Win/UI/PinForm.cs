using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win.UI;

/// <summary>Окно сопряжения: PIN, адреса ПК и отпечаток сертификата. Пока окно открыто, PIN принимается.</summary>
internal sealed class PinForm : Form
{
    private readonly AgentHost _host;
    private readonly Label _pin = new() { Font = new Font("Consolas", 44f, FontStyle.Bold), AutoSize = true };
    private readonly Label _status = new() { AutoSize = true };
    private readonly System.Windows.Forms.Timer _timer = new() { Interval = 500 };
    private int _devicesAtStart;
    private bool _done;

    public PinForm(AgentHost host)
    {
        _host = host;
        Text = "Подключить телефон";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false; MinimizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(520, 360);
        Font = new Font("Segoe UI", 9.5f);

        var intro = new Label
        {
            Text = "Введите этот PIN в приложении на телефоне. Он одноразовый и действует 2 минуты, пока это окно открыто.",
            Location = new Point(16, 12), Size = new Size(488, 40),
        };
        _pin.Location = new Point(16, 56);
        _status.Location = new Point(20, 128);

        var addr = new Label
        {
            Text = "Адрес ПК: " + string.Join(", ", LocalAddresses().Select(a => $"{a}:{host.Settings.Port}")),
            Location = new Point(16, 160), Size = new Size(488, 36),
        };
        var fpLabel = new Label { Text = "Отпечаток сертификата (SHA-256), он же покажется в телефоне:", Location = new Point(16, 200), AutoSize = true };
        var fp = new TextBox
        {
            Text = CertificateStore.Pretty(host.CertFingerprint), ReadOnly = true, Multiline = true,
            Location = new Point(16, 222), Size = new Size(488, 44), Font = new Font("Consolas", 8.5f),
        };
        var hint = new Label
        {
            Text = "Телефон и ПК должны быть в одной домашней сети. В Windows у этой сети должен быть профиль «Частная».",
            Location = new Point(16, 274), Size = new Size(488, 40),
        };
        var newPin = new Button { Text = "Новый PIN", Location = new Point(300, 320), Size = new Size(100, 30) };
        newPin.Click += (_, _) => Restart();
        var close = new Button { Text = "Закрыть", Location = new Point(408, 320), Size = new Size(96, 30), DialogResult = DialogResult.Cancel };
        CancelButton = close;

        Controls.AddRange(new Control[] { intro, _pin, _status, addr, fpLabel, fp, hint, newPin, close });

        Restart();
        _timer.Tick += (_, _) => Tick();
        _timer.Start();
        FormClosed += (_, _) => { _timer.Stop(); _timer.Dispose(); _host.Context.Pin.Close(); };
    }

    private void Restart()
    {
        _done = false;
        _devicesAtStart = _host.Context.Devices.List().Count; // новый PIN — новый отсчёт подключённых телефонов
        _pin.Text = _host.Context.Pin.Open().Insert(3, " ");
        Tick();
    }

    private void Tick()
    {
        if (_done) return;
        var pin = _host.Context.Pin;
        if (pin.Current is not null)
        {
            var left = pin.Remaining;
            _status.Text = $"Осталось {(int)left.TotalMinutes}:{left.Seconds:D2}";
            return;
        }
        _done = true;
        if (_host.Context.Devices.List().Count > _devicesAtStart)
        {
            _pin.Text = "✓";
            _status.Text = "Телефон подключён. Окно можно закрыть.";
        }
        else
        {
            _pin.Text = "— — —";
            _status.Text = "PIN недействителен (истёк или введён неверно 5 раз). Нажмите «Новый PIN».";
        }
    }

    private static IEnumerable<string> LocalAddresses()
    {
        var list = new List<string>();
        try
        {
            foreach (var n in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (n.OperationalStatus != OperationalStatus.Up || n.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                foreach (var u in n.GetIPProperties().UnicastAddresses)
                    if (u.Address.AddressFamily == AddressFamily.InterNetwork && IpFilter.IsAllowed(u.Address))
                        list.Add(u.Address.ToString());
            }
        }
        catch { }
        return list.Count > 0 ? list : new List<string> { "(не найден)" };
    }
}
