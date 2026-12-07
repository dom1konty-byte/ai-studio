using System.Security.AccessControl;
using System.Security.Principal;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

/// <summary>
/// Все данные агента лежат в %ProgramData%\PkPanel: полный доступ только у SYSTEM и администраторов, у обычных пользователей доступа нет.
/// Агент работает от администратора, поэтому папка, куда мог бы писать обычный пользователь, ему не годится.
/// </summary>
internal static class AppPaths
{
    public static readonly string Dir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "PkPanel");

    /// <summary>Старое место данных (до версии с защищённой папкой). Только для переноса.</summary>
    public static readonly string LegacyDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "PkPanel");

    public static string Tiles => Path.Combine(Dir, "tiles.json");
    public static string Devices => Path.Combine(Dir, "devices.json");
    public static string Settings => Path.Combine(Dir, "settings.json");
    public static string Cert => Path.Combine(Dir, "cert.pfx");
    public static string AgentLog => Path.Combine(Dir, "agent.log");
    public static string CrashLog => Path.Combine(Dir, "crash.log");
    public static string UpdateState => Path.Combine(Dir, "update.json");
    public static string UpdatesDir => Path.Combine(Dir, "updates");
    /// <summary>Временная папка для дочерних процессов (gh): не %TEMP% пользователя.</summary>
    public static string Tmp => Path.Combine(Dir, "tmp");

    private static readonly object Gate = new();
    private static bool _ready;

    private static readonly SecurityIdentifier SystemSid = new(WellKnownSidType.LocalSystemSid, null);
    private static readonly SecurityIdentifier AdminsSid = new(WellKnownSidType.BuiltinAdministratorsSid, null);

    /// <summary>Создаёт папку данных с нужными правами. Бросает исключение, если папка подозрительная (ссылка, чужой владелец).</summary>
    public static void Ensure()
    {
        if (_ready) return;
        lock (Gate)
        {
            if (_ready) return;
            SecureDirectory(Dir, requireOwner: true);
            SecureDirectory(Tmp, requireOwner: false);
            _ready = true;
        }
    }

    /// <summary>Папка с защищёнными правами: наследование выключено, SYSTEM и Administrators — полный доступ, больше никого.</summary>
    public static void SecureDirectory(string path, bool requireOwner)
    {
        var sec = new DirectorySecurity();
        sec.SetAccessRuleProtection(true, false);
        var flags = InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit;
        sec.AddAccessRule(new FileSystemAccessRule(SystemSid, FileSystemRights.FullControl, flags, PropagationFlags.None, AccessControlType.Allow));
        sec.AddAccessRule(new FileSystemAccessRule(AdminsSid, FileSystemRights.FullControl, flags, PropagationFlags.None, AccessControlType.Allow));

        var di = new DirectoryInfo(path);
        if (!di.Exists) { di.Create(sec); return; }

        // Папка уже есть: её мог создать обычный пользователь (в ProgramData это разрешено). Ссылкам и чужим владельцам не доверяем.
        if ((di.Attributes & FileAttributes.ReparsePoint) != 0)
            throw new InvalidOperationException($"Папка данных {path} — ссылка (reparse point); агент не запускается");
        if (requireOwner)
        {
            var owner = di.GetAccessControl().GetOwner(typeof(SecurityIdentifier)) as SecurityIdentifier;
            if (owner is null || (!owner.Equals(SystemSid) && !owner.Equals(AdminsSid)))
                throw new InvalidOperationException($"Папка данных {path} принадлежит не администратору ({owner}); удалите её и запустите агента снова");
        }
        di.SetAccessControl(sec);
    }
}
