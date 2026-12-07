using System.Security.Cryptography;
using System.Text;

namespace PkPanel.Agent.Core;

public enum PinResult { Ok, Wrong, Closed, Expired, Burned }

/// <summary>
/// PIN из 6 цифр: разовый, живёт 2 минуты, только пока окно открыто.
/// Ошибки считаются по IP (5 на IP — этот IP больше не пробует) и в сумме (20 — PIN сгорает для всех).
/// </summary>
public sealed class PinManager
{
    public static readonly TimeSpan Lifetime = TimeSpan.FromMinutes(2);
    public const int MaxFailuresPerIp = 5;
    public const int MaxFailuresTotal = 20;
    private const int MaxTrackedIps = 256;

    private readonly TimeProvider _time;
    private readonly object _lock = new();
    private readonly Dictionary<string, int> _ipFailures = new();
    private string? _pin;
    private DateTimeOffset _expires;
    private int _totalFailures;

    public PinManager(TimeProvider? time = null) => _time = time ?? TimeProvider.System;

    /// <summary>Открыть окно сопряжения, вернуть новый PIN.</summary>
    public string Open()
    {
        lock (_lock)
        {
            _pin = RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6");
            _expires = _time.GetUtcNow() + Lifetime;
            _totalFailures = 0;
            _ipFailures.Clear();
            return _pin;
        }
    }

    public void Close()
    {
        lock (_lock) { _pin = null; _totalFailures = 0; _ipFailures.Clear(); }
    }

    /// <summary>Текущий PIN для показа в окне или null.</summary>
    public string? Current
    {
        get { lock (_lock) { return IsActiveLocked() ? _pin : null; } }
    }

    public TimeSpan Remaining
    {
        get
        {
            lock (_lock)
            {
                if (!IsActiveLocked()) return TimeSpan.Zero;
                return _expires - _time.GetUtcNow();
            }
        }
    }

    private bool IsActiveLocked() => _pin is not null && _time.GetUtcNow() < _expires;

    /// <param name="candidate">PIN от телефона.</param>
    /// <param name="ip">Ключ IP телефона (счётчик ошибок по IP).</param>
    /// <param name="cb">Поле cb сообщения pair. Проверяется, только если задан certSha256Hex.</param>
    /// <param name="certSha256Hex">Отпечаток сертификата этого сервера (hex, 64 символа). null — cb не проверяется (только тесты PIN).</param>
    public PinResult Verify(string? candidate, string ip = "", string? cb = null, string? certSha256Hex = null)
    {
        lock (_lock)
        {
            if (_pin is null) return _totalFailures >= MaxFailuresTotal ? PinResult.Burned : PinResult.Closed;
            if (_time.GetUtcNow() >= _expires) { _pin = null; return PinResult.Expired; }
            if (_ipFailures.GetValueOrDefault(ip) >= MaxFailuresPerIp) return PinResult.Burned;

            var pinOk = candidate is { Length: 6 } && candidate.All(char.IsAsciiDigit)
                        && CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(candidate), Encoding.ASCII.GetBytes(_pin));
            var cbOk = true;
            if (certSha256Hex is not null)
            {
                var expected = Encoding.ASCII.GetBytes(AgentCrypto.PairCallback(_pin, certSha256Hex));
                cbOk = cb is not null && CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(cb), expected);
            }
            if (pinOk & cbOk)
            {
                _pin = null; // разовый
                _totalFailures = 0;
                _ipFailures.Clear();
                return PinResult.Ok;
            }

            if (_ipFailures.Count >= MaxTrackedIps && !_ipFailures.ContainsKey(ip)) _ipFailures.Clear();
            var mine = _ipFailures.GetValueOrDefault(ip) + 1;
            _ipFailures[ip] = mine;
            _totalFailures++;
            if (_totalFailures >= MaxFailuresTotal)
            {
                _pin = null; // сгорел для всех
                return PinResult.Burned;
            }
            return mine >= MaxFailuresPerIp ? PinResult.Burned : PinResult.Wrong;
        }
    }
}
