using Uno;
using Uno.Platform;
using Uno.UX;
using Fuse;
using Fuse.Elements;
using Fuse.Input;

// Draggable splitter handle for resizable desktop split panes (DockPanel / Grid).
// Resizes Target's Width (Axis="Horizontal") or Height (Axis="Vertical") smoothly at 240 fps.
public sealed class SplitHandle : Behavior
{
    public Element Target { get; set; }
    public string Axis { get; set; }
    public float MinSize { get; set; }
    public float MaxSize { get; set; }
    public float DefaultSize { get; set; }
    public bool Invert { get; set; }

    Element _handle;
    int _pointIndex = -1;
    float2 _startWinPt;
    float _startExtent;
    double _lastClickTime = -10.0;

    public SplitHandle()
    {
        Axis = "Horizontal";
        MinSize = 180f;
        MaxSize = 900f;
        DefaultSize = 420f;
    }

    bool IsVertical { get { return Axis == "Vertical"; } }

    protected override void OnRooted()
    {
        base.OnRooted();
        _handle = Parent as Element;
        if (_handle != null)
        {
            Pointer.Pressed.AddHandler(_handle, OnPressed);
            Pointer.Moved.AddHandler(_handle, OnMoved);
            Pointer.Released.AddHandler(_handle, OnReleased);
            Pointer.Entered.AddHandler(_handle, OnEntered);
            Pointer.Left.AddHandler(_handle, OnLeft);
        }
    }

    protected override void OnUnrooted()
    {
        if (_handle != null)
        {
            Pointer.Pressed.RemoveHandler(_handle, OnPressed);
            Pointer.Moved.RemoveHandler(_handle, OnMoved);
            Pointer.Released.RemoveHandler(_handle, OnReleased);
            Pointer.Entered.RemoveHandler(_handle, OnEntered);
            Pointer.Left.RemoveHandler(_handle, OnLeft);
            _handle = null;
        }
        _pointIndex = -1;
        base.OnUnrooted();
    }

    PointerCursor ResizeCursor
    {
        get { return IsVertical ? PointerCursor.ResizeSouth : PointerCursor.ResizeEast; }
    }

    void OnEntered(object sender, PointerEnteredArgs args)
    {
        DesktopCursor.ApplyCursor(ResizeCursor);
    }

    void OnLeft(object sender, PointerLeftArgs args)
    {
        if (_pointIndex == -1)
            DesktopCursor.ApplyCursor(PointerCursor.Default);
    }

    void OnPressed(object sender, PointerPressedArgs args)
    {
        if (!args.IsPrimary || Target == null || _pointIndex != -1)
            return;

        var now = Uno.Diagnostics.Clock.GetSeconds();
        if (now - _lastClickTime <= 0.35 && DefaultSize > 0)
        {
            _lastClickTime = -10.0;
            ApplySize(Math.Clamp(DefaultSize, MinSize, MaxSize));
            args.IsHandled = true;
            return;
        }
        _lastClickTime = now;

        if (!args.TryHardCapture(this, OnLostCapture))
            return;

        _pointIndex = args.PointIndex;
        _startWinPt = args.WindowPoint;
        _startExtent = IsVertical ? Target.ActualSize.Y : Target.ActualSize.X;
        DesktopCursor.ApplyCursor(ResizeCursor);
        args.IsHandled = true;
    }

    void OnMoved(object sender, PointerMovedArgs args)
    {
        if (args.PointIndex != _pointIndex || Target == null)
            return;

        var delta = IsVertical
            ? (args.WindowPoint.Y - _startWinPt.Y)
            : (args.WindowPoint.X - _startWinPt.X);
        if (Invert) delta = -delta;
        var next = Math.Clamp(_startExtent + delta, MinSize, MaxSize);
        ApplySize(next);
        args.IsHandled = true;
    }

    void OnReleased(object sender, PointerReleasedArgs args)
    {
        if (args.PointIndex != _pointIndex)
            return;
        args.ReleaseCapture(this);
        _pointIndex = -1;
        DesktopCursor.ApplyCursor(PointerCursor.Default);
        args.IsHandled = true;
    }

    void OnLostCapture()
    {
        _pointIndex = -1;
        DesktopCursor.ApplyCursor(PointerCursor.Default);
    }

    void ApplySize(float pts)
    {
        if (Target == null) return;
        if (IsVertical)
            Target.Height = Size.Points(pts);
        else
            Target.Width = Size.Points(pts);
    }
}
