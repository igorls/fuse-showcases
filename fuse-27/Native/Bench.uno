using Uno;
using Fuse;
using Fuse.Triggers.Actions;

// Measured update cadence, independent of the preview dashboard's GL stats.
public sealed class FrameMeter : Fuse.Controls.Text
{
    int _frames;
    double _elapsed, _peak;
    protected override void OnRooted()
    {
        base.OnRooted();
        Value = "Sampling frames…";
        _frames = 0;
        _elapsed = _peak = 0;
        UpdateManager.AddAction(Measure);
    }
    void Measure()
    {
        var dt = Time.FrameInterval;
        _elapsed += dt;
        if (dt > _peak) _peak = dt;
        _frames++;
        if (_elapsed < 1.0) return;
        Value = ((int)Math.Round(_frames / _elapsed)).ToString() + " fps    /    " +
            ((int)Math.Round(_peak * 1000.0)).ToString() + " ms peak";
        _frames = 0;
        _elapsed = _peak = 0;
    }
    protected override void OnUnrooted()
    {
        UpdateManager.RemoveAction(Measure);
        base.OnUnrooted();
    }
}

public sealed class SizeWindow : TriggerAction
{
    public float2 Points { get; set; }
    protected override void Perform(Node target)
    {
        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current.Window;
            var visual = target as Visual;
            var density = visual != null ? visual.Viewport.PixelsPerPoint : 1f;
            window.ClientSize = (int2)(Points * density);
        }
    }
}

// Keep per-frame media changes off the JavaScript bridge. Only lay out a new
// label when the whole second changes.
public sealed class PlayClock : Fuse.Controls.Text
{
    int _elapsed = -1;
    int _length = -1;
    public double Elapsed
    {
        get { return (double)_elapsed; }
        set { var seconds = (int)value; if (_elapsed != seconds) { _elapsed = seconds; Refresh(); } }
    }
    public double Length
    {
        get { return (double)_length; }
        set { var seconds = (int)Math.Round(value); if (_length != seconds) { _length = seconds; Refresh(); } }
    }
    string Stamp(int seconds)
    {
        if (seconds < 0) seconds = 0;
        return (seconds / 60).ToString() + ":" + ((seconds % 60 < 10) ? "0" : "") + (seconds % 60).ToString();
    }
    void Refresh()
    {
        Value = Stamp(_elapsed) + "  /  " + Stamp(_length);
    }
}
