using System.Security.Cryptography;
using System.Text;

namespace PkPanel.Agent.Core;

public enum PinResult { Ok, Wrong, Closed, Expired, Burned }

/// <summary>PIN из 6 цифр: разовый, живёт 2 минуты, только пока окно открыто, 5 ошибок — сгорает.</summary>
public sealed class PinManager
{
    public static readonly TimeSpan Lifetime = TimeSpan.FromMinutes(2);
    public const int MaxFailures = 5;

    private readonly TimeProvider _time;
    private readonly object _lock = new();
    private string? _pin;
    private DateTimeOffset _expires;
    private int _failures;

    public PinManager(TimeProvider? time = null) => _time = time ?? TimeProvider.System;

    /// <summary>Открыть окно сопряжения, вернуть новый PIN.</summary>
    public string Open()
    {
        lock (_lock)
        {
            _pin = RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6");
            _expires = _time.GetUtcNow() + Lifetime;
            _failures = 0;
            return _pin;
        }
    }

    public void Close()
    {
        lock (_lock) { _pin = null; _failures = 0; }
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

    public PinResult Verify(string? candidate)
    {
        lock (_lock)
        {
            if (_pin is null) return _failures >= MaxFailures ? PinResult.Burned : PinResult.Closed;
            if (_time.GetUtcNow() >= _expires) { _pin = null; return PinResult.Expired; }

            var ok = candidate is { Length: 6 } && candidate.All(char.IsAsciiDigit)
                     && CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(candidate), Encoding.ASCII.GetBytes(_pin));
            if (ok)
            {
                _pin = null; // разовый
                _failures = 0;
                return PinResult.Ok;
            }
            _failures++;
            if (_failures >= MaxFailures)
            {
                _pin = null; // сгорел
                return PinResult.Burned;
            }
            return PinResult.Wrong;
        }
    }
}
