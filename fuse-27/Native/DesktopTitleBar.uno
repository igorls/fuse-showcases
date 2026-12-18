using Uno;
using Uno.UX;
using Fuse;
using Fuse.Elements;
using Fuse.Input;
using Fuse.Triggers.Actions;

// Wires the Windows custom-extended title bar to Uno.Platform.Window:
// enables extended client area, syncs IsMaximized on resize, and handles
// native drag-move, double-click maximize/restore, and right-click system menu.
public sealed class DesktopTitleBar : Behavior
{
    static readonly Selector _isMaximizedName = "IsMaximized";

    public Element DragArea { get; set; }

    Element _dragVisual;
    bool _isMaximized;
    double _lastLeftClickTime = -10.0;
    float2 _lastLeftClickPoint;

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
                window.Resized += OnWindowResized;
                SetIsMaximized(window.IsMaximized, null);
            }
            Uno.Platform.EventSources.MouseSource.PointerPressed += OnMousePressed;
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
            Uno.Platform.EventSources.MouseSource.PointerPressed -= OnMousePressed;
        }
        base.OnUnrooted();
    }

    public void Minimize()
    {
        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window != null)
                window.Minimize();
        }
    }

    public void ToggleMaximize()
    {
        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window != null)
                window.ToggleMaximize();
        }
    }

    public void Close()
    {
        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window != null)
                window.Close();
        }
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
            if (!args.IsPrimary)
                return;
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window == null)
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

    void OnMousePressed(object sender, Uno.Platform.PointerEventArgs args)
    {
        if defined(DOTNET && !MOBILE)
        {
            if (args.MouseButton != Uno.Platform.MouseButton.Right)
                return;
            var el = _dragVisual;
            if (el == null || !el.IsVisible || el.Viewport == null)
                return;

            var vp = el.Viewport;
            var density = vp.PixelsPerPoint > 0f ? vp.PixelsPerPoint : 1f;
            var winPt = args.Position / density;
            var local = el.WindowToLocal(winPt);
            if (local.X < 0 || local.Y < 0 || local.X > el.ActualSize.X || local.Y > el.ActualSize.Y)
                return;

            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window == null)
                return;

            window.ShowSystemMenu(int2((int)args.Position.X, (int)args.Position.Y));
            args.Handled = true;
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
