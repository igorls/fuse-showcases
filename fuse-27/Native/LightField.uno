using Uno;
using Uno.Graphics;
using Fuse;
using Fuse.Elements;
using Fuse.Input;

// Each vertex is a stable four-component random sample, generated once when
// the page roots. All orbit integration, projection, colour and point falloff
// run in the GPU pipeline. There is no JS object per particle.
public sealed class LightField : Element
{
    const int Capacity = 250000;
    VertexBuffer _seeds;
    int _count = 24000;
    float _time, _form, _speed = .42f, _tension = .5f;
    float2 _aim = float2(.49f,.43f), _filtered = float2(.49f,.43f);
    float4 _tone = float4(.8f, 1, .27f, 1);
    float4 _audio;
    bool _running = true;
    bool _pressed;

    public int Count
    {
        get { return _count; }
        set { _count = Math.Clamp(value, 1, Capacity); InvalidateVisual(); }
    }
    public float Speed { get { return _speed; } set { _speed = value; } }
    public float Tension { get { return _tension; } set { _tension = value; InvalidateVisual(); } }
    public float Form { get { return _form; } set { _form = value; InvalidateVisual(); } }
    public float4 Tone { get { return _tone; } set { _tone = value; InvalidateVisual(); } }
    public bool Running
    {
        get { return _running; }
        set
        {
            if (_running == value) return;
            _running = value;
            if (IsRootingCompleted) Animate(value);
        }
    }
    void Animate(bool run)
    {
        if (run) UpdateManager.AddAction(Step);
        else UpdateManager.RemoveAction(Step);
    }
    protected override void OnRooted()
    {
        base.OnRooted();
        var rng = new Uno.Random(2017);
        var data = new float4[Capacity];
        for (int i = 0; i < data.Length; ++i)
            data[i] = float4((float)rng.NextDouble(), (float)rng.NextDouble(), (float)rng.NextDouble(), (float)rng.NextDouble());
        _seeds = new VertexBuffer(data, BufferUsage.Immutable);
        Pointer.Pressed.AddHandler(this, Press);
        Pointer.Moved.AddHandler(this, Drag);
        Pointer.Released.AddHandler(this, Release);
        Pointer.Left.AddHandler(this, Leave);
        if (_running) Animate(true);
    }
    protected override void OnUnrooted()
    {
        if (_running) Animate(false);
        Pointer.Pressed.RemoveHandler(this, Press);
        Pointer.Moved.RemoveHandler(this, Drag);
        Pointer.Released.RemoveHandler(this, Release);
        Pointer.Left.RemoveHandler(this, Leave);
        _pressed = false;
        _audio = float4(0);
        if (_seeds != null) { _seeds.Dispose(); _seeds = null; }
        base.OnUnrooted();
    }
    void Press(object sender, PointerPressedArgs args)
    {
        _pressed = true;
        Aim(args.WindowPoint);
    }
    void Drag(object sender, PointerMovedArgs args) { if (_pressed) Aim(args.WindowPoint); }
    void Leave(object sender, PointerLeftArgs args) { _pressed = false; }
    void Release(object sender, PointerReleasedArgs args) { _pressed = false; }
    void Aim(float2 point)
    {
        if (ActualSize.X < 1 || ActualSize.Y < 1) return;
        _aim = Math.Clamp(WindowToLocal(point)/ActualSize, float2(0), float2(1));
        if (!_running) _filtered = _aim;
        InvalidateVisual();
    }
    void Step()
    {
        var dt = Math.Min(Time.FrameIntervalFloat, .08f);
        var raw = AudioMeter.Raw;
        var atk = 1f - Math.Exp(-30f * dt);
        var rel = 1f - Math.Exp(-6.5f * dt);
        var b = _audio.X + (raw.X - _audio.X) * (raw.X > _audio.X ? atk : rel);
        var m = _audio.Y + (raw.Y - _audio.Y) * (raw.Y > _audio.Y ? atk : rel);
        var tr = _audio.Z + (raw.Z - _audio.Z) * (raw.Z > _audio.Z ? atk : rel);
        var bt = _audio.W + (raw.W - _audio.W) * (raw.W > _audio.W ? atk : rel);
        _audio = float4(b, m, tr, bt);
        _time += dt * (.04f + _speed * 1.8f + _audio.X * .55f + _audio.Y * .35f);
        _filtered += (_aim - _filtered) * (1f - Math.Exp(-12f * dt));
        InvalidateVisual();
    }
    protected override VisualBounds CalcRenderBounds()
    {
        return VisualBounds.Rect(float2(0), ActualSize);
    }
    protected override void OnDraw(DrawContext dc)
    {
        if (_seeds == null) return;
        var size=ActualSize;
        var side=Math.Min(size.X,size.Y)*.445f;
        var lens=dc.GetLocalToClipTransform(this);
        var t=_time;
        var k=_tension;
        var tilt=(_filtered.Y-.5f)*4f + .3f*Math.Sin(t*.42f);
        var yaw=(_filtered.X-.5f)*6.28f + t*.22f;
        var tint=_tone.XYZ;
        var density=Math.Sqrt(24000f/(float)_count);
        var brightness=Math.Clamp(.56f*density,.09f,.87f);
        var ppp=Viewport.PixelsPerPoint;
        var radius=Math.Clamp(2.2f*density,1.12f,3.8f)*ppp;
        var style=_form;
        var bass=_audio.X;
        var mid=_audio.Y;
        var treble=_audio.Z;
        var beat=_audio.W;
        var kEff=k+mid*.55f;
        draw
        {
            PrimitiveType: Uno.Graphics.PrimitiveType.Points;
            VertexCount: _count;
            DepthTestEnabled: false;
            CullFace: PolygonFace.None;
            BlendEnabled: true;
            BlendSrc: BlendOperand.One;
            BlendDst: BlendOperand.One;
            float4 seed: vertex_attrib<float4>(VertexAttributeType.Float4, _seeds, 16, 0);
            float u: seed.X * 6.2831853f;
            float v: seed.Y * 6.2831853f;
            float jitter: (seed.Z-.5f)*seed.W;
            float phi: u+t*.16f;
            float loop: phi*3f + t*.86f;
            float twist: v + u*2f + t*.9f;
            float tube: .184f+.05f*Math.Cos(loop*4f) + jitter*.23f + bass*.16f + beat*.12f;
            float radial: (.65f + (.1f+kEff*.19f)*Math.Cos(loop)+tube*Math.Cos(twist)
                + beat*.14f*Math.Sin(phi*4f - t*3f)) * (1f + bass*.10f);
            float3 knot: float3(radial*Math.Cos(2f*phi),radial*Math.Sin(2f*phi),
                tube*Math.Sin(twist)+(.38f+mid*.14f)*Math.Sin(loop));
            float band: .24f + seed.W*.61f + jitter*.045f;
            float flower: (band + .14f*Math.Sin(v+5f*u+t) + .13f*Math.Sin(3f*u + t*.73f))
                * (1f + bass*.26f + beat*.14f);
            float3 petal: float3(flower*Math.Cos(u),flower*Math.Sin(u),
                (.52f+mid*.18f)*Math.Cos(5f*u+v+t+2f*kEff*Math.Sin(3f*u-t))
                +.15f*Math.Cos(twist*4f)
                +treble*.22f*seed.W*seed.W*Math.Sin(5f*u - t*2f));
            float spiral: u*5f + seed.Z*.5f + t*(.4f+seed.X) + Math.Floor(seed.Y*3f)*2.094f;
            float depth: Math.Sqrt(seed.X)*1.03f;
            float nebulaR: depth*(1f + bass*.22f + beat*.14f)
                + Math.Sin(depth*14f - t*6f)*beat*.14f;
            float3 nebula: float3(nebulaR*Math.Cos(spiral),nebulaR*Math.Sin(spiral),
                jitter*.38f + kEff*.53f*Math.Sin(spiral*2f+depth*6f+t));
            float3 model: style < .5f ? knot : (style < 1.5f ? petal : nebula);
            float3 spun: float3(model.X*Math.Cos(yaw)-model.Y*Math.Sin(yaw),
                model.X*Math.Sin(yaw)+model.Y*Math.Cos(yaw),model.Z);
            float3 view: float3(spun.X,spun.Y*Math.Cos(tilt)-spun.Z*Math.Sin(tilt),
                spun.Y*Math.Sin(tilt)+spun.Z*Math.Cos(tilt));
            float invZ: 1f/(1f-view.Z*.28f);
            float2 pt: .5f*size + view.XY*invZ*side;
            ClipPosition: Vector.Transform(pt,lens);
            PointSize: radius * invZ * (.5f+seed.W) * (1f + bass*.22f + beat*.28f)
                + treble*.75f*seed.W*seed.W*ppp;
            float energy: .5f+.5f*Math.Cos(3f*u+t*1.2f+seed.Z*2f);
            float3 baseDye: Math.Lerp(float3(.13f,.21f,1f),tint,energy);
            float3 dye: Math.Lerp(baseDye, float3(1f,1f,.96f), treble*seed.W*seed.W*.65f);
            float3 light: vertex (dye * brightness * (1f + bass*.45f + beat*.55f) * (.5f+.5f*seed.W) * invZ);
            float2 delta: PointCoord-float2(.5f);
            float falloff: Math.Max(0f,1f-4f*Vector.Dot(delta,delta));
            PixelColor: float4(light*falloff,falloff);
        };
    }
}
