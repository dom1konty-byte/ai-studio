namespace PkPanel.Agent.Core;

/// <summary>10 неудач за минуту с одного IP — блокировка на 10 минут.</summary>
public sealed class AuthLimiter
{
    public const int MaxFailures = 10;
    public static readonly TimeSpan Window = TimeSpan.FromMinutes(1);
    public static readonly TimeSpan BlockTime = TimeSpan.FromMinutes(10);

    private readonly TimeProvider _time;
    private readonly object _lock = new();
    private readonly Dictionary<string, Queue<DateTimeOffset>> _failures = new();
    private readonly Dictionary<string, DateTimeOffset> _blocked = new();

    public AuthLimiter(TimeProvider? time = null) => _time = time ?? TimeProvider.System;

    public bool IsBlocked(string ip)
    {
        lock (_lock)
        {
            if (!_blocked.TryGetValue(ip, out var until)) return false;
            if (_time.GetUtcNow() < until) return true;
            _blocked.Remove(ip);
            return false;
        }
    }

    /// <summary>Записать неудачу. Возвращает true, если IP теперь заблокирован.</summary>
    public bool RegisterFailure(string ip)
    {
        lock (_lock)
        {
            var now = _time.GetUtcNow();
            if (!_failures.TryGetValue(ip, out var q)) _failures[ip] = q = new Queue<DateTimeOffset>();
            while (q.Count > 0 && now - q.Peek() > Window) q.Dequeue();
            q.Enqueue(now);
            if (q.Count >= MaxFailures)
            {
                _blocked[ip] = now + BlockTime;
                q.Clear();
                return true;
            }
            if (_failures.Count > 1000) Cleanup(now);
            return false;
        }
    }

    public void RegisterSuccess(string ip)
    {
        lock (_lock) { _failures.Remove(ip); }
    }

    private void Cleanup(DateTimeOffset now)
    {
        foreach (var k in _failures.Where(p => p.Value.Count == 0 || now - p.Value.Peek() > Window).Select(p => p.Key).ToList())
            _failures.Remove(k);
        foreach (var k in _blocked.Where(p => p.Value <= now).Select(p => p.Key).ToList())
            _blocked.Remove(k);
    }
}
