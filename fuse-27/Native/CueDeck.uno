using Uno;
using Uno.UX;
using Fuse;
using Fuse.Controls;

// Keep one media decoder open. UX exposes only the current excerpt, including
// a relative seek bar and clock. Every cue starts on an IDR frame.
public sealed class CueDeck : Behavior
{
    public Video Player { get; set; }
    public RangeControl Seek { get; set; }
    public PlayClock Clock { get; set; }
    public double Length { get; set; }
    public bool Playing { get; set; }

    double _start, _fraction;
    bool _pending, _writing;
    public double Start
    {
        get { return _start; }
        set
        {
            if (_start == value) return;
            _start = value;
            _fraction = 0;
            _pending = true;
        }
    }
    protected override void OnRooted()
    {
        base.OnRooted();
        Seek.ValueChanged += OnSeek;
        _pending = true;
        UpdateManager.AddAction(UpdateCue);
    }
    protected override void OnUnrooted()
    {
        UpdateManager.RemoveAction(UpdateCue);
        Seek.ValueChanged -= OnSeek;
        AudioMeter.Update(0.0, false, 0f);
        base.OnUnrooted();
    }
    void OnSeek(object sender, ValueChangedArgs<double> args)
    {
        if (_writing || Length <= 0) return;
        _fraction = Math.Clamp(Seek.Value, 0.0, .999);
        _pending = true;
    }
    void UpdateCue()
    {
        if (Player == null || Player.Duration < 1 || Length < 1)
        {
            AudioMeter.Update(0.0, false, 0f);
            return;
        }
        var t = Player.Position - Start;
        if (_pending)
        {
            t = _fraction * Length;
            Player.Position = Start + t;
            _pending = false;
        }
        else if (t >= Length || t < -.08)
        {
            t = 0;
            Player.Position = Start;
        }
        _writing = true;
        Seek.Value = Math.Clamp(t / Length, 0.0, 1.0);
        _writing = false;
        Clock.Elapsed = Math.Max(0.0, t);
        Clock.Length = Length;
        AudioMeter.Update(Start + Math.Max(0.0, t), Playing, Player.Volume);
    }
}
