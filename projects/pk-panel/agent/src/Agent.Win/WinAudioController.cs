using NAudio.CoreAudioApi;
using PkPanel.Agent.Core;
using PkPanel.Agent.Win.Native;

namespace PkPanel.Agent.Win;

/// <summary>Громкость, mute и устройства вывода звука (NAudio + IPolicyConfig).</summary>
internal sealed class WinAudioController : IAudioController
{
    private readonly object _lock = new();

    public AudioState GetState()
    {
        lock (_lock)
        {
            try
            {
                using var en = new MMDeviceEnumerator();
                var devices = new List<AudioDevice>();
                foreach (var d in en.EnumerateAudioEndPoints(DataFlow.Render, DeviceState.Active))
                {
                    // Один сбойный драйвер не должен ронять весь список.
                    try { devices.Add(new AudioDevice(d.ID, d.FriendlyName)); }
                    catch (Exception) { /* устройство пропущено */ }
                    finally { d.Dispose(); }
                }

                string? current = null; int volume = 0; bool muted = false;
                if (en.HasDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia))
                {
                    using var def = en.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
                    current = def.ID;
                    volume = (int)Math.Round(def.AudioEndpointVolume.MasterVolumeLevelScalar * 100);
                    muted = def.AudioEndpointVolume.Mute;
                }
                return new AudioState(devices, current, Math.Clamp(volume, 0, 100), muted);
            }
            catch
            {
                return new AudioState(Array.Empty<AudioDevice>(), null, 0, false);
            }
        }
    }

    public void SetVolume(int percent)
    {
        lock (_lock)
        {
            using var en = new MMDeviceEnumerator();
            using var def = en.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
            def.AudioEndpointVolume.MasterVolumeLevelScalar = Math.Clamp(percent, 0, 100) / 100f;
        }
    }

    public void SetMuted(bool muted)
    {
        lock (_lock)
        {
            using var en = new MMDeviceEnumerator();
            using var def = en.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
            def.AudioEndpointVolume.Mute = muted;
        }
    }

    public void NextDevice()
    {
        var s = GetState();
        if (s.Devices.Count < 2) return;
        var i = s.Devices.ToList().FindIndex(d => d.Id == s.Current);
        SetDevice(s.Devices[(i + 1) % s.Devices.Count].Id);
    }

    public void SetDevice(string id)
    {
        // Страховка: ставим только устройство из текущего списка.
        if (!GetState().Devices.Any(d => d.Id == id)) throw new ArgumentException("неизвестное устройство");
        lock (_lock) { PolicyConfig.SetDefault(id); }
    }
}
