using System.Security.Cryptography;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

/// <summary>Ключи телефонов в devices.json под DPAPI LocalMachine (с «солью» приложения). Главная защита — права папки данных.</summary>
internal sealed class DpapiKeyProtector : IKeyProtector
{
    private const string Prefix = "dpapi:";
    internal static readonly byte[] Entropy = System.Text.Encoding.UTF8.GetBytes("PkPanel.devices.key.v1");

    public string Protect(byte[] key) =>
        Prefix + Convert.ToBase64String(ProtectedData.Protect(key, Entropy, DataProtectionScope.LocalMachine));

    public byte[]? Unprotect(string stored)
    {
        if (!stored.StartsWith(Prefix, StringComparison.Ordinal)) return null;
        try { return ProtectedData.Unprotect(Convert.FromBase64String(stored[Prefix.Length..]), Entropy, DataProtectionScope.LocalMachine); }
        catch (Exception e) when (e is CryptographicException or FormatException) { return null; }
    }
}
