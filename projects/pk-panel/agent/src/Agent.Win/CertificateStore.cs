using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

/// <summary>
/// Самоподписанный сертификат агента. cert.pfx лежит в папке данных (только SYSTEM и администраторы) и защищён DPAPI LocalMachine.
/// Старый файл (DPAPI CurrentUser, из %APPDATA%) читается и сразу перезаписывается в новом формате: отпечаток не меняется.
/// </summary>
internal static class CertificateStore
{
    public static X509Certificate2 LoadOrCreate(IAgentLog log)
    {
        AppPaths.Ensure();
        if (File.Exists(AppPaths.Cert))
        {
            try
            {
                var raw = File.ReadAllBytes(AppPaths.Cert);
                var legacy = false;
                byte[] pfx;
                try { pfx = ProtectedData.Unprotect(raw, DpapiKeyProtector.Entropy, DataProtectionScope.LocalMachine); }
                catch (CryptographicException)
                {
                    pfx = ProtectedData.Unprotect(raw, null, DataProtectionScope.CurrentUser);
                    legacy = true;
                }
                var cert = X509CertificateLoader.LoadPkcs12(pfx, null, X509KeyStorageFlags.Exportable);
                if (cert.NotAfter > DateTime.Now.AddDays(30))
                {
                    if (legacy) { SaveProtected(pfx); log.Info("cert.pfx переведён в защиту LocalMachine"); }
                    return cert;
                }
                log.Warn("Сертификат скоро истечёт, создаю новый (телефоны нужно будет подключить заново)");
                cert.Dispose();
            }
            catch (Exception e)
            {
                log.Warn("cert.pfx не читается, создаю новый: " + e.Message);
            }
        }
        return Create(log);
    }

    private static X509Certificate2 Create(IAgentLog log)
    {
        using var rsa = RSA.Create(2048);
        var req = new CertificateRequest("CN=PkPanel Agent", rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        req.CertificateExtensions.Add(new X509BasicConstraintsExtension(false, false, 0, true));
        req.CertificateExtensions.Add(new X509KeyUsageExtension(X509KeyUsageFlags.DigitalSignature | X509KeyUsageFlags.KeyEncipherment, true));
        req.CertificateExtensions.Add(new X509EnhancedKeyUsageExtension(new OidCollection { new Oid("1.3.6.1.5.5.7.3.1") }, false));
        var san = new SubjectAlternativeNameBuilder();
        san.AddDnsName("localhost");
        try { san.AddDnsName(Environment.MachineName); } catch { }
        req.CertificateExtensions.Add(san.Build());

        using var tmp = req.CreateSelfSigned(DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddYears(10));
        var pfxBytes = tmp.Export(X509ContentType.Pfx);
        SaveProtected(pfxBytes);
        log.Info("Создан новый сертификат, отпечаток " + Fingerprint(tmp));
        // Перечитываем из PFX: у ключа, созданного в памяти, Kestrel/SChannel на Windows может не работать.
        return X509CertificateLoader.LoadPkcs12(pfxBytes, null, X509KeyStorageFlags.Exportable);
    }

    private static void SaveProtected(byte[] pfx) =>
        File.WriteAllBytes(AppPaths.Cert, ProtectedData.Protect(pfx, DpapiKeyProtector.Entropy, DataProtectionScope.LocalMachine));

    /// <summary>SHA-256 от DER-кода сертификата, hex в верхнем регистре, без разделителей (для показа человеку).</summary>
    public static string Fingerprint(X509Certificate2 cert) => Convert.ToHexString(SHA256.HashData(cert.RawData));

    /// <summary>
    /// Отпечаток в формате протокола (поле cb в pair): SHA-256 от DER (RawData), hex в НИЖНЕМ регистре, без двоеточий, 64 символа.
    /// </summary>
    public static string FingerprintLower(X509Certificate2 cert) => Fingerprint(cert).ToLowerInvariant();

    public static string Pretty(string hex) =>
        string.Join(":", Enumerable.Range(0, hex.Length / 2).Select(i => hex.Substring(i * 2, 2)));
}
