using System.Net;
using System.Net.Sockets;
using System.Text;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

/// <summary>Отвечает на UDP-поиск телефона: PKPANEL_DISCOVER 1 → JSON {agentId,name,port}. Не чаще 1 ответа в секунду на IP.</summary>
internal sealed class UdpResponder : IDisposable
{
    private readonly AgentSettings _settings;
    private readonly LocalNetFilter _net;
    private readonly IAgentLog _log;
    private readonly CancellationTokenSource _cts = new();
    private UdpClient? _udp;
    private readonly RateGate _rate = new(TimeSpan.FromSeconds(1));
    private readonly RateGate _warnRate = new(TimeSpan.FromSeconds(30));

    public UdpResponder(AgentSettings settings, LocalNetFilter net, IAgentLog log) { _settings = settings; _net = net; _log = log; }

    public void Start()
    {
        try
        {
            _udp = new UdpClient(AddressFamily.InterNetwork) { EnableBroadcast = true };
            // Порт только наш: другая программа не может сесть на него рядом и подслушивать запросы.
            _udp.ExclusiveAddressUse = true;
            _udp.Client.Bind(new IPEndPoint(IPAddress.Any, Discovery.UdpPort));
        }
        catch (Exception e)
        {
            _log.Warn($"UDP-порт {Discovery.UdpPort} не открылся, поиск телефоном не заработает: {e.Message}");
            _udp?.Dispose(); _udp = null;
            return;
        }
        _ = Task.Run(LoopAsync);
        _log.Info($"UDP-поиск слушает порт {Discovery.UdpPort}");
    }

    private async Task LoopAsync()
    {
        var udp = _udp!;
        while (!_cts.IsCancellationRequested)
        {
            try
            {
                var r = await udp.ReceiveAsync(_cts.Token);
                if (r.Buffer.Length > 64) continue;
                var key = r.RemoteEndPoint.Address.ToString();
                if (!_net.IsAllowed(r.RemoteEndPoint.Address))
                {
                    if (_warnRate.Allow(key)) _log.Warn($"UDP-поиск не из своей сети: {key}");
                    continue;
                }
                if (!_rate.Allow(key)) continue;

                var reply = Discovery.BuildReply(Encoding.UTF8.GetString(r.Buffer), _settings.AgentId, _settings.Name, _settings.Port);
                if (reply is null) continue;
                var bytes = Encoding.UTF8.GetBytes(reply);
                await udp.SendAsync(bytes, bytes.Length, r.RemoteEndPoint);
            }
            catch (OperationCanceledException) { break; }
            catch (ObjectDisposedException) { break; }
            catch (Exception e)
            {
                _log.Warn("UDP-поиск: " + e.Message);
                await Task.Delay(500);
            }
        }
    }

    public void Dispose()
    {
        _cts.Cancel();
        _udp?.Dispose();
    }
}
