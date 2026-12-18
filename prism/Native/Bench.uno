using Uno;
using Fuse;
using Fuse.Triggers.Actions;

// Live frame rate & worst-frame-time badge for the PRISM title bar.
public sealed class FrameMeter : Fuse.Controls.Text
{
    int _frames;
    double _elapsed, _peak;

    protected override void OnRooted()
    {
        base.OnRooted();
        Value = "240 fps";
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
        if (_elapsed < 0.5) return;
        var fps = (int)Math.Round(_frames / _elapsed);
        var peakMs = (int)Math.Round(_peak * 1000.0);
        Value = fps.ToString() + " fps · " + peakMs.ToString() + " ms";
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
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window == null) return;
            var visual = target as Visual;
            var density = visual != null && visual.Viewport != null ? visual.Viewport.PixelsPerPoint : 1f;
            window.ClientSize = (int2)(Points * density);
        }
    }
}
