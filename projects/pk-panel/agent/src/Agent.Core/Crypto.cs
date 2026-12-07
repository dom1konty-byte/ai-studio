using System.Security.Cryptography;
using System.Text;

namespace PkPanel.Agent.Core;

/// <summary>
/// Крипто-соглашения протокола.
/// Токен — 32 случайных байта в base64url. Ключ HMAC = SHA-256(UTF-8 строки токена); агент хранит только его (base64url).
/// mac = lower-hex(HMAC-SHA256(ключ, UTF-8(сообщение))). Nonce — 16 случайных байт в lower-hex.
/// </summary>
public static class AgentCrypto
{
    public static string NewToken() => Base64Url(RandomNumberGenerator.GetBytes(32));
    public static string NewNonce() => Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant();
    public static string NewId() => Convert.ToHexString(RandomNumberGenerator.GetBytes(8)).ToLowerInvariant();

    public static byte[] KeyFromToken(string token) => SHA256.HashData(Encoding.UTF8.GetBytes(token));

    public static string Mac(byte[] key, string message) =>
        Convert.ToHexString(HMACSHA256.HashData(key, Encoding.UTF8.GetBytes(message))).ToLowerInvariant();

    /// <summary>
    /// Поле cb сообщения pair: lower-hex(HMAC-SHA256(ключ = UTF-8(PIN), данные = UTF-8(отпечаток))).
    /// Отпечаток — SHA-256 от DER (RawData) сертификата сервера, hex в нижнем регистре, без двоеточий (64 символа).
    /// </summary>
    public static string PairCallback(string pin, string certSha256Hex) =>
        Convert.ToHexString(HMACSHA256.HashData(Encoding.UTF8.GetBytes(pin), Encoding.UTF8.GetBytes(certSha256Hex.ToLowerInvariant()))).ToLowerInvariant();

    public static bool MacEquals(string a, string b) =>
        CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(a), Encoding.UTF8.GetBytes(b));

    public static string Base64Url(byte[] data) =>
        Convert.ToBase64String(data).TrimEnd('=').Replace('+', '-').Replace('/', '_');

    public static byte[]? FromBase64Url(string s)
    {
        try
        {
            var t = s.Replace('-', '+').Replace('_', '/');
            t = t.PadRight(t.Length + (4 - t.Length % 4) % 4, '=');
            return Convert.FromBase64String(t);
        }
        catch (FormatException) { return null; }
    }
}
