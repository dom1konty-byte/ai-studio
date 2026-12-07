using System.Net;
using System.Text.Json;
using PkPanel.Agent.Core;

namespace Agent.Core.Tests;

public sealed class FakeTime : TimeProvider
{
    private DateTimeOffset _now = new(2026, 1, 1, 12, 0, 0, TimeSpan.Zero);
    public override DateTimeOffset GetUtcNow() => _now;
    public void Advance(TimeSpan t) => _now += t;
}

public sealed class ListLog : IAgentLog
{
    public List<string> Lines { get; } = new();
    public void Info(string m) => Lines.Add("I " + m);
    public void Warn(string m) => Lines.Add("W " + m);
}

public sealed class FakeProbe : IFileProbe
{
    public HashSet<string> Files { get; } = new(StringComparer.OrdinalIgnoreCase);
    public HashSet<string> Dirs { get; } = new(StringComparer.OrdinalIgnoreCase);
    public bool FileExists(string p) => Files.Contains(p);
    public bool DirectoryExists(string p) => Dirs.Contains(p);
}

public sealed class FakeAudio : IAudioController
{
    public List<AudioDevice> Devices { get; } = new() { new("dev1", "Колонки"), new("dev2", "Наушники") };
    public string Current = "dev1";
    public int Volume = 30;
    public bool Muted;
    public List<string> Calls { get; } = new();
    public AudioState GetState() => new(Devices.ToList(), Current, Volume, Muted);
    public void SetVolume(int p) { Volume = p; Calls.Add("vol:" + p); }
    public void SetMuted(bool m) { Muted = m; Calls.Add("mute:" + m); }
    public void NextDevice() { Current = Current == "dev1" ? "dev2" : "dev1"; Calls.Add("next"); }
    public void SetDevice(string id) { Current = id; Calls.Add("set:" + id); }
}

public sealed class FakePower : IPowerController
{
    public List<string> Calls { get; } = new();
    public void Lock() => Calls.Add("lock");
    public void Sleep() => Calls.Add("sleep");
    public void Shutdown() => Calls.Add("shutdown");
}

public sealed class FakeLauncher : ITileLauncher
{
    public List<Tile> Opened { get; } = new();
    public void Open(Tile t) => Opened.Add(t);
}

public sealed class Env
{
    public FakeTime Time = new();
    public ListLog Log = new();
    public FakeProbe Probe = new();
    public FakeAudio Audio = new();
    public FakePower Power = new();
    public FakeLauncher Launcher = new();
    public PinManager Pin;
    public DeviceStore Devices;
    public AuthLimiter Limiter;
    public ConfirmationManager Confirm;
    public TileCatalog Tiles;
    public AgentContext Ctx;

    public const string CertHex = "abababababababababababababababababababababababababababababababab";
    public static string Cb(string pin) => AgentCrypto.PairCallback(pin, CertHex);

    public Env()
    {
        Pin = new PinManager(Time);
        Devices = new DeviceStore(null, Time, Log);
        Limiter = new AuthLimiter(Time);
        Confirm = new ConfirmationManager(Time);
        Probe.Files.Add(@"C:\Games\game.exe");
        Probe.Dirs.Add(@"C:\Docs");
        Tiles = new TileCatalog(null, Probe, Log);
        Tiles.Replace(new[]
        {
            new Tile { Id = "game", Name = "Игра", Kind = "app", Target = @"C:\Games\game.exe" },
            new Tile { Id = "dota", Name = "Dota", Kind = "steam", Target = "steam://rungameid/570" },
            new Tile { Id = "site", Name = "Сайт", Kind = "url", Target = "https://example.com/" },
            new Tile { Id = "docs", Name = "Документы", Kind = "folder", Target = @"C:\Docs" },
        });
        Ctx = new AgentContext
        {
            AgentName = "TEST-PC", AgentVersion = "1.0.0", Pin = Pin, Devices = Devices, Limiter = Limiter,
            Confirmations = Confirm, Tiles = Tiles, Audio = Audio, Power = Power, Launcher = Launcher, Log = Log, Time = Time, CertSha256Hex = CertHex,
        };
    }

    public ProtocolSession NewSession(string ip = "192.168.1.50") => new(Ctx, IPAddress.Parse(ip));

    /// <summary>Сопрягает телефон и возвращает токен.</summary>
    public string PairToken(string name = "Phone")
    {
        var s = NewSession();
        s.Start();
        var pin = Pin.Open();
        var o = s.Handle($$"""{"t":"pair","pin":"{{pin}}","cb":"{{Env.Cb(pin)}}","device":"{{name}}"}""");
        return JsonDocument.Parse(o.Messages[0]).RootElement.GetProperty("token").GetString()!;
    }

    /// <summary>Новая сессия, вошедшая по токену.</summary>
    public ProtocolSession Login(string token, string ip = "192.168.1.50")
    {
        var s = NewSession(ip);
        var hello = JsonDocument.Parse(s.Start().Messages[0]).RootElement;
        var nonce = hello.GetProperty("nonce").GetString()!;
        var mac = AgentCrypto.Mac(AgentCrypto.KeyFromToken(token), nonce);
        var o = s.Handle($$"""{"t":"auth","device":"x","mac":"{{mac}}"}""");
        Assert.Equal("authed", Type(o.Messages[0]));
        return s;
    }

    public static string Type(string json) => JsonDocument.Parse(json).RootElement.GetProperty("t").GetString()!;
    public static JsonElement J(string json) => JsonDocument.Parse(json).RootElement.Clone();
}
