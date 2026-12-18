using Uno;
using Uno.UX;
using Fuse;
using Fuse.Elements;
using Fuse.Input;
using Fuse.Triggers.Actions;

// Wires the Windows custom-extended title bar to Uno.Platform.Window:
// enables extended client area, sets initial studio window size, syncs IsMaximized,
// and handles native drag-move, double-click maximize/restore, and right-click system menu.
public sealed class DesktopTitleBar : Behavior
{
    static readonly Selector _isMaximizedName = "IsMaximized";

    public Element DragArea { get; set; }
    public float2 InitialSize { get; set; }

    Element _dragVisual;
    bool _isMaximized;
    double _lastLeftClickTime = -10.0;
    float2 _lastLeftClickPoint;
    static bool _sizedOnce;

    [UXOriginSetter("SetIsMaximized")]
    public bool IsMaximized
    {
        get { return _isMaximized; }
        set { SetIsMaximized(value, null); }
    }

    public void SetIsMaximized(bool value, IPropertyListener origin)
    {
        if (_isMaximized == value)
            return;
        _isMaximized = value;
        OnPropertyChanged(_isMaximizedName, origin);
    }

    protected override void OnRooted()
    {
        base.OnRooted();
        _dragVisual = DragArea ?? (Parent as Element);
        if (_dragVisual != null)
            Pointer.Pressed.AddHandler(_dragVisual, OnDragPressed);

        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window != null)
            {
                window.ExtendContentIntoTitleBar = true;
                if (!_sizedOnce && InitialSize.X > 0 && InitialSize.Y > 0)
                {
                    _sizedOnce = true;
                    var visual = Parent as Visual;
                    var density = visual != null && visual.Viewport != null && visual.Viewport.PixelsPerPoint > 0f
                        ? visual.Viewport.PixelsPerPoint : 1f;
                    window.ClientSize = int2((int)(InitialSize.X * density), (int)(InitialSize.Y * density));
                }
                window.Resized += OnWindowResized;
                SetIsMaximized(window.IsMaximized, null);
            }
        }
    }

    protected override void OnUnrooted()
    {
        if (_dragVisual != null)
        {
            Pointer.Pressed.RemoveHandler(_dragVisual, OnDragPressed);
            _dragVisual = null;
        }

        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window != null)
                window.Resized -= OnWindowResized;
        }
        base.OnUnrooted();
    }

    void OnWindowResized(object sender, EventArgs args)
    {
        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window != null)
                SetIsMaximized(window.IsMaximized, null);
        }
    }

    void OnDragPressed(object sender, Fuse.Input.PointerPressedArgs args)
    {
        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window == null)
                return;

            if (args.MouseButton == Uno.Platform.MouseButton.Right)
            {
                var vp = _dragVisual != null ? _dragVisual.Viewport : null;
                var density = vp != null && vp.PixelsPerPoint > 0f ? vp.PixelsPerPoint : 1f;
                window.ShowSystemMenu(int2((int)(args.WindowPoint.X * density), (int)(args.WindowPoint.Y * density)));
                args.IsHandled = true;
                return;
            }

            if (!args.IsPrimary)
                return;

            var now = Uno.Diagnostics.Clock.GetSeconds();
            var pt = args.WindowPoint;
            if (now - _lastLeftClickTime <= 0.4 && Vector.Length(pt - _lastLeftClickPoint) <= 4.0f)
            {
                _lastLeftClickTime = -10.0;
                window.ToggleMaximize();
            }
            else
            {
                _lastLeftClickTime = now;
                _lastLeftClickPoint = pt;
                window.BeginMove();
            }
            args.IsHandled = true;
        }
    }
}

public sealed class WindowMinimize : TriggerAction
{
    protected override void Perform(Node target)
    {
        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window != null)
                window.Minimize();
        }
    }
}

public sealed class WindowToggleMaximize : TriggerAction
{
    protected override void Perform(Node target)
    {
        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window != null)
                window.ToggleMaximize();
        }
    }
}

public sealed class WindowClose : TriggerAction
{
    protected override void Perform(Node target)
    {
        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window != null)
                window.Close();
        }
    }
}
