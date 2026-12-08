using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public class UpdateTests
{
    private const string Repo = "dom1konty-byte/ai-studio";

    private static string Rel(string tag, bool draft = false, bool prerelease = true, string setup = "setup.exe", bool sha = true, string host = "https://github.com", string repo = Repo)
    {
        var url = $"{host}/{repo}/releases/download/{tag}/";
        var shaAsset = sha ? $$""",{"name":"{{setup}}.sha256","size":90,"browser_download_url":"{{url}}{{setup}}.sha256"}""" : "";
        return $$"""{"tag_name":"{{tag}}","draft":{{draft.ToString().ToLower()}},"prerelease":{{prerelease.ToString().ToLower()}},"assets":[{"name":"{{setup}}","size":12345,"browser_download_url":"{{url}}{{setup}}"}{{shaAsset}}]}""";
    }

    private static string List(params string[] rels) => "[" + string.Join(",", rels) + "]";

    [Theory]
    [InlineData("pk-panel-agent-v1.2.3", "1.2.3")] [InlineData("pk-panel-agent-v10.0.12", "10.0.12")]
    [InlineData("pk-panel-agent-v1.2", null)] [InlineData("v1.2.3", null)] [InlineData("pk-panel-agent-v1.2.3-beta", null)]
    [InlineData("pk-panel-agent-v1.2.3\n", null)] [InlineData("xpk-panel-agent-v1.2.3", null)] [InlineData("", null)] [InlineData(null, null)]
    [InlineData("pk-panel-agent-v99999.0.0", null)]
    [InlineData("pk-panel-v80", "1.0.80")] [InlineData("pk-panel-v", null)] [InlineData("pk-panel-v1.2", null)]
    [InlineData("pk-panel-app-v80", null)] [InlineData("pk-panel-v80\n", null)] [InlineData("pk-panel-test", null)]
    public void TagParsing(string? tag, string? expected) => Assert.Equal(expected, AgentUpdates.ParseTag(tag)?.ToString());

    [Fact]
    public void VersionComparison()
    {
        Assert.True(AgentUpdates.IsNewer(new Version(1, 0, 1), new Version(1, 0, 0)));
        Assert.True(AgentUpdates.IsNewer(new Version(1, 10, 0), new Version(1, 9, 9)));
        Assert.True(AgentUpdates.IsNewer(new Version(2, 0, 0), new Version(1, 99, 99)));
        Assert.False(AgentUpdates.IsNewer(new Version(1, 0, 0), new Version(1, 0, 0)));
        Assert.False(AgentUpdates.IsNewer(new Version(1, 0, 0), new Version(1, 0, 1)));
        Assert.False(AgentUpdates.IsNewer(new Version(1, 0), new Version(1, 0, 0)));
    }

    [Theory]
    [InlineData("1.0.0", "1.0.0")] [InlineData("1.2.3+abc", "1.2.3")] [InlineData("1.2.3-beta", "1.2.3")] [InlineData("1.2", "1.2.0")] [InlineData("мусор", null)] [InlineData(null, null)]
    public void AgentVersionParsing(string? v, string? expected) => Assert.Equal(expected, AgentUpdates.ParseVersion(v)?.ToString());

    [Fact]
    public void PicksHighestNewerVersion()
    {
        var json = List(Rel("pk-panel-agent-v1.0.1"), Rel("pk-panel-agent-v1.2.0"), Rel("pk-panel-agent-v1.1.5"), Rel("pk-panel-agent-v0.9.0"));
        var o = AgentUpdates.PickLatest(json, new Version(1, 0, 0), Repo)!;
        Assert.Equal(new Version(1, 2, 0), o.Version);
        Assert.Equal("pk-panel-agent-v1.2.0", o.Tag);
        Assert.EndsWith("/setup.exe", o.InstallerUrl.AbsolutePath);
        Assert.EndsWith("/setup.exe.sha256", o.ShaUrl.AbsolutePath);
        Assert.Equal(12345, o.Size);
    }

    [Fact]
    public void NothingNewerIsNull() =>
        Assert.Null(AgentUpdates.PickLatest(List(Rel("pk-panel-agent-v1.0.0")), new Version(1, 0, 0), Repo));

    [Fact]
    public void IgnoresForeignTagsAndDrafts()
    {
        var json = List(Rel("v9.9.9"), Rel("pk-panel-v5.0.0"), Rel("pk-panel-agent-v3.0.0", draft: true));
        Assert.Null(AgentUpdates.PickLatest(json, new Version(1, 0, 0), Repo));
    }

    [Fact]
    public void RequiresShaAndInstaller()
    {
        Assert.Null(AgentUpdates.PickLatest(List(Rel("pk-panel-agent-v2.0.0", sha: false)), new Version(1, 0, 0), Repo));
        Assert.Null(AgentUpdates.PickLatest(List(Rel("pk-panel-agent-v2.0.0", setup: "tool.zip")), new Version(1, 0, 0), Repo));
        Assert.NotNull(AgentUpdates.PickLatest(List(Rel("pk-panel-agent-v2.0.0", setup: "PkPanelAgent-Setup-2.0.0.exe")), new Version(1, 0, 0), Repo));
    }

    [Fact]
    public void RejectsForeignHostsAndForeignRepoPaths()
    {
        Assert.Null(AgentUpdates.PickLatest(List(Rel("pk-panel-agent-v2.0.0", host: "https://evil.example")), new Version(1, 0, 0), Repo));
        Assert.Null(AgentUpdates.PickLatest(List(Rel("pk-panel-agent-v2.0.0", host: "http://github.com")), new Version(1, 0, 0), Repo));
        Assert.Null(AgentUpdates.PickLatest(List(Rel("pk-panel-agent-v2.0.0", repo: "evil/repo")), new Version(1, 0, 0), Repo));
    }

    [Theory]
    [InlineData("not json")] [InlineData("{}")] [InlineData("[1,2]")] [InlineData("")]
    public void BadJsonIsNull(string json) => Assert.Null(AgentUpdates.PickLatest(json, new Version(1, 0, 0), Repo));

    [Fact]
    public void BadRepoIsNull() =>
        Assert.Null(AgentUpdates.PickLatest(List(Rel("pk-panel-agent-v2.0.0")), new Version(1, 0, 0), "bad"));

    [Theory]
    [InlineData("https://github.com/a/b/x", true)]
    [InlineData("https://objects.githubusercontent.com/github-production-release-asset/1", true)]
    [InlineData("https://release-assets.githubusercontent.com/x", true)]
    [InlineData("https://GITHUB.com/a", true)]
    [InlineData("http://github.com/a", false)]
    [InlineData("https://github.com.evil.com/a", false)]
    [InlineData("https://evilgithub.com/a", false)]
    [InlineData("https://githubusercontent.com/a", false)]
    [InlineData("https://user:pw@github.com/a", false)]
    [InlineData("https://github.com:8443/a", false)]
    [InlineData("ftp://github.com/a", false)]
    [InlineData("https://127.0.0.1/a", false)]
    public void DownloadHostPolicy(string url, bool ok) => Assert.Equal(ok, AgentUpdates.IsAllowedHost(new Uri(url)));

    [Fact]
    public void NullUriNotAllowed() => Assert.False(AgentUpdates.IsAllowedHost(null));

    [Fact]
    public void HourlySchedule()
    {
        var now = new DateTimeOffset(2026, 12, 6, 12, 0, 0, TimeSpan.Zero);
        Assert.True(AgentUpdates.IsDue(null, now));
        Assert.False(AgentUpdates.IsDue(now.AddMinutes(-30), now));
        Assert.True(AgentUpdates.IsDue(now.AddHours(-1), now));
        Assert.True(AgentUpdates.IsDue(now.AddDays(-3), now));
        Assert.True(AgentUpdates.IsDue(now.AddDays(3), now)); // часы переведены назад: не застрять навсегда
    }

    [Theory]
    [InlineData("ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789  setup.exe\n", "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789")]
    [InlineData("\uFEFFabcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789", "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789")]
    [InlineData("\n\nabcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789 *setup.exe", "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789")]
    [InlineData("abc", null)] [InlineData("", null)] [InlineData("zzzzzz0123456789abcdef0123456789abcdef0123456789abcdef0123456789", null)]
    public void Sha256File(string text, string? expected) => Assert.Equal(expected, AgentUpdates.ParseSha256(text));

    [Fact]
    public void CombinedReleaseIsPickedOverOldAgentRelease()
    {
        const string repo = "dom1konty-byte/ai-studio";
        var json = List(Rel("pk-panel-agent-v1.0.77"), Rel("pk-panel-v80", setup: "PkPanelAgent-Setup.exe"));
        var offer = AgentUpdates.PickLatest(json, new Version(1, 0, 77), repo);
        Assert.NotNull(offer);
        Assert.Equal(new Version(1, 0, 80), offer!.Version);
    }
}
