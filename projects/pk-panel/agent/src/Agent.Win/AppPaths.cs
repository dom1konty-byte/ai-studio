namespace PkPanel.Agent.Win;

internal static class AppPaths
{
    public static readonly string Dir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "PkPanel");

    public static string Tiles => Path.Combine(Dir, "tiles.json");
    public static string Devices => Path.Combine(Dir, "devices.json");
    public static string Settings => Path.Combine(Dir, "settings.json");
    public static string Cert => Path.Combine(Dir, "cert.pfx");
    public static string AgentLog => Path.Combine(Dir, "agent.log");
    public static string CrashLog => Path.Combine(Dir, "crash.log");

    public static void Ensure() => Directory.CreateDirectory(Dir);
}
