using System.Text.Json;
using System.Text.Json.Serialization;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

internal sealed class AgentSettings
{
    [JsonPropertyName("agentId")] public string AgentId { get; set; } = "";
    [JsonPropertyName("name")] public string Name { get; set; } = "";

    /// <summary>Репозиторий для «Студии» и обновлений, строго owner/name. Неверное значение игнорируется.</summary>
    [JsonPropertyName("studioRepo")] public string? StudioRepo { get; set; }

    [JsonIgnore] public string Repo => GhEndpoints.IsValidRepo(StudioRepo) ? StudioRepo! : GhEndpoints.DefaultRepo;

    public int Port => Discovery.TcpPort;

    public static AgentSettings LoadOrCreate()
    {
        AgentSettings? s = null;
        try
        {
            if (File.Exists(AppPaths.Settings))
                s = JsonSerializer.Deserialize<AgentSettings>(File.ReadAllText(AppPaths.Settings));
        }
        catch (Exception e) when (e is JsonException or IOException) { }

        var changed = false;
        s ??= new AgentSettings();
        if (string.IsNullOrWhiteSpace(s.AgentId)) { s.AgentId = Guid.NewGuid().ToString("N"); changed = true; }
        if (string.IsNullOrWhiteSpace(s.Name)) { s.Name = Environment.MachineName; changed = true; }
        if (changed)
        {
            AppPaths.Ensure();
            File.WriteAllText(AppPaths.Settings, JsonSerializer.Serialize(s, new JsonSerializerOptions { WriteIndented = true }));
        }
        return s;
    }
}
