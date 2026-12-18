using Uno;
using Uno.Platform;
using Fuse;
using Fuse.Input;
using Fuse.Scripting;

public sealed class StudioCommandArgs : EventArgs, IScriptEvent
{
    readonly string _command;
    public StudioCommandArgs(string command) { _command = command; }
    void IScriptEvent.Serialize(IEventSerializer s) { s.AddString("command", _command); }
}

public delegate void StudioCommandHandler(object sender, StudioCommandArgs args);

// Global PRISM desktop keyboard shortcuts that never steal keys while typing in a TextView/TextInput.
public sealed class StudioShortcuts : Behavior
{
    public event StudioCommandHandler Command;

    protected override void OnRooted()
    {
        base.OnRooted();
        Keyboard.KeyPressed.AddGlobalHandler(OnKeyPressed);
    }

    protected override void OnUnrooted()
    {
        Keyboard.KeyPressed.RemoveGlobalHandler(OnKeyPressed);
        base.OnUnrooted();
    }

    static bool IsTypingInTextControl()
    {
        for (Node n = Focus.FocusedVisual; n != null; n = n.Parent)
        {
            if (n is Fuse.Controls.TextInputControl)
                return true;
        }
        return false;
    }

    void OnKeyPressed(object sender, KeyPressedArgs args)
    {
        if (Command == null || args.IsHandled)
            return;

        var ctrl = (args.IsControlKeyPressed || args.IsMetaKeyPressed || Keyboard.IsKeyPressed(Key.ControlKey)) && !args.IsAltKeyPressed;
        var typing = IsTypingInTextControl();
        var key = args.Key;
        string cmd = null;

        if (key == Key.Escape)
        {
            if (typing)
                Focus.Release();
            cmd = "escape";
        }
        else if (ctrl && !args.IsShiftKeyPressed && key == Key.K)
        {
            if (typing)
                Focus.Release();
            cmd = "toggle_palette";
        }
        else if (ctrl && !args.IsShiftKeyPressed && key == Key.E)
        {
            cmd = "export_png";
        }
        else if (ctrl && !args.IsShiftKeyPressed && key == Key.D0)
        {
            cmd = "reset_zoom";
        }
        else if (!typing)
        {
            if (ctrl && key == Key.Z)
                cmd = args.IsShiftKeyPressed ? "redo" : "undo";
            else if (ctrl && !args.IsShiftKeyPressed && key == Key.Y)
                cmd = "redo";
            else if (!ctrl && !args.IsAltKeyPressed && !args.IsShiftKeyPressed)
            {
                switch (key)
                {
                    case Key.F: cmd = "fit_view"; break;
                    case Key.D0: cmd = "reset_zoom"; break;
                    case Key.P: cmd = "toggle_play"; break;
                    case Key.Delete:
                    case Key.Backspace: cmd = "delete_selected"; break;
                    case Key.D1: cmd = "preset_0"; break;
                    case Key.D2: cmd = "preset_1"; break;
                    case Key.D3: cmd = "preset_2"; break;
                    case Key.D4: cmd = "preset_3"; break;
                    case Key.D5: cmd = "preset_4"; break;
                }
            }
        }

        if (cmd == null)
            return;

        args.IsHandled = true;
        Command(this, new StudioCommandArgs(cmd));
    }
}
