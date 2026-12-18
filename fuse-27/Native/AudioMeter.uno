using Uno;
using Uno.IO;

// Reads pre-extracted 60 Hz 4-band FFT spectral envelopes (bass, mid, treble, beat)
// from Music/Fuse27.bands with zero per-frame allocation.
public static class AudioMeter
{
    const uint Magic = 0x46323742u;
    const int HeaderBytes = 8;

    static byte[] _data;
    static int _fps;
    static int _channels;
    static int _frames;
    static bool _loaded;
    static float4 _raw;

    public static float4 Raw { get { return _raw; } }

    static void EnsureLoaded()
    {
        if (_loaded) return;
        _loaded = true;
        try
        {
            var bytes = Bundle.Get("DemoApp").GetFile("Music/Fuse27.bands").ReadAllBytes();
            if (bytes == null || bytes.Length < HeaderBytes) return;
            uint magic = (uint)bytes[0]
                | ((uint)bytes[1] << 8)
                | ((uint)bytes[2] << 16)
                | ((uint)bytes[3] << 24);
            if (magic != Magic) return;
            int fps = bytes[4] | (bytes[5] << 8);
            int channels = bytes[6] | (bytes[7] << 8);
            if (fps <= 0 || channels < 4) return;
            int frames = (bytes.Length - HeaderBytes) / channels;
            if (frames <= 0) return;
            _data = bytes;
            _fps = fps;
            _channels = channels;
            _frames = frames;
        }
        catch (Exception)
        {
            _data = null;
        }
    }

    public static void Update(double positionSeconds, bool playing, float volume)
    {
        if (!playing || volume <= 0.001f)
        {
            _raw = float4(0);
            return;
        }

        EnsureLoaded();
        if (_data == null || _frames <= 0)
        {
            _raw = float4(0);
            return;
        }

        double fPos = positionSeconds * _fps;
        if (fPos <= 0.0) fPos = 0.0;
        int i0 = (int)fPos;
        if (i0 >= _frames) i0 = _frames - 1;
        int i1 = i0 + 1 < _frames ? i0 + 1 : i0;
        float frac = (float)(fPos - (double)i0);
        if (frac < 0f) frac = 0f;
        else if (frac > 1f) frac = 1f;

        int o0 = HeaderBytes + i0 * _channels;
        int o1 = HeaderBytes + i1 * _channels;
        const float inv = 1f / 255f;

        // Perceptual loudness scale so default 35% gain still drives expressive motion
        // while volume 0..1 smoothly scales reactivity from calm to full punch.
        float gain = Math.Pow(Math.Clamp(volume, 0f, 1f), 0.4f);
        float b = ((_data[o0 + 0] + (_data[o1 + 0] - _data[o0 + 0]) * frac) * inv) * gain;
        float m = ((_data[o0 + 1] + (_data[o1 + 1] - _data[o0 + 1]) * frac) * inv) * gain;
        float t = ((_data[o0 + 2] + (_data[o1 + 2] - _data[o0 + 2]) * frac) * inv) * gain;
        float k = ((_data[o0 + 3] + (_data[o1 + 3] - _data[o0 + 3]) * frac) * inv) * gain;
        _raw = float4(b, m, t, k);
    }
}
