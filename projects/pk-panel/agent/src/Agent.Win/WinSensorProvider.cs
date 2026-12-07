using System.Diagnostics;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using LibreHardwareMonitor.Hardware;
using PkPanel.Agent.Core;
using PkPanel.Agent.Win.Native;

namespace PkPanel.Agent.Win;

/// <summary>
/// Датчики. Температуры, нагрузка и память GPU — LibreHardwareMonitorLib (драйвер PawnIO).
/// Загрузка CPU и дисков — PDH, как в Диспетчере задач. RAM — GlobalMemoryStatusEx. Сеть — разница байтов.
/// Нет значения — null.
/// </summary>
internal sealed class WinSensorProvider : ISensorProvider, IDisposable
{
    private readonly IAgentLog _log;
    private readonly object _lock = new();
    private Computer? _computer;
    private PerformanceCounter? _cpuCounter;
    private readonly Dictionary<string, PerformanceCounter> _diskCounters = new(StringComparer.OrdinalIgnoreCase);
    private long _lastRx, _lastTx;
    private DateTime _lastNetTime;
    private bool _netPrimed;

    public WinSensorProvider(IAgentLog log)
    {
        _log = log;
        try
        {
            _computer = new Computer { IsCpuEnabled = true, IsGpuEnabled = true };
            _computer.Open();
        }
        catch (Exception e)
        {
            _log.Warn("LibreHardwareMonitor не запустился (нет PawnIO или прав?): " + e.Message);
            _computer = null;
        }
        InitCounters();
    }

    private void InitCounters()
    {
        try
        {
            _cpuCounter = PerformanceCounterCategory.CounterExists("% Processor Utility", "Processor Information")
                ? new PerformanceCounter("Processor Information", "% Processor Utility", "_Total", true)
                : new PerformanceCounter("Processor", "% Processor Time", "_Total", true);
            _cpuCounter.NextValue();
        }
        catch (Exception e) { _log.Warn("PDH CPU: " + e.Message); _cpuCounter = null; }

        RefreshDiskCounters(force: true);
    }

    private string _diskInstances = "";
    private DateTime _lastDiskCheck = DateTime.MinValue;

    /// <summary>Счётчики дисков пересоздаются, когда меняется список экземпляров PhysicalDisk (подключили/убрали диск, сменились буквы).</summary>
    private void RefreshDiskCounters(bool force = false)
    {
        var now = DateTime.UtcNow;
        if (!force && now - _lastDiskCheck < TimeSpan.FromSeconds(10)) return;
        _lastDiskCheck = now;
        try
        {
            var names = new PerformanceCounterCategory("PhysicalDisk").GetInstanceNames().Where(n => n != "_Total").OrderBy(n => n, StringComparer.Ordinal).ToList();
            var key = string.Join("\n", names);
            if (key == _diskInstances) return;
            _diskInstances = key;
            foreach (var c in _diskCounters.Values) c.Dispose();
            _diskCounters.Clear();
            foreach (var inst in names)
            {
                try
                {
                    var c = new PerformanceCounter("PhysicalDisk", "% Disk Time", inst, true);
                    c.NextValue();
                    _diskCounters[inst] = c;
                }
                catch (Exception e) { _log.Warn("PDH диск " + LogText.Escape(inst) + ": " + e.Message); }
            }
        }
        catch (Exception e) { _log.Warn("PDH диск: " + e.Message); }
    }

    public StatsSnapshot Read()
    {
        lock (_lock)
        {
            double? cpuLoad = Safe(() => _cpuCounter is null ? (double?)null : Math.Clamp(_cpuCounter.NextValue(), 0, 100));
            double? cpuTemp = null;
            double? gpuLoad = null, gpuTemp = null;
            long? gpuUsed = null, gpuTotal = null;

            if (_computer is not null)
            {
                try
                {
                    var hw = _computer.Hardware.ToList();
                    foreach (var h in hw) UpdateRecursive(h);
                    cpuTemp = ReadCpuTemp(hw.FirstOrDefault(h => h.HardwareType == HardwareType.Cpu));
                    var gpu = hw.FirstOrDefault(h => h.HardwareType == HardwareType.GpuNvidia)
                              ?? hw.FirstOrDefault(h => h.HardwareType == HardwareType.GpuAmd);
                    if (gpu is not null)
                    {
                        var sensors = gpu.Sensors;
                        gpuLoad = Val(sensors, SensorType.Load, "GPU Core");
                        gpuTemp = Val(sensors, SensorType.Temperature, "GPU Core");
                        var used = Val(sensors, SensorType.SmallData, "GPU Memory Used");
                        var total = Val(sensors, SensorType.SmallData, "GPU Memory Total");
                        if (used is not null) gpuUsed = (long)(used.Value * 1024 * 1024);
                        if (total is not null) gpuTotal = (long)(total.Value * 1024 * 1024);
                    }
                }
                catch (Exception e) { _log.Warn("LHM чтение: " + e.Message); }
            }

            return new StatsSnapshot(
                new CpuStats(cpuLoad, cpuTemp),
                new GpuStats(gpuLoad, gpuTemp, gpuUsed, gpuTotal),
                ReadRam(), ReadDisks(), ReadNet());
        }
    }

    private static void UpdateRecursive(IHardware h)
    {
        h.Update();
        foreach (var s in h.SubHardware) UpdateRecursive(s);
    }

    private static double? ReadCpuTemp(IHardware? cpu)
    {
        if (cpu is null) return null;
        var temps = cpu.Sensors.Where(s => s.SensorType == SensorType.Temperature && s.Value is not null).ToList();
        if (temps.Count == 0) return null;
        foreach (var name in new[] { "CPU Package", "Core (Tctl/Tdie)", "CPU (Tctl/Tdie)", "Core Max", "Core Average" })
        {
            var s = temps.FirstOrDefault(t => t.Name == name);
            if (s?.Value is float v && v > 0) return v;
        }
        return temps.Max(t => (double)t.Value!.Value);
    }

    private static double? Val(IEnumerable<ISensor> sensors, SensorType type, string name)
    {
        var s = sensors.FirstOrDefault(x => x.SensorType == type && x.Name == name);
        return s?.Value is float v ? v : null;
    }

    private static T? Safe<T>(Func<T?> f)
    {
        try { return f(); } catch { return default; }
    }

    private static RamStats ReadRam()
    {
        var m = new Win32.MEMORYSTATUSEX { dwLength = (uint)Marshal.SizeOf<Win32.MEMORYSTATUSEX>() };
        if (!Win32.GlobalMemoryStatusEx(ref m)) return new RamStats(null, null);
        return new RamStats((long)(m.ullTotalPhys - m.ullAvailPhys), (long)m.ullTotalPhys);
    }

    private List<DiskStats> ReadDisks()
    {
        var list = new List<DiskStats>();
        RefreshDiskCounters();
        try
        {
            foreach (var d in DriveInfo.GetDrives())
            {
                if (d.DriveType != DriveType.Fixed || !d.IsReady) continue;
                var letter = d.Name.TrimEnd('\\');          // "C:"
                double? active = null;
                foreach (var (inst, counter) in _diskCounters)
                {
                    // Имя экземпляра: "0 C: D:" — номер диска и его буквы.
                    if (inst.Split(' ').Contains(letter, StringComparer.OrdinalIgnoreCase))
                    {
                        active = Safe(() => (double?)Math.Clamp(counter.NextValue(), 0, 100));
                        break;
                    }
                }
                list.Add(new DiskStats(letter, active, d.AvailableFreeSpace, d.TotalSize));
            }
        }
        catch (Exception e) { _log.Warn("Диски: " + e.Message); }
        return list;
    }

    private NetStats ReadNet()
    {
        try
        {
            long rx = 0, tx = 0;
            foreach (var n in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (n.OperationalStatus != OperationalStatus.Up) continue;
                if (!PhysicalAdapter.IsPhysical(n.NetworkInterfaceType, n.Name, n.Description)) continue; // без Hyper-V, VPN, виртуальных
                var st = n.GetIPv4Statistics();
                rx += st.BytesReceived; tx += st.BytesSent;
            }
            var now = DateTime.UtcNow;
            if (!_netPrimed) { _netPrimed = true; _lastRx = rx; _lastTx = tx; _lastNetTime = now; return new NetStats(null, null); }
            var dt = (now - _lastNetTime).TotalSeconds;
            if (dt <= 0.1) return new NetStats(null, null);
            var res = new NetStats(Math.Max(0, (rx - _lastRx) / dt), Math.Max(0, (tx - _lastTx) / dt));
            _lastRx = rx; _lastTx = tx; _lastNetTime = now;
            return res;
        }
        catch { return new NetStats(null, null); }
    }

    public void Dispose()
    {
        try { _computer?.Close(); } catch { }
        _cpuCounter?.Dispose();
        foreach (var c in _diskCounters.Values) c.Dispose();
    }
}
