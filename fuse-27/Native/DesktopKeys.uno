using Uno;
using Fuse;
using Fuse.Input;
using Fuse.Scripting;
using Uno.Platform;

// Keep the platform keyboard and focus rules out of the shared view model.
public sealed class ShortcutArgs : EventArgs, IScriptEvent
{
    readonly string _command;
    public ShortcutArgs(string command) { _command=command; }
    void IScriptEvent.Serialize(IEventSerializer s) { s.AddString("command", _command); }
}
public delegate void ShortcutHandler(object sender, ShortcutArgs args);

public sealed class DesktopKeys : Behavior
{
    public event ShortcutHandler Shortcut;
    Key _held;
    double _last;
    protected override void OnRooted()
    {
        base.OnRooted();
        Keyboard.KeyPressed.AddGlobalHandler(Press);
        Keyboard.KeyReleased.AddGlobalHandler(Release);
    }
    protected override void OnUnrooted()
    {
        Keyboard.KeyPressed.RemoveGlobalHandler(Press);
        Keyboard.KeyReleased.RemoveGlobalHandler(Release);
        base.OnUnrooted();
    }
    void Release(object sender, KeyReleasedArgs args)
    {
        if (args.Key==_held) _held=default(Key);
    }
    void Press(object sender, KeyPressedArgs args)
    {
        // The WinForms loader reports both Ctrl and Meta for a Ctrl press.
        if (Shortcut==null || args.IsAltKeyPressed || args.IsShiftKeyPressed) return;
        var key=args.Key;
        if (key==_held && Time.FrameTime-_last<1.0) { _last=Time.FrameTime; return; }
        string command=null;
        // GetAsyncKeyState can already be up by the time a queued chord
        // reaches the GL control. Also honor Fuse's ordered key-down list.
        if (args.IsControlKeyPressed || Keyboard.IsKeyPressed(Key.ControlKey))
        {
            switch(key)
            {
                case Key.D1: command="discover"; break;
                case Key.D2: command="lineup"; break;
                case Key.D3: command="studio"; break;
                case Key.D4: command="map"; break;
                case Key.D5: command="plan"; break;
                case Key.P: command="pass"; break;
            }
        }
        else if (args.IsMetaKeyPressed) return;
        else if (key==Key.Escape) command="escape";
        else if (key==Key.F1) command="console";
        else
        {
            // Focus may point at a TextEdit inside the TextInput.
            for (Node n=Focus.FocusedVisual; n!=null; n=n.Parent)
                if (n is Fuse.Controls.TextInputControl || n is Fuse.Controls.RangeControl) return;
            if (key==Key.Space) command="space";
            if (key==Key.Left) command="previous";
            if (key==Key.Right) command="next";
        }
        if (command==null) return;
        // A pushed page can leave the prior native editor focused offscreen.
        // Release only after accepting a command, never while typing.
        Focus.Release();
        _held=key;
        _last=Time.FrameTime;
        args.IsHandled=true;
        Shortcut(this,new ShortcutArgs(command));
    }
}
