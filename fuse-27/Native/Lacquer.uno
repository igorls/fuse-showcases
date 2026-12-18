using Uno;
using Uno.Graphics;
using Fuse;
using Fuse.Elements;

// A single GPU pass. Coordinates are relative to the shortest side so the
// platter stays round when the visitor resizes the live window.
public sealed class Lacquer : Element
{
    float _time, _warp = .4f, _tempo = 120f;
    bool _running;
    float4 _tint = float4(.85f, 1f, .22f, 1);
    public float Warp { get { return _warp; } set { _warp = value; InvalidateVisual(); } }
    public float Tempo { get { return _tempo; } set { _tempo = value; } }
    public float4 Tint { get { return _tint; } set { _tint = value; InvalidateVisual(); } }
    public bool Running
    {
        get { return _running; }
        set
        {
            if (_running == value) return;
            _running = value;
            if (IsRootingCompleted) Listen(value);
        }
    }

    void Listen(bool on)
    {
        if (on) UpdateManager.AddAction(Tick);
        else UpdateManager.RemoveAction(Tick);
    }
    protected override void OnRooted()
    {
        base.OnRooted();
        if (_running) Listen(true);
    }
    protected override void OnUnrooted()
    {
        if (_running) Listen(false);
        base.OnUnrooted();
    }
    void Tick()
    {
        _time += Time.FrameIntervalFloat * _tempo / 60f;
        InvalidateVisual();
    }
    protected override VisualBounds CalcRenderBounds()
    {
        return VisualBounds.Rect(float2(0), ActualSize);
    }

    protected override void OnDraw(DrawContext dc)
    {
        var t = _time;
        var w = _warp;
        var tint = _tint.XYZ;
        var size = ActualSize;
        var projection = dc.GetLocalToClipTransform(this);
        var scale = 2f / Math.Max(1f, Math.Min(size.X,size.Y));
        draw
        {
            DepthTestEnabled: false;
            CullFace: dc.CullFace;
            BlendEnabled: true;
            BlendSrc: BlendOperand.One;
            BlendDst: BlendOperand.OneMinusSrcAlpha;
            float2[] corners: readonly new float2[] {
                float2(0,0),float2(1,0),float2(1,1),
                float2(0,0),float2(1,1),float2(0,1) };
            float2 uv: vertex_attrib(corners);
            ClipPosition: Vector.Transform(uv * size, projection);
            float2 p: (pixel uv - float2(.5f)) * size * scale;
            float r: Vector.Length(p);
            float a: Math.Atan2(p.Y,p.X + .00001f);
            float speed: t * .58f;
            float wave: Math.Sin(5f*a - speed*3f + 6f*r + Math.Sin(3f*a + t)) +
                .43f * Math.Sin(9f*a + t*1.8f + 5f*r);
            float d: r + w*.085f*wave*(1f-r*.65f);
            float grooves: .5f + .5f * Math.Cos(d * 256f);
            float flare: Math.Pow(Math.Abs(Math.Cos(a - speed + .3f * wave * w)), 10f);
            float iridescence: .5f + .5f*Math.Sin(a*2f + r*14f + speed*2f);
            float rim: Math.SmoothStep(.91f,.955f,r) * (1f - Math.SmoothStep(.955f,.98f,r));
            float pulse: Math.Pow(.5f + .5f * Math.Cos(t*6.2831853f), 5f);
            float rings: Math.Pow(.5f+.5f*Math.Cos(d*45f - speed*6f), 5f);
            float3 edgeColor: tint * (.8f + .2f * iridescence) + float3(.19f,.12f,.38f) * iridescence;
            float3 body: float3(.055f,.058f,.074f) + float3(.3f,.35f,.39f) * (grooves*.24f+flare*.75f)
                + edgeColor * (rings*(.24f+.66f*w) + flare*(.15f+.25f*grooves) + rim*.45f + .13f*pulse*grooves);
            float mask: 1f-Math.SmoothStep(.978f,.99f,r);
            PixelColor: float4(body*mask,mask);
        };
    }
}
