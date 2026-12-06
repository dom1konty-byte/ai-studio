using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public class TileValidatorTests
{
    private static readonly FakeProbe P = MakeProbe();
    private static FakeProbe MakeProbe()
    {
        var p = new FakeProbe();
        p.Files.Add(@"C:\Games\a.exe"); p.Files.Add(@"C:\Games\a.lnk"); p.Files.Add(@"C:\Games\a.bat");
        p.Dirs.Add(@"C:\Docs");
        return p;
    }
    private static Tile T(string kind, string target, string id = "t1") => new() { Id = id, Name = "N", Kind = kind, Target = target };
    private static string? V(string kind, string target) => TileValidator.Validate(T(kind, target), P);

    [Theory]
    [InlineData("app", @"C:\Games\a.exe")] [InlineData("app", @"C:\Games\a.lnk")]
    [InlineData("steam", "steam://rungameid/570")] [InlineData("url", "http://a.b/c")] [InlineData("url", "https://example.com/x?y=1")]
    [InlineData("folder", @"C:\Docs")]
    public void Valid(string kind, string target) => Assert.Null(V(kind, target));

    [Theory]
    [InlineData("url", "javascript:alert(1)")] [InlineData("url", "file:///C:/Windows/System32/cmd.exe")]
    [InlineData("url", "ftp://example.com")] [InlineData("url", "data:text/html,hi")] [InlineData("url", "steam://install/570")]
    [InlineData("url", "//example.com")] [InlineData("url", "example.com")] [InlineData("url", "https://user:pw@example.com/")]
    [InlineData("url", "ms-msdt:/id x")] [InlineData("url", "\\\\host\\share")]
    public void BadUrl(string kind, string target) => Assert.NotNull(V(kind, target));

    [Theory]
    [InlineData("steam://install/570")] [InlineData("steam://rungameid/")] [InlineData("steam://rungameid/12a")]
    [InlineData("steam://rungameid/570 -applaunch")] [InlineData("steam://rungameid/570/../../x")] [InlineData("steam://run/570")]
    [InlineData("STEAM://rungameid/570x")] [InlineData("steam://rungameid/1234567890123")] [InlineData("http://rungameid/570")]
    [InlineData("steam://rungameid/570\n")]
    public void BadSteam(string target) => Assert.NotNull(V("steam", target));

    [Theory]
    [InlineData(@"C:\Games\a.bat")] [InlineData(@"C:\Games\missing.exe")] [InlineData(@"..\a.exe")] [InlineData(@"a.exe")]
    [InlineData(@"C:\Games\..\Games\a.exe")] [InlineData(@"\\host\share\a.exe")] [InlineData(@"C:\Games\a.exe:stream")]
    [InlineData(@"C:\Games\a.exe|calc")] [InlineData(@"C:\Docs")] [InlineData(@"C:\Games\a.exe.txt")]
    public void BadApp(string target) => Assert.NotNull(V("app", target));

    [Theory]
    [InlineData(@"C:\Missing")] [InlineData(@"C:\Docs\..")] [InlineData(@"Docs")] [InlineData(@"\\host\share")]
    public void BadFolder(string target) => Assert.NotNull(V("folder", target));

    [Theory]
    [InlineData("exe")] [InlineData("cmd")] [InlineData("")] [InlineData("APP")]
    public void UnknownKind(string kind) => Assert.NotNull(V(kind, @"C:\Games\a.exe"));

    [Theory]
    [InlineData("../x")] [InlineData("a/b")] [InlineData("")] [InlineData("a b")] [InlineData("a.b")]
    public void BadId(string id) => Assert.NotNull(TileValidator.Validate(T("steam", "steam://rungameid/1", id), P));

    [Fact] public void IdTooLong() => Assert.False(TileValidator.IsValidId(new string('a', 65)));
    [Fact] public void IdMaxOk() => Assert.True(TileValidator.IsValidId(new string('a', 64)));

    [Fact]
    public void IconMustBePng()
    {
        var t = T("steam", "steam://rungameid/1");
        t.IconPng = Convert.ToBase64String(new byte[] { 1, 2, 3, 4, 5, 6, 7, 8, 9 });
        Assert.NotNull(TileValidator.Validate(t, P));
        t.IconPng = "!!!notbase64";
        Assert.NotNull(TileValidator.Validate(t, P));
        t.IconPng = Convert.ToBase64String(new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0 });
        Assert.Null(TileValidator.Validate(t, P));
        t.IconPng = new string('A', TileValidator.MaxIconBase64Length + 4);
        Assert.NotNull(TileValidator.Validate(t, P));
    }
}

public class TileCatalogTests
{
    [Fact]
    public void ParseDropsBadTilesKeepsGood()
    {
        var p = new FakeProbe(); p.Dirs.Add(@"C:\Docs");
        var json = """
        {"version":1,"tiles":[
          {"id":"ok","name":"Docs","kind":"folder","target":"C:\\Docs"},
          {"id":"js","name":"X","kind":"url","target":"javascript:alert(1)"},
          {"id":"../x","name":"X","kind":"url","target":"https://a.b"},
          {"id":"ok","name":"Dup","kind":"url","target":"https://a.b"}
        ]}
        """;
        var r = TileCatalog.Parse(json, p);
        Assert.Single(r.Tiles);
        Assert.Equal(3, r.Errors.Count);
    }

    [Theory]
    [InlineData("{")] [InlineData("[]")] [InlineData("""{"version":2,"tiles":[]}""")] [InlineData("null")]
    public void BadFileGivesNoTiles(string json)
    {
        var r = TileCatalog.Parse(json, new FakeProbe());
        Assert.Empty(r.Tiles);
        Assert.NotEmpty(r.Errors);
    }

    [Fact]
    public void SaveAndLoadRoundtrip()
    {
        var path = Path.Combine(Path.GetTempPath(), "tiles-" + Guid.NewGuid() + ".json");
        try
        {
            var c = new TileCatalog(path, new FakeProbe());
            c.Replace(new[] { new Tile { Id = "a", Name = "Сайт", Kind = "url", Target = "https://example.com/" } });
            var c2 = new TileCatalog(path, new FakeProbe());
            var r = c2.Load();
            Assert.Empty(r.Errors);
            Assert.Equal("Сайт", c2.Find("a")!.Name);
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void ReplaceRejectsInvalid()
    {
        var c = new TileCatalog(null, new FakeProbe());
        Assert.Throws<ArgumentException>(() => c.Replace(new[] { new Tile { Id = "a", Name = "x", Kind = "url", Target = "file:///c:/x" } }));
        Assert.Throws<ArgumentException>(() => c.Replace(new[]
        {
            new Tile { Id = "a", Name = "x", Kind = "url", Target = "https://a.b" },
            new Tile { Id = "a", Name = "y", Kind = "url", Target = "https://a.b" },
        }));
    }
}

public class SteamParserTests
{
    [Fact]
    public void ParsesLibraryPaths()
    {
        var vdf = "\"libraryfolders\"\n{\n\t\"0\"\n\t{\n\t\t\"path\"\t\t\"C:\\\\Program Files (x86)\\\\Steam\"\n\t}\n\t\"1\"\n\t{\n\t\t\"path\"\t\t\"D:\\\\SteamLibrary\"\n\t}\n}";
        var p = SteamLibraryParser.ParseLibraryPaths(vdf);
        Assert.Equal(new[] { @"C:\Program Files (x86)\Steam", @"D:\SteamLibrary" }, p);
    }

    [Fact]
    public void ParsesManifest()
    {
        var acf = "\"AppState\"\n{\n\t\"appid\"\t\t\"570\"\n\t\"name\"\t\t\"Dota 2\"\n}";
        var g = SteamLibraryParser.ParseManifest(acf, "C:\\x")!;
        Assert.Equal("570", g.AppId);
        Assert.Equal("Dota 2", g.Name);
    }

    [Fact]
    public void SkipsServiceAppsAndGarbage()
    {
        Assert.Null(SteamLibraryParser.ParseManifest("\"appid\" \"228980\"\n\"name\" \"Steamworks Common Redistributables\"", "C:\\"));
        Assert.Null(SteamLibraryParser.ParseManifest("junk", "C:\\"));
        Assert.Null(SteamLibraryParser.ParseManifest("\"appid\" \"12abc\"\n\"name\" \"X\"", "C:\\"));
    }
}
