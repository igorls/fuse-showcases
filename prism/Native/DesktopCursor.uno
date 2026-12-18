using Uno;
using Uno.Platform;
using Fuse;
using Fuse.Elements;
using Fuse.Input;

// Sets the native OS desktop cursor while hovering an element.
// Uses pr/win-cursor-fixes (ResizeEast/ResizeSouth map to real WinForms SizeWE/SizeNS).
public sealed class DesktopCursor : Behavior
{
    PointerCursor _cursor = PointerCursor.Pointer;
    bool _hovering;

    public string Kind
    {
        get { return _cursor.ToString(); }
        set { _cursor = Parse(value); }
    }

    static PointerCursor Parse(string name)
    {
        if (name == null) return PointerCursor.Default;
        if (name == "Pointer") return PointerCursor.Pointer;
        if (name == "Move") return PointerCursor.Move;
        if (name == "IBeam") return PointerCursor.IBeam;
        if (name == "Crosshair") return PointerCursor.Crosshair;
        if (name == "ResizeEW" || name == "ResizeEast" || name == "ResizeWest") return PointerCursor.ResizeEast;
        if (name == "ResizeNS" || name == "ResizeNorth" || name == "ResizeSouth") return PointerCursor.ResizeSouth;
        return PointerCursor.Default;
    }

    Visual _target;

    protected override void OnRooted()
    {
        base.OnRooted();
        _target = Parent as Visual;
        if (_target != null)
        {
            Pointer.Entered.AddHandler(_target, OnEntered);
            Pointer.Left.AddHandler(_target, OnLeft);
        }
    }

    protected override void OnUnrooted()
    {
        if (_target != null)
        {
            Pointer.Entered.RemoveHandler(_target, OnEntered);
            Pointer.Left.RemoveHandler(_target, OnLeft);
            _target = null;
        }
        if (_hovering)
        {
            _hovering = false;
            ApplyCursor(PointerCursor.Default);
        }
        base.OnUnrooted();
    }

    void OnEntered(object sender, PointerEnteredArgs args)
    {
        _hovering = true;
        ApplyCursor(_cursor);
    }

    void OnLeft(object sender, PointerLeftArgs args)
    {
        _hovering = false;
        ApplyCursor(PointerCursor.Default);
    }

    public static void ApplyCursor(PointerCursor cursor)
    {
        if defined(DOTNET && !MOBILE)
        {
            var window = Uno.Application.Current != null ? Uno.Application.Current.Window : null;
            if (window != null)
                window.PointerCursor = cursor;
        }
    }
}
