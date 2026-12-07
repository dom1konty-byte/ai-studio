using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using PkPanel.Agent.Core;
using QRCoder;

namespace PkPanel.Agent.Win.UI;

/// <summary>Окно сопряжения: PIN, адреса ПК и отпечаток сертификата. Пока окно открыто, PIN принимается.</summary>
internal sealed class PinForm : Form
{
    private readonly AgentHost _host;
    private readonly Label _pin = new() { Font = new Font("Consolas", 44f, FontStyle.Bold), AutoSize = true };
    private readonly Label _status = new() { AutoSize = true };
    private readonly System.Windows.Forms.Timer _timer = new() { Interval = 500 };
    private readonly PictureBox _qr = new() { Size = new Size(240, 240), SizeMode = PictureBoxSizeMode.Zoom, BackColor = Color.White };
    private int _devicesAtStart;
    private bool _done;

    public PinForm(AgentHost host)
    {
        _host = host;
        Text = "Подключить телефон";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false; MinimizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(780, 360);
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
        var newPin = new Button { Text = "Новый PIN", Location = new Point(560, 320), Size = new Size(100, 30) };
        newPin.Click += (_, _) => Restart();
        var close = new Button { Text = "Закрыть", Location = new Point(668, 320), Size = new Size(96, 30), DialogResult = DialogResult.Cancel };
        CancelButton = close;

        _qr.Location = new Point(528, 40);
        var qrHint = new Label
        {
            Text = "Или наведите камеру приложения на QR: телефон возьмёт отпечаток из него и подключится только к этому ПК.",
            Location = new Point(528, 288), Size = new Size(240, 60),
        };
        Controls.AddRange(new Control[] { intro, _pin, _status, addr, fpLabel, fp, hint, newPin, close, _qr, qrHint });

        Restart();
        _timer.Tick += (_, _) => Tick();
        _timer.Start();
        FormClosed += (_, _) => { _timer.Stop(); _timer.Dispose(); _host.Context.Pin.Close(); };
    }

    private void Restart()
    {
        _done = false;
        _devicesAtStart = _host.Context.Devices.List().Count; // новый PIN — новый отсчёт подключённых телефонов
        var pin = _host.Context.Pin.Open();
        _pin.Text = pin.Insert(3, " ");
        ShowQr(pin);
        Tick();
    }

    private void ShowQr(string pin)
    {
        var old = _qr.Image;
        try
        {
            var hosts = PairingUri.PickHosts(new WinNetworkInfo().GetSubnets());
            if (hosts.Count == 0) { _qr.Image = null; return; }
            var uri = PairingUri.Build(_host.Settings.AgentId, hosts, _host.Settings.Port,
                _host.CertFingerprint.ToLowerInvariant(), pin, _host.Settings.Name);
            using var gen = new QRCodeGenerator();
            using var data = gen.CreateQrCode(uri, QRCodeGenerator.ECCLevel.M);
            var png = new PngByteQRCode(data).GetGraphic(8);
            using var ms = new MemoryStream(png);
            _qr.Image = new Bitmap(ms); // копия: поток можно закрыть
        }
        catch { _qr.Image = null; }
        old?.Dispose();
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
        _qr.Image?.Dispose(); _qr.Image = null; // PIN в QR больше не действует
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
