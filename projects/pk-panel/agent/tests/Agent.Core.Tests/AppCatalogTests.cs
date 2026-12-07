using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public class StoreAppTests
{
    private const string Good = "SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify";

    [Theory]
    [InlineData(Good)]
    [InlineData("Microsoft.WindowsCalculator_8wekyb3d8bbwe!App")]
    [InlineData("5319275A.WhatsAppDesktop_cv1g1gvanyjgm!App")]
    public void ValidAumid(string a) { Assert.True(StoreAppRules.IsValidAumid(a)); }

    [Theory]
    [InlineData("")] [InlineData("notepad.exe")] [InlineData(@"C:\Windows\notepad.exe")]
    [InlineData("Microsoft.WindowsCalculator_8wekyb3d8bbwe")]        // нет «!»
    [InlineData("Microsoft.WindowsCalculator_8wekyb3d8bbw!App")]     // 12 символов издателя
    [InlineData("Microsoft.WindowsCalculator_8WEKYB3D8BBWE!App")]    // заглавные у издателя
    [InlineData("Microsoft.Calc_8wekyb3d8bbwe!App x")]               // пробел
    [InlineData("Microsoft.Calc_8wekyb3d8bbwe!App\n")]               // перевод строки
    [InlineData("Microsoft.Calc_8wekyb3d8bbwe!App\\..\\x")]
    [InlineData("shell:AppsFolder\\Microsoft.Calc_8wekyb3d8bbwe!App")]
    [InlineData("Microsoft.Calc_8wekyb3d8bbwe!App&calc")]
    [InlineData("Microsoft.Calc_8wekyb3d8bbwe!\"App")]
    [InlineData("_8wekyb3d8bbwe!App")] [InlineData("a_8wekyb3d8bbwe!")]
    public void InvalidAumid(string a) { Assert.False(StoreAppRules.IsValidAumid(a)); }

    [Fact]
    public void NullAndTooLong()
    {
        Assert.False(StoreAppRules.IsValidAumid(null));
        Assert.False(StoreAppRules.IsValidAumid(new string('a', 300) + "_8wekyb3d8bbwe!App"));
        Assert.Null(StoreAppRules.LaunchTarget("x"));
        Assert.Equal(@"shell:AppsFolder\" + Good, StoreAppRules.LaunchTarget(Good));
    }

    [Fact]
    public void StoreTileValidatesAndIsAlwaysAvailable()
    {
        var t = new Tile { Id = "t1", Name = "Spotify", Kind = TileKinds.Store, Target = Good };
        var probe = new FakeProbe();
        Assert.Null(TileValidator.Validate(t, probe));
        Assert.True(TileValidator.IsAvailable(t, probe));
        t.Target = "notepad.exe";
        Assert.NotNull(TileValidator.ValidateShape(t));
        t.Target = @"shell:AppsFolder\" + Good;
        Assert.NotNull(TileValidator.ValidateShape(t));
    }

    [Fact]
    public void StoreTileSurvivesJsonParse()
    {
        var r = TileCatalog.Parse("{\"version\":1,\"tiles\":[{\"id\":\"a\",\"name\":\"S\",\"kind\":\"store\",\"target\":\"" + Good + "\"},{\"id\":\"b\",\"name\":\"X\",\"kind\":\"store\",\"target\":\"calc.exe\"}]}");
        Assert.Single(r.Tiles);
        Assert.Single(r.Errors);
    }

    [Fact]
    public void FilterStoreApps_KeepsOnlyStoreFormat_NoDuplicates()
    {
        var res = AppCatalogLogic.FilterStoreApps(new[]
        {
            new StoreApp("Spotify", Good), new StoreApp("Spotify копия", Good),
            new StoreApp("Блокнот", @"C:\Windows\notepad.exe"), new StoreApp("Edge", "MSEdge"),
            new StoreApp("", "A.B_8wekyb3d8bbwe!App"), new StoreApp("Calc", "Microsoft.Calc_8wekyb3d8bbwe!App"),
        });
        Assert.Equal(new[] { "Calc", "Spotify" }, res.Select(a => a.Name));
    }
}

public class StartMenuTests
{
    private sealed class FakeFs : IStartMenuFs
    {
        public Dictionary<string, List<string>> Dirs = new(StringComparer.OrdinalIgnoreCase);
        public Dictionary<string, List<string>> Files = new(StringComparer.OrdinalIgnoreCase);
        public IEnumerable<string> SubDirectories(string d) => Dirs.GetValueOrDefault(d) ?? new();
        public IEnumerable<string> ShortcutFiles(string d) => Files.GetValueOrDefault(d) ?? new();
    }

    private sealed class FakeResolver : IShortcutResolver
    {
        public Dictionary<string, string?> Map = new(StringComparer.OrdinalIgnoreCase);
        public string? ResolveTarget(string l) => Map.GetValueOrDefault(l);
    }

    private const string Root = @"C:\ProgramData\Microsoft\Windows\Start Menu\Programs";
    private const string User = @"C:\Users\u\AppData\Roaming\Microsoft\Windows\Start Menu\Programs";

    [Fact]
    public void Collect_IsRecursive_AndLimitsDepth()
    {
        var fs = new FakeFs();
        fs.Files[Root] = new() { Root + @"\A.lnk", Root + @"\b.url" };
        fs.Dirs[Root] = new() { Root + @"\Sub" };
        fs.Files[Root + @"\Sub"] = new() { Root + @"\Sub\B.LNK" };
        var res = AppCatalogLogic.CollectShortcuts(new[] { Root, "" }, fs);
        Assert.Equal(new[] { Root + @"\A.lnk", Root + @"\Sub\B.LNK" }, res);

        var deep = new FakeFs();
        var d = Root;
        for (var i = 0; i < 20; i++) { var n = d + @"\d" + i; deep.Dirs[d] = new() { n }; deep.Files[n] = new() { n + @"\x.lnk" }; d = n; }
        Assert.Equal(AppCatalogLogic.MaxDepth, AppCatalogLogic.CollectShortcuts(new[] { Root }, deep).Count);
    }

    [Fact]
    public void Build_SkipsUninstallHelpDocs_AndDedupes()
    {
        var r = new FakeResolver();
        string L(string n, string? target) { var p = Root + @"\" + n + ".lnk"; r.Map[p] = target; return p; }
        var list = new[]
        {
            L("Steam", @"C:\Steam\steam.exe"),
            L("Uninstall Steam", @"C:\Steam\uninstall.exe"),
            L("Удалить Игру", @"C:\G\g.exe"),
            L("Удаление программы", @"C:\G\u.exe"),
            L("Удалённый рабочий стол", @"C:\Windows\mstsc.exe"),
            L("App Help", @"C:\A\a.exe"),
            L("Справка", @"C:\A\h.exe"),
            L("Readme", @"C:\A\readme.txt"),
            L("Manual", @"C:\A\manual.pdf"),
            L("Site", @"C:\A\site.url"),
            L("Doc", @"C:\A\doc.chm"),
            L("Notes", @"C:\A\n.txt"),
            L("Folder", @"C:\A\Folder"),
            L("Tool", @"C:\A\unins000.exe"),
            L("Helper Tool", @"C:\A\helper.exe"),
            L("Unknown", null),
        };
        var dup = User + @"\Steam.lnk"; r.Map[dup] = @"c:\steam\STEAM.exe";
        var res = AppCatalogLogic.BuildPrograms(list.Append(dup), r);
        Assert.Equal(new[] { "Helper Tool", "Steam", "Unknown", "Удалённый рабочий стол" }, res.Select(p => p.Name));
        Assert.Equal(Root + @"\Steam.lnk", res.First(p => p.Name == "Steam").LnkPath);
    }

    [Fact]
    public void Build_SameNameDifferentTarget_Kept_AndBadPathsDropped()
    {
        var r = new FakeResolver();
        r.Map[Root + @"\A.lnk"] = @"C:\x\a.exe"; r.Map[User + @"\A.lnk"] = @"C:\y\a.exe";
        var res = AppCatalogLogic.BuildPrograms(new[] { Root + @"\A.lnk", User + @"\A.lnk", @"\\host\share\B.lnk", @"C:\a\..\C.lnk", @"C:\ok\D.exe" }, r);
        Assert.Equal(2, res.Count);
    }

    [Fact]
    public void Build_ResolverFailureDoesNotBreakList()
    {
        var res = AppCatalogLogic.BuildPrograms(new[] { Root + @"\A.lnk" }, new ThrowingResolver());
        Assert.Single(res);
        Assert.Null(res[0].Target);
    }
    private sealed class ThrowingResolver : IShortcutResolver { public string? ResolveTarget(string l) => throw new InvalidOperationException(); }

    [Fact]
    public void Search_FiltersByNameIgnoringCase()
    {
        var items = new[] { "Spotify", "Steam", "Блокнот" };
        Assert.Equal(new[] { "Spotify", "Steam" }, AppCatalogLogic.Search(items, x => x, " S"));
        Assert.Equal(new[] { "Блокнот" }, AppCatalogLogic.Search(items, x => x, "БЛОК"));
        Assert.Equal(3, AppCatalogLogic.Search(items, x => x, "").Count);
    }
}
