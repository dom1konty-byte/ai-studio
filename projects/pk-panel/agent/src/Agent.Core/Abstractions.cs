namespace PkPanel.Agent.Core;

/// <summary>Лог агента. В Windows пишет в agent.log, в тестах — в список.</summary>
public interface IAgentLog
{
    void Info(string message);
    void Warn(string message);
}

public sealed class NullLog : IAgentLog
{
    public static readonly NullLog Instance = new();
    public void Info(string message) { }
    public void Warn(string message) { }
}

/// <summary>Проверка файлов (подменяется в тестах).</summary>
public interface IFileProbe
{
    bool FileExists(string path);
    bool DirectoryExists(string path);
}

public sealed class RealFileProbe : IFileProbe
{
    public bool FileExists(string path) => File.Exists(path);
    public bool DirectoryExists(string path) => Directory.Exists(path);
}

public sealed record StatsSnapshot(
    CpuStats Cpu, GpuStats Gpu, RamStats Ram, IReadOnlyList<DiskStats> Disks, NetStats Net);

/// <summary>Загрузка в процентах 0-100, температура в °C. Нет значения — null.</summary>
public sealed record CpuStats(double? Load, double? Temp);

/// <summary>Загрузка %, температура °C, память в байтах.</summary>
public sealed record GpuStats(double? Load, double? Temp, long? MemUsed, long? MemTotal);

/// <summary>Байты.</summary>
public sealed record RamStats(long? Used, long? Total);

/// <summary>Active — занятость диска в % (0-100); free/total — байты.</summary>
public sealed record DiskStats(string Name, double? Active, long? Free, long? Total);

/// <summary>Байты в секунду.</summary>
public sealed record NetStats(double? Down, double? Up);

public interface ISensorProvider
{
    StatsSnapshot Read();
}

public sealed record AudioDevice(string Id, string Name);

public sealed record AudioState(IReadOnlyList<AudioDevice> Devices, string? Current, int Volume, bool Muted);

public interface IAudioController
{
    AudioState GetState();
    void SetVolume(int percent);
    void SetMuted(bool muted);
    /// <summary>Переключить на следующее устройство по кругу.</summary>
    void NextDevice();
    void SetDevice(string id);
}

public interface IPowerController
{
    void Lock();
    void Sleep();
    void Shutdown();
}

/// <summary>Открывает проверенную плитку без прав администратора. Получает уже проверенную плитку.</summary>
public interface ITileLauncher
{
    void Open(Tile tile);
}
