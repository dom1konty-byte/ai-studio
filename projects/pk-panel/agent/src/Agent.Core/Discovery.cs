using System.Text.Json;

namespace PkPanel.Agent.Core;

public static class Discovery
{
    public const int UdpPort = 47801;
    public const int TcpPort = 47800;
    public const int ProtocolVersion = 1;
    public const string Request = "PKPANEL_DISCOVER 1";

    /// <summary>Ответ на поиск или null, если запрос не наш. Только agentId, имя ПК и порт: больше UDP никому не отдаёт.</summary>
    public static string? BuildReply(string? request, string agentId, string name, int port)
    {
        if (request is null || request.Length > 64 || request.Trim() != Request) return null;
        return JsonSerializer.Serialize(new { agentId, name, port });
    }
}
