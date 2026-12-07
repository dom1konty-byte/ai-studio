using System.Text.Json;
using System.Text.Json.Serialization;
using PkPanel.Agent.Core;

namespace PkPanel.Agent.Win;

internal sealed class AgentSettings
{
    [JsonPropertyName("agentId")] public string AgentId { get; set; } = "";
    [JsonPropertyName("name")] public string Name { get; set; } = "";

    /// <summary>Репозиторий только для «Студии» (сборки, этапы), строго owner/name. Неверное значение игнорируется. На обновления агента НЕ влияет (там репозиторий зашит в код).</summary>
    [JsonPropertyName("studioRepo")] public string? StudioRepo { get; set; }

    /// <summary>Показывать заголовки сессий Claude на телефоне. По умолчанию false: виден только проект.</summary>
    [JsonPropertyName("studioShowTitles")] public bool StudioShowTitles { get; set; }

    /// <summary>Аккаунты Claude Code (имя + папка конфигурации). Нет в файле — один «Основной» (%USERPROFILE%\.claude). Список только заменяется целиком (читают из других потоков).</summary>
    [JsonPropertyName("claudeAccounts")] public List<ClaudeAccountSetting>? ClaudeAccounts { get; set; }

    /// <summary>Ставить обновления агента сами, без вопроса (по умолчанию да). Источник и SHA-256 проверяются всегда.</summary>
    [JsonPropertyName("autoUpdate")] public bool AutoUpdate { get; set; } = true;

    public sealed class ClaudeAccountSetting
    {
        [JsonPropertyName("name")] public string Name { get; set; } = "";
        [JsonPropertyName("dir")] public string Dir { get; set; } = "";
    }

    [JsonIgnore]
    public IReadOnlyList<ClaudeAccount> Accounts =>
        ClaudeAccount.Normalize(ClaudeAccounts?.Select(a => new ClaudeAccount(a.Name, a.Dir)));

    public void SetAccounts(IEnumerable<ClaudeAccount> list) =>
        ClaudeAccounts = ClaudeAccount.Normalize(list).Select(a => new ClaudeAccountSetting { Name = a.Name, Dir = a.Dir }).ToList();

    public void Save()
    {
        AppPaths.Ensure();
        File.WriteAllText(AppPaths.Settings, JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true }));
    }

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
