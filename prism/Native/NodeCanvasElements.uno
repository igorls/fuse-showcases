using Uno;
using Uno.Collections;
using Uno.Graphics;
using Uno.Platform;
using Uno.UX;
using Fuse;
using Fuse.Elements;
using Fuse.Input;
using Fuse.Scripting;

// =============================================================================
// 1. InfiniteGrid: Single fullscreen GPU pass rendering multi-octave zoomable
//    dot grid + faint major crosshairs + origin axes with analytic pixel AA.
// =============================================================================
public sealed class InfiniteGrid : Element
{
    VertexBuffer _quad;
    float _panX = 0.0f;
    float _panY = 0.0f;
    float _zoom = 1.0f;
    float _gridSpacing = 28.0f;
    float4 _bgColor = float4(0.043f, 0.051f, 0.071f, 1.0f);
    float4 _dotColor = float4(0.24f, 0.29f, 0.38f, 0.55f);
    float4 _majorDotColor = float4(0.46f, 0.54f, 0.68f, 0.65f);
    float4 _axisColor = float4(0.84f, 1.0f, 0.25f, 0.16f);

    public float PanX { get { return _panX; } set { if (_panX != value) { _panX = value; InvalidateVisual(); } } }
    public float PanY { get { return _panY; } set { if (_panY != value) { _panY = value; InvalidateVisual(); } } }
    public float Zoom { get { return _zoom; } set { var z = Math.Clamp(value, 0.15f, 4.0f); if (_zoom != z) { _zoom = z; InvalidateVisual(); } } }
    public float GridSpacing { get { return _gridSpacing; } set { var s = Math.Max(8.0f, value); if (_gridSpacing != s) { _gridSpacing = s; InvalidateVisual(); } } }
    public float4 BackgroundColor { get { return _bgColor; } set { _bgColor = value; InvalidateVisual(); } }
    public float4 DotColor { get { return _dotColor; } set { _dotColor = value; InvalidateVisual(); } }
    public float4 MajorDotColor { get { return _majorDotColor; } set { _majorDotColor = value; InvalidateVisual(); } }
    public float4 AxisColor { get { return _axisColor; } set { _axisColor = value; InvalidateVisual(); } }

    protected override void OnRooted()
    {
        base.OnRooted();
        _quad = new VertexBuffer(new float2[]
        {
            float2(0.0f, 0.0f),
            float2(1.0f, 0.0f),
            float2(0.0f, 1.0f),
            float2(1.0f, 1.0f),
        }, BufferUsage.Immutable);
    }

    protected override void OnUnrooted()
    {
        if (_quad != null) { _quad.Dispose(); _quad = null; }
        base.OnUnrooted();
    }

    protected override VisualBounds CalcRenderBounds()
    {
        return VisualBounds.Rect(float2(0.0f), ActualSize);
    }

    protected override void OnDraw(DrawContext dc)
    {
        if (_quad == null || ActualSize.X < 1.0f || ActualSize.Y < 1.0f)
            return;

        var size = ActualSize;
        var mvp = dc.GetLocalToClipTransform(this);
        var pan = float2(_panX, _panY);
        var zoom = _zoom;
        var spacing = _gridSpacing;
        var invPpp = 1.0f / Math.Max(1.0f, Viewport.PixelsPerPoint);
        var bg = _bgColor;
        var dotCol = _dotColor;
        var majorCol = _majorDotColor;
        var axisCol = _axisColor;

        draw
        {
            PrimitiveType: Uno.Graphics.PrimitiveType.TriangleStrip;
            VertexCount: 4;
            DepthTestEnabled: false;
            CullFace: PolygonFace.None;
            BlendEnabled: false;

            float2 uv: vertex_attrib<float2>(VertexAttributeType.Float2, _quad, 8, 0);
            float2 localPos: uv * size;
            ClipPosition: Vector.Transform(localPos, mvp);

            float2 pLocal: pixel localPos;
            float2 pUv: pixel uv;
            float2 wPos: (pLocal - pan) / zoom;
            float aa: invPpp / zoom;

            float2 cell: Math.Mod(wPos + spacing * 0.5f, spacing) - spacing * 0.5f;
            float distFine: Vector.Length(cell);
            float fineRadius: Math.Max(1.05f * aa, 1.15f);
            float fineFade: Math.Clamp((zoom - 0.30f) / 0.38f, 0.0f, 1.0f);
            float fineMask: (1.0f - Math.Clamp((distFine - fineRadius) / Math.Max(aa * 1.35f, 0.001f) + 0.5f, 0.0f, 1.0f)) * fineFade;

            float majorStep: spacing * 5.0f;
            float2 majorCell: Math.Mod(wPos + majorStep * 0.5f, majorStep) - majorStep * 0.5f;
            float distMajor: Vector.Length(majorCell);
            float majorRadius: Math.Max(1.55f * aa, 1.65f);
            float majorMask: 1.0f - Math.Clamp((distMajor - majorRadius) / Math.Max(aa * 1.45f, 0.001f) + 0.5f, 0.0f, 1.0f);

            float majorLineDist: Math.Min(Math.Abs(majorCell.X), Math.Abs(majorCell.Y));
            float majorLineMask: (1.0f - Math.Clamp((majorLineDist - 0.45f * aa) / Math.Max(aa * 1.2f, 0.001f) + 0.5f, 0.0f, 1.0f)) * 0.11f;

            float axisDist: Math.Min(Math.Abs(wPos.X), Math.Abs(wPos.Y));
            float axisMask: 1.0f - Math.Clamp((axisDist - 0.85f * aa) / Math.Max(aa * 1.5f, 0.001f) + 0.5f, 0.0f, 1.0f);

            float2 centered: pUv - float2(0.5f, 0.5f);
            float vig: 1.0f - Math.Clamp(Vector.Dot(centered, centered) * 0.52f, 0.0f, 0.28f);

            float3 col0: bg.XYZ * vig;
            float3 col1: Math.Lerp(col0, majorCol.XYZ, majorLineMask);
            float3 col2: Math.Lerp(col1, dotCol.XYZ, fineMask * dotCol.W);
            float3 col3: Math.Lerp(col2, majorCol.XYZ, majorMask * majorCol.W);
            float3 col4: Math.Lerp(col3, axisCol.XYZ, axisMask * axisCol.W);

            PixelColor: float4(col4, 1.0f);
        };
    }
}

// =============================================================================
// 2. BezierWireLayer: Single-draw-call dynamic VertexBuffer rendering anti-aliased
//    glowing cubic Bezier cables + animated signal pulses + drag/knife overlays.
//    Pan/Zoom happens purely in the vertex shader (zero VBO churn while panning!).
// =============================================================================
public sealed class BezierWireLayer : Element
{
    const int CurveSegments = 28;
    const int FloatsPerVertex = 12;
    const int BytesPerVertex = FloatsPerVertex * 4;

    VertexBuffer _vb;
    float[] _cpuVerts;
    int _vertexCount;
    int _builtVersion = -1;

    readonly List<ShaderWire> _wireScratch = new List<ShaderWire>();

    float _panX = 0.0f;
    float _panY = 0.0f;
    float _zoom = 1.0f;
    bool _animated = true;

    public float PanX { get { return _panX; } set { if (_panX != value) { _panX = value; InvalidateVisual(); } } }
    public float PanY { get { return _panY; } set { if (_panY != value) { _panY = value; InvalidateVisual(); } } }
    public float Zoom { get { return _zoom; } set { var z = Math.Clamp(value, 0.15f, 4.0f); if (_zoom != z) { _zoom = z; InvalidateVisual(); } } }
    public bool Animated { get { return _animated; } set { if (_animated != value) { _animated = value; InvalidateVisual(); } } }

    protected override void OnRooted()
    {
        base.OnRooted();
        ShaderGraphEngine.Instance.WiresChanged += OnWiresChanged;
        UpdateManager.AddAction(OnTick);
        _builtVersion = -1;
    }

    protected override void OnUnrooted()
    {
        UpdateManager.RemoveAction(OnTick);
        ShaderGraphEngine.Instance.WiresChanged -= OnWiresChanged;
        if (_vb != null) { _vb.Dispose(); _vb = null; }
        _cpuVerts = null;
        _vertexCount = 0;
        base.OnUnrooted();
    }

    void OnWiresChanged()
    {
        InvalidateVisual();
    }

    void OnTick()
    {
        if (_animated && _vertexCount > 0)
            InvalidateVisual();
    }

    protected override VisualBounds CalcRenderBounds()
    {
        return VisualBounds.Rect(float2(0.0f), ActualSize);
    }

    void EnsureMeshUpToDate()
    {
        bool dragActive, knifeActive;
        float2 dragP0, dragP1, knifeP0, knifeP1;
        float4 dragColor;
        int version;

        if (_builtVersion == ShaderGraphEngine.Instance.WireVersion && _vb != null)
            return;

        ShaderGraphEngine.Instance.SnapshotWires(
            _wireScratch,
            out dragActive, out dragP0, out dragP1, out dragColor,
            out knifeActive, out knifeP0, out knifeP1,
            out version);

        _builtVersion = version;

        int totalCurves = _wireScratch.Count + (dragActive ? 1 : 0);
        int neededVerts = totalCurves * CurveSegments * 6 + (knifeActive ? 6 : 0);

        if (neededVerts == 0)
        {
            _vertexCount = 0;
            return;
        }

        int neededFloats = neededVerts * FloatsPerVertex;
        if (_cpuVerts == null || _cpuVerts.Length < neededFloats)
        {
            int cap = Math.Max(neededFloats, 64 * CurveSegments * 6 * FloatsPerVertex);
            _cpuVerts = new float[cap];
        }

        int writeIdx = 0;

        for (int i = 0; i < _wireScratch.Count; i++)
        {
            var w = _wireScratch[i];
            float style = (w.Selected || w.Hovered) ? 1.0f : 0.0f;
            float halfW = (w.Selected || w.Hovered) ? 8.5f : 6.8f;
            float4 col = w.Selected ? float4(0.90f, 1.0f, 0.35f, 1.0f) : w.Color;
            EmitBezierRibbon(w.P0, w.P1, col, halfW, style, ref writeIdx);
        }

        if (dragActive)
            EmitBezierRibbon(dragP0, dragP1, dragColor, 7.5f, 2.0f, ref writeIdx);

        if (knifeActive)
            EmitSegmentQuad(knifeP0, knifeP1, float4(1.0f, 0.25f, 0.34f, 0.95f), 6.0f, 3.0f, ref writeIdx);

        _vertexCount = writeIdx / FloatsPerVertex;

        if (_vb == null)
        {
            int allocBytes = Math.Max(_vertexCount * BytesPerVertex, 64 * CurveSegments * 6 * BytesPerVertex);
            _vb = new VertexBuffer(allocBytes, BufferUsage.Stream);
        }

        _vb.Update(_cpuVerts, sizeof(float), 0, writeIdx);
    }

    void EmitBezierRibbon(float2 p0, float2 p1, float4 color, float halfWidth, float style, ref int idx)
    {
        float2 c0, c1;
        ShaderGraphEngine.ComputeBezierControls(p0, p1, out c0, out c1);

        float2 prevPos = p0;
        float2 prevTan = NormalizeSafe(c0 - p0);
        float2 prevNorm = float2(-prevTan.Y, prevTan.X);
        float prevT = 0.0f;

        for (int s = 1; s <= CurveSegments; s++)
        {
            float t = (float)s / (float)CurveSegments;
            float2 pos = ShaderGraphEngine.EvalCubic(p0, c0, c1, p1, t);
            float2 tan = NormalizeSafe(pos - prevPos);
            float2 norm = float2(-tan.Y, tan.X);

            if (s == 1) prevNorm = norm;

            WriteVert(ref idx, prevPos, prevNorm, prevT, -1.0f, halfWidth, style, color);
            WriteVert(ref idx, prevPos, prevNorm, prevT,  1.0f, halfWidth, style, color);
            WriteVert(ref idx, pos,     norm,     t,     -1.0f, halfWidth, style, color);

            WriteVert(ref idx, pos,     norm,     t,     -1.0f, halfWidth, style, color);
            WriteVert(ref idx, prevPos, prevNorm, prevT,  1.0f, halfWidth, style, color);
            WriteVert(ref idx, pos,     norm,     t,      1.0f, halfWidth, style, color);

            prevPos = pos;
            prevNorm = norm;
            prevT = t;
        }
    }

    void EmitSegmentQuad(float2 p0, float2 p1, float4 color, float halfWidth, float style, ref int idx)
    {
        float2 tan = NormalizeSafe(p1 - p0);
        float2 norm = float2(-tan.Y, tan.X);

        WriteVert(ref idx, p0, norm, 0.0f, -1.0f, halfWidth, style, color);
        WriteVert(ref idx, p0, norm, 0.0f,  1.0f, halfWidth, style, color);
        WriteVert(ref idx, p1, norm, 1.0f, -1.0f, halfWidth, style, color);

        WriteVert(ref idx, p1, norm, 1.0f, -1.0f, halfWidth, style, color);
        WriteVert(ref idx, p0, norm, 0.0f,  1.0f, halfWidth, style, color);
        WriteVert(ref idx, p1, norm, 1.0f,  1.0f, halfWidth, style, color);
    }

    void WriteVert(ref int idx, float2 pos, float2 norm, float t, float side, float halfWidth, float style, float4 color)
    {
        _cpuVerts[idx++] = pos.X;
        _cpuVerts[idx++] = pos.Y;
        _cpuVerts[idx++] = norm.X;
        _cpuVerts[idx++] = norm.Y;

        _cpuVerts[idx++] = t;
        _cpuVerts[idx++] = side;
        _cpuVerts[idx++] = halfWidth;
        _cpuVerts[idx++] = style;

        _cpuVerts[idx++] = color.X;
        _cpuVerts[idx++] = color.Y;
        _cpuVerts[idx++] = color.Z;
        _cpuVerts[idx++] = color.W;
    }

    static float2 NormalizeSafe(float2 v)
    {
        float len = Math.Sqrt(v.X * v.X + v.Y * v.Y);
        if (len < 1e-5f) return float2(1.0f, 0.0f);
        return v / len;
    }

    protected override void OnDraw(DrawContext dc)
    {
        EnsureMeshUpToDate();
        if (_vb == null || _vertexCount <= 0)
            return;

        var mvp = dc.GetLocalToClipTransform(this);
        var pan = float2(_panX, _panY);
        var zoom = _zoom;
        var time = _animated ? ShaderGraphEngine.Instance.TimeSeconds : 0.0f;

        draw
        {
            PrimitiveType: Uno.Graphics.PrimitiveType.Triangles;
            VertexCount: _vertexCount;
            DepthTestEnabled: false;
            CullFace: PolygonFace.None;
            BlendEnabled: true;
            BlendSrc: BlendOperand.SrcAlpha;
            BlendDst: BlendOperand.OneMinusSrcAlpha;

            float4 aPosNorm: vertex_attrib<float4>(VertexAttributeType.Float4, _vb, BytesPerVertex, 0);
            float4 aMeta:    vertex_attrib<float4>(VertexAttributeType.Float4, _vb, BytesPerVertex, 16);
            float4 aColor:   vertex_attrib<float4>(VertexAttributeType.Float4, _vb, BytesPerVertex, 32);

            float t: aMeta.X;
            float side: aMeta.Y;
            float halfW: aMeta.Z * Math.Clamp(zoom, 0.65f, 1.35f);
            float style: aMeta.W;

            float2 screenPos: aPosNorm.XY * zoom + pan + aPosNorm.ZW * (side * halfW);
            ClipPosition: Vector.Transform(screenPos, mvp);

            float pT: pixel t;
            float pSide: pixel side;
            float pStyle: pixel style;
            float4 pColor: pixel aColor;

            float d: Math.Abs(pSide);
            float coreWidth: pStyle > 0.5f && pStyle < 1.5f ? 0.29f : 0.22f;
            float core: 1.0f - Math.Clamp((d - coreWidth) / 0.14f, 0.0f, 1.0f);
            float glow: Math.Exp(-d * 3.4f) * (pStyle > 0.5f && pStyle < 1.5f ? 0.62f : 0.38f);

            float phase: Math.Fract(pT * 2.0f - time * 0.65f);
            float pulse: Math.Exp(-Math.Abs(phase - 0.5f) * 16.0f) * (pStyle < 1.5f ? 1.0f : 0.0f);

            float dash: pStyle >= 1.5f ? (Math.Sin(pT * 42.0f - time * 8.0f) > -0.15f ? 1.0f : 0.25f) : 1.0f;

            float3 hotCore: Math.Lerp(pColor.XYZ, float3(1.0f, 1.0f, 0.95f), pulse * 0.78f + (pStyle > 0.5f && pStyle < 1.5f ? 0.25f : 0.0f));
            float3 finalRgb: Math.Lerp(pColor.XYZ, hotCore, core);
            float alpha: Math.Clamp((core * 0.98f + glow + pulse * 0.35f * (1.0f - d)) * dash * pColor.W, 0.0f, 1.0f);

            PixelColor: float4(finalRgb, alpha);
        };
    }
}

// =============================================================================
// 3. NodeThumbnail: Draws a node's persistent GPU Framebuffer texture directly
//    onto its card with analytic rounded-rect clipping and zero texture copies.
// =============================================================================
public sealed class NodeThumbnail : Element
{
    VertexBuffer _quad;
    string _nodeId = "";
    float _cornerRadius = 5.0f;

    public string NodeId
    {
        get { return _nodeId; }
        set { if (_nodeId != value) { _nodeId = value ?? ""; InvalidateVisual(); } }
    }

    public float CornerRadius
    {
        get { return _cornerRadius; }
        set { if (_cornerRadius != value) { _cornerRadius = Math.Max(0.0f, value); InvalidateVisual(); } }
    }

    protected override void OnRooted()
    {
        base.OnRooted();
        _quad = new VertexBuffer(new float2[]
        {
            float2(0.0f, 0.0f),
            float2(1.0f, 0.0f),
            float2(0.0f, 1.0f),
            float2(1.0f, 1.0f),
        }, BufferUsage.Immutable);
        ShaderGraphEngine.Instance.GraphChanged += OnGraphChanged;
        UpdateManager.AddAction(OnTick);
    }

    protected override void OnUnrooted()
    {
        UpdateManager.RemoveAction(OnTick);
        ShaderGraphEngine.Instance.GraphChanged -= OnGraphChanged;
        if (_quad != null) { _quad.Dispose(); _quad = null; }
        base.OnUnrooted();
    }

    void OnGraphChanged() { InvalidateVisual(); }

    void OnTick()
    {
        if (!ShaderGraphEngine.Instance.Paused)
            InvalidateVisual();
    }

    protected override VisualBounds CalcRenderBounds()
    {
        return VisualBounds.Rect(float2(0.0f), ActualSize);
    }

    protected override void OnDraw(DrawContext dc)
    {
        if (_quad == null || ActualSize.X < 1.0f || ActualSize.Y < 1.0f)
            return;

        if defined(OPENGL)
        {
            ShaderGraphEngine.Instance.EnsureEvaluated(dc);
            var tex = ShaderGraphEngine.Instance.GetNodeTexture(_nodeId);
            if (tex == null)
                return;

            var size = ActualSize;
            var mvp = dc.GetLocalToClipTransform(this);
            var radius = Math.Min(_cornerRadius, Math.Min(size.X, size.Y) * 0.5f);

            draw
            {
                PrimitiveType: Uno.Graphics.PrimitiveType.TriangleStrip;
                VertexCount: 4;
                DepthTestEnabled: false;
                CullFace: PolygonFace.None;
                BlendEnabled: true;
                BlendSrc: BlendOperand.SrcAlpha;
                BlendDst: BlendOperand.OneMinusSrcAlpha;

                float2 uv: vertex_attrib<float2>(VertexAttributeType.Float2, _quad, 8, 0);
                float2 localPos: uv * size;
                ClipPosition: Vector.Transform(localPos, mvp);

                float2 pLocal: pixel localPos;
                float2 pUv: pixel uv;
                float2 sampleUv: float2(pUv.X, 1.0f - pUv.Y);
                float4 sampled: sample(tex, sampleUv, SamplerState.LinearClamp);

                float2 halfSz: size * 0.5f;
                float2 q: Math.Abs(pLocal - halfSz) - (halfSz - float2(radius));
                float sdf: Vector.Length(Math.Max(q, float2(0.0f))) + Math.Min(Math.Max(q.X, q.Y), 0.0f) - radius;
                float mask: 1.0f - Math.Clamp(sdf + 0.5f, 0.0f, 1.0f);

                PixelColor: float4(sampled.XYZ, mask);
            };
        }
    }
}

// =============================================================================
// 4. ShaderOutputView: Live full-resolution 240 fps preview viewport with
//    interactive mouse uniform tracking, Pause/Play control, and export hook.
// =============================================================================
public sealed class ShaderOutputView : Element
{
    VertexBuffer _quad;
    float _timeScale = 1.0f;
    float _cornerRadius = 0.0f;
    bool _pressed;

    public bool Paused
    {
        get { return ShaderGraphEngine.Instance.Paused; }
        set { ShaderGraphEngine.Instance.Paused = value; InvalidateVisual(); }
    }

    public float TimeScale
    {
        get { return _timeScale; }
        set { _timeScale = Math.Clamp(value, 0.0f, 4.0f); }
    }

    public float CornerRadius
    {
        get { return _cornerRadius; }
        set { if (_cornerRadius != value) { _cornerRadius = Math.Max(0.0f, value); InvalidateVisual(); } }
    }

    protected override void OnRooted()
    {
        base.OnRooted();
        _quad = new VertexBuffer(new float2[]
        {
            float2(0.0f, 0.0f),
            float2(1.0f, 0.0f),
            float2(0.0f, 1.0f),
            float2(1.0f, 1.0f),
        }, BufferUsage.Immutable);

        Pointer.Pressed.AddHandler(this, OnPress);
        Pointer.Moved.AddHandler(this, OnMove);
        Pointer.Released.AddHandler(this, OnRelease);
        Pointer.Left.AddHandler(this, OnLeave);
        ShaderGraphEngine.Instance.GraphChanged += OnGraphChanged;
        UpdateManager.AddAction(OnTick);
    }

    protected override void OnUnrooted()
    {
        UpdateManager.RemoveAction(OnTick);
        ShaderGraphEngine.Instance.GraphChanged -= OnGraphChanged;
        Pointer.Pressed.RemoveHandler(this, OnPress);
        Pointer.Moved.RemoveHandler(this, OnMove);
        Pointer.Released.RemoveHandler(this, OnRelease);
        Pointer.Left.RemoveHandler(this, OnLeave);
        _pressed = false;
        if (_quad != null) { _quad.Dispose(); _quad = null; }
        base.OnUnrooted();
    }

    void OnGraphChanged() { InvalidateVisual(); }

    void OnPress(object sender, PointerPressedArgs args)
    {
        _pressed = true;
        UpdateMouse(args.WindowPoint, true);
    }

    void OnMove(object sender, PointerMovedArgs args)
    {
        UpdateMouse(args.WindowPoint, _pressed);
    }

    void OnRelease(object sender, PointerReleasedArgs args)
    {
        _pressed = false;
        UpdateMouse(args.WindowPoint, false);
    }

    void OnLeave(object sender, PointerLeftArgs args)
    {
        _pressed = false;
        ShaderGraphEngine.Instance.SetMouse(0.5f, 0.5f, false);
    }

    void UpdateMouse(float2 windowPoint, bool pressed)
    {
        if (ActualSize.X < 1.0f || ActualSize.Y < 1.0f) return;
        var local = WindowToLocal(windowPoint) / ActualSize;
        ShaderGraphEngine.Instance.SetMouse(local.X, 1.0f - local.Y, pressed);
        InvalidateVisual();
    }

    void OnTick()
    {
        ShaderGraphEngine.Instance.Step(Time.FrameIntervalFloat * _timeScale);
        if (!ShaderGraphEngine.Instance.Paused)
            InvalidateVisual();
    }

    protected override VisualBounds CalcRenderBounds()
    {
        return VisualBounds.Rect(float2(0.0f), ActualSize);
    }

    protected override void OnDraw(DrawContext dc)
    {
        if (_quad == null || ActualSize.X < 1.0f || ActualSize.Y < 1.0f)
            return;

        if defined(OPENGL)
        {
            float ppp = Viewport != null ? Math.Max(1.0f, Viewport.PixelsPerPoint) : 1.0f;
            int pxW = Math.Clamp((int)Math.Floor(ActualSize.X * ppp + 0.5f), 64, 2048);
            int pxH = Math.Clamp((int)Math.Floor(ActualSize.Y * ppp + 0.5f), 64, 2048);

            var tex = ShaderGraphEngine.Instance.RenderOutput(dc, int2(pxW, pxH));
            if (tex == null)
                return;

            var size = ActualSize;
            var mvp = dc.GetLocalToClipTransform(this);
            var radius = Math.Min(_cornerRadius, Math.Min(size.X, size.Y) * 0.5f);

            draw
            {
                PrimitiveType: Uno.Graphics.PrimitiveType.TriangleStrip;
                VertexCount: 4;
                DepthTestEnabled: false;
                CullFace: PolygonFace.None;
                BlendEnabled: true;
                BlendSrc: BlendOperand.SrcAlpha;
                BlendDst: BlendOperand.OneMinusSrcAlpha;

                float2 uv: vertex_attrib<float2>(VertexAttributeType.Float2, _quad, 8, 0);
                float2 localPos: uv * size;
                ClipPosition: Vector.Transform(localPos, mvp);

                float2 pLocal: pixel localPos;
                float2 pUv: pixel uv;
                float2 sampleUv: float2(pUv.X, 1.0f - pUv.Y);
                float4 sampled: sample(tex, sampleUv, SamplerState.LinearClamp);

                float2 halfSz: size * 0.5f;
                float2 q: Math.Abs(pLocal - halfSz) - (halfSz - float2(radius));
                float sdf: Vector.Length(Math.Max(q, float2(0.0f))) + Math.Min(Math.Max(q.X, q.Y), 0.0f) - radius;
                float mask: radius <= 0.01f ? 1.0f : (1.0f - Math.Clamp(sdf + 0.5f, 0.0f, 1.0f));

                PixelColor: float4(sampled.XYZ, mask);
            };
        }
    }
}

// =============================================================================
// 5. Desktop Infinite-Canvas Interactions:
//    CanvasViewportBehavior (cursor-centered Wheel zoom, Middle/Background pan,
//    Right-click wire cut or context palette), NodeDragBehavior, PortSocketBehavior
// =============================================================================

public sealed class WireCutArgs : EventArgs, IScriptEvent
{
    readonly string _edgeId;
    public WireCutArgs(string edgeId) { _edgeId = edgeId ?? ""; }
    void IScriptEvent.Serialize(IEventSerializer s) { s.AddString("edgeId", _edgeId); }
}

public delegate void WireCutHandler(object sender, WireCutArgs args);

public sealed class BackgroundContextArgs : EventArgs, IScriptEvent
{
    readonly float2 _worldPt;
    public BackgroundContextArgs(float2 worldPt) { _worldPt = worldPt; }
    void IScriptEvent.Serialize(IEventSerializer s)
    {
        s.AddDouble("x", _worldPt.X);
        s.AddDouble("y", _worldPt.Y);
    }
}

public delegate void BackgroundContextHandler(object sender, BackgroundContextArgs args);

public sealed class CanvasViewportBehavior : Behavior
{
    public static CanvasViewportBehavior Active { get; private set; }

    static readonly Selector _panXName = "PanX";
    static readonly Selector _panYName = "PanY";
    static readonly Selector _zoomName = "Zoom";

    public InfiniteGrid GridElement { get; set; }
    public BezierWireLayer WireElement { get; set; }
    public event WireCutHandler WireCut;
    public event BackgroundContextHandler BackgroundContext;

    float _panX = 0.0f;
    float _panY = 0.0f;
    float _zoom = 1.0f;

    Element _canvas;
    int _panPoint = -1;
    int _pinchPoint = -1;
    float2 _pt0Win;
    float2 _pt1Win;
    float2 _panStartWin;
    float2 _panStartVal;
    float _pinchStartDist;
    float _pinchStartZoom;
    float2 _pinchAnchorWorld;

    [UXOriginSetter("SetPanX")]
    public float PanX
    {
        get { return _panX; }
        set { SetPanX(value, null); }
    }

    public void SetPanX(float value, IPropertyListener origin)
    {
        if (_panX == value) return;
        _panX = value;
        SyncVisuals();
        OnPropertyChanged(_panXName, origin);
    }

    [UXOriginSetter("SetPanY")]
    public float PanY
    {
        get { return _panY; }
        set { SetPanY(value, null); }
    }

    public void SetPanY(float value, IPropertyListener origin)
    {
        if (_panY == value) return;
        _panY = value;
        SyncVisuals();
        OnPropertyChanged(_panYName, origin);
    }

    [UXOriginSetter("SetZoom")]
    public float Zoom
    {
        get { return _zoom; }
        set { SetZoom(value, null); }
    }

    public void SetZoom(float value, IPropertyListener origin)
    {
        float clamped = Math.Clamp(value, 0.35f, 2.5f);
        if (_zoom == clamped) return;
        _zoom = clamped;
        SyncVisuals();
        OnPropertyChanged(_zoomName, origin);
    }

    internal Element CanvasElement { get { return _canvas; } }

    void SyncVisuals()
    {
        if (GridElement != null)
        {
            GridElement.PanX = _panX;
            GridElement.PanY = _panY;
            GridElement.Zoom = _zoom;
        }
        if (WireElement != null)
        {
            WireElement.PanX = _panX;
            WireElement.PanY = _panY;
            WireElement.Zoom = _zoom;
        }
    }

    public float2 WindowToWorld(float2 windowPt)
    {
        if (_canvas == null) return windowPt;
        var local = _canvas.WindowToLocal(windowPt);
        return (local - float2(_panX, _panY)) / Math.Max(0.1f, _zoom);
    }

    protected override void OnRooted()
    {
        base.OnRooted();
        Active = this;
        _canvas = Parent as Element;
        SyncVisuals();
        if (_canvas != null)
        {
            Pointer.Pressed.AddHandler(_canvas, OnPressed);
            Pointer.Moved.AddHandler(_canvas, OnMoved);
            Pointer.Released.AddHandler(_canvas, OnReleased);
            Pointer.WheelMoved.AddHandler(_canvas, OnWheel);
        }
    }

    protected override void OnUnrooted()
    {
        if (_canvas != null)
        {
            Pointer.Pressed.RemoveHandler(_canvas, OnPressed);
            Pointer.Moved.RemoveHandler(_canvas, OnMoved);
            Pointer.Released.RemoveHandler(_canvas, OnReleased);
            Pointer.WheelMoved.RemoveHandler(_canvas, OnWheel);
            _canvas = null;
        }
        if (Active == this) Active = null;
        _panPoint = -1;
        _pinchPoint = -1;
        base.OnUnrooted();
    }

    void OnWheel(object sender, PointerWheelMovedArgs args)
    {
        if (_canvas == null || args.IsHandled) return;

        float step = args.WheelDelta.Y;
        if (args.WheelDeltaMode == WheelDeltaMode.DeltaPixel)
            step = step / 40.0f;
        else if (args.WheelDeltaMode == WheelDeltaMode.DeltaPage)
            step = step * 3.0f;

        if (Math.Abs(step) < 1e-4f) return;

        var local = _canvas.WindowToLocal(args.WindowPoint);
        var worldBefore = (local - float2(_panX, _panY)) / Math.Max(0.1f, _zoom);

        float factor = Math.Pow(1.12f, Math.Clamp(step, -6.0f, 6.0f));
        float nextZoom = Math.Clamp(_zoom * factor, 0.35f, 2.5f);
        float nextPanX = local.X - worldBefore.X * nextZoom;
        float nextPanY = local.Y - worldBefore.Y * nextZoom;

        SetZoom(nextZoom, null);
        SetPanX(nextPanX, null);
        SetPanY(nextPanY, null);
        args.IsHandled = true;
    }

    void OnPressed(object sender, PointerPressedArgs args)
    {
        if (_canvas == null || args.IsHandled) return;

        if (args.MouseButton == MouseButton.Right)
        {
            var worldPt = WindowToWorld(args.WindowPoint);
            string hitWire = ShaderGraphEngine.Instance.HitTestWire(worldPt, 14.0f / Math.Max(0.35f, _zoom));
            if (!string.IsNullOrEmpty(hitWire))
            {
                if (WireCut != null)
                    WireCut(this, new WireCutArgs(hitWire));
            }
            else if (BackgroundContext != null)
            {
                BackgroundContext(this, new BackgroundContextArgs(worldPt));
            }
            args.IsHandled = true;
            return;
        }

        bool isPanTrigger = args.MouseButton == MouseButton.Middle
            || args.IsMiddleButtonPressed
            || args.IsPrimary
            || args.MouseButton == MouseButton.Left;

        if (_panPoint == -1)
        {
            if (!isPanTrigger) return;
            if (!args.TryHardCapture(this, OnLostCapture))
                return;

            _panPoint = args.PointIndex;
            _pt0Win = args.WindowPoint;
            _panStartWin = args.WindowPoint;
            _panStartVal = float2(_panX, _panY);
            DesktopCursor.ApplyCursor(PointerCursor.Move);
            args.IsHandled = true;
            return;
        }

        if (_pinchPoint == -1 && args.PointIndex != _panPoint)
        {
            if (!args.TryHardCapture(this, OnLostCapture))
                return;

            _pinchPoint = args.PointIndex;
            _pt1Win = args.WindowPoint;
            BeginPinch();
            args.IsHandled = true;
        }
    }

    void BeginPinch()
    {
        if (_canvas == null) return;
        var midWin = (_pt0Win + _pt1Win) * 0.5f;
        var midLocal = _canvas.WindowToLocal(midWin);
        _pinchStartDist = Math.Max(8.0f, Vector.Length(_pt1Win - _pt0Win));
        _pinchStartZoom = _zoom;
        _pinchAnchorWorld = (midLocal - float2(_panX, _panY)) / Math.Max(0.1f, _zoom);
    }

    void OnMoved(object sender, PointerMovedArgs args)
    {
        if (_canvas == null) return;

        if (_pinchPoint != -1 && (args.PointIndex == _panPoint || args.PointIndex == _pinchPoint))
        {
            if (args.PointIndex == _panPoint)
                _pt0Win = args.WindowPoint;
            else
                _pt1Win = args.WindowPoint;

            var midWin = (_pt0Win + _pt1Win) * 0.5f;
            var midLocal = _canvas.WindowToLocal(midWin);
            float dist = Math.Max(8.0f, Vector.Length(_pt1Win - _pt0Win));
            float nextZoom = Math.Clamp(_pinchStartZoom * (dist / _pinchStartDist), 0.35f, 2.5f);
            float nextPanX = midLocal.X - _pinchAnchorWorld.X * nextZoom;
            float nextPanY = midLocal.Y - _pinchAnchorWorld.Y * nextZoom;

            SetZoom(nextZoom, null);
            SetPanX(nextPanX, null);
            SetPanY(nextPanY, null);
            args.IsHandled = true;
            return;
        }

        if (args.PointIndex != _panPoint) return;
        _pt0Win = args.WindowPoint;
        var delta = args.WindowPoint - _panStartWin;
        SetPanX(_panStartVal.X + delta.X, null);
        SetPanY(_panStartVal.Y + delta.Y, null);
        args.IsHandled = true;
    }

    void OnReleased(object sender, PointerReleasedArgs args)
    {
        if (args.PointIndex == _pinchPoint)
        {
            args.ReleaseCapture(this);
            _pinchPoint = -1;
            _panStartWin = _pt0Win;
            _panStartVal = float2(_panX, _panY);
            args.IsHandled = true;
            return;
        }

        if (args.PointIndex != _panPoint) return;
        args.ReleaseCapture(this);
        if (_pinchPoint != -1)
        {
            _panPoint = _pinchPoint;
            _pinchPoint = -1;
            _pt0Win = _pt1Win;
            _panStartWin = _pt0Win;
            _panStartVal = float2(_panX, _panY);
        }
        else
        {
            _panPoint = -1;
            DesktopCursor.ApplyCursor(PointerCursor.Default);
        }
        args.IsHandled = true;
    }

    void OnLostCapture()
    {
        _panPoint = -1;
        _pinchPoint = -1;
        DesktopCursor.ApplyCursor(PointerCursor.Default);
    }
}

public sealed class NodeDragBehavior : Behavior
{
    public string NodeId { get; set; }

    Element _handle;
    int _pointIndex = -1;
    float2 _startWorld;
    float2 _startNodePos;
    bool _dragStarted;
    Translation _cardTranslation;

    protected override void OnRooted()
    {
        base.OnRooted();
        _handle = Parent as Element;
        if (_handle != null)
        {
            Pointer.Pressed.AddHandler(_handle, OnPressed);
            Pointer.Moved.AddHandler(_handle, OnMoved);
            Pointer.Released.AddHandler(_handle, OnReleased);
        }
    }

    protected override void OnUnrooted()
    {
        if (_handle != null)
        {
            Pointer.Pressed.RemoveHandler(_handle, OnPressed);
            Pointer.Moved.RemoveHandler(_handle, OnMoved);
            Pointer.Released.RemoveHandler(_handle, OnReleased);
            _handle = null;
        }
        _cardTranslation = null;
        _pointIndex = -1;
        base.OnUnrooted();
    }

    Translation FindCardTranslation()
    {
        for (Visual v = Parent; v != null; v = v.Parent)
        {
            for (int i = 0; i < v.Children.Count; i++)
            {
                var tr = v.Children[i] as Translation;
                if (tr != null && v.Parent != null && (string)v.Parent.Name == "nodeLayer")
                    return tr;
            }
        }
        return null;
    }

    void OnPressed(object sender, PointerPressedArgs args)
    {
        if (args.IsHandled || _pointIndex != -1) return;
        if (args.MouseButton == MouseButton.Middle || args.MouseButton == MouseButton.Right)
            return;

        if (!string.IsNullOrEmpty(NodeId))
            ShaderGraphModule.InvokeStudio("selectNode", NodeId);

        var cam = CanvasViewportBehavior.Active;
        if (cam == null) return;

        _cardTranslation = FindCardTranslation();
        if (_cardTranslation == null) return;

        if (!args.TryHardCapture(this, OnLostCapture))
            return;

        _pointIndex = args.PointIndex;
        _startWorld = cam.WindowToWorld(args.WindowPoint);
        _startNodePos = float2(_cardTranslation.X, _cardTranslation.Y);
        _dragStarted = false;
        args.IsHandled = true;
    }

    void OnMoved(object sender, PointerMovedArgs args)
    {
        if (args.PointIndex != _pointIndex) return;
        var cam = CanvasViewportBehavior.Active;
        if (cam == null || string.IsNullOrEmpty(NodeId)) return;

        var delta = cam.WindowToWorld(args.WindowPoint) - _startWorld;
        if (!_dragStarted && (Math.Abs(delta.X) > 1.5f || Math.Abs(delta.Y) > 1.5f))
        {
            _dragStarted = true;
            ShaderGraphModule.InvokeStudio("onNodeMoved", NodeId, (double)_startNodePos.X, (double)_startNodePos.Y, true);
        }
        if (_dragStarted)
        {
            var next = _startNodePos + delta;
            ShaderGraphModule.InvokeStudio("onNodeMoved", NodeId, (double)next.X, (double)next.Y, false);
        }
        args.IsHandled = true;
    }

    void OnReleased(object sender, PointerReleasedArgs args)
    {
        if (args.PointIndex != _pointIndex) return;
        args.ReleaseCapture(this);
        _pointIndex = -1;
        _dragStarted = false;
        args.IsHandled = true;
    }

    void OnLostCapture()
    {
        _pointIndex = -1;
        _dragStarted = false;
    }
}

public sealed class PortSocketBehavior : Behavior
{
    static readonly List<PortSocketBehavior> _activeSockets = new List<PortSocketBehavior>();

    public string NodeId { get; set; }
    public int PortIndex { get; set; }
    public bool IsOutput { get; set; }
    public float4 AccentColor { get; set; }

    Element _el;
    int _pointIndex = -1;
    float2 _startWorld;

    public PortSocketBehavior()
    {
        AccentColor = float4(0.84f, 1.0f, 0.25f, 1.0f);
    }

    protected override void OnRooted()
    {
        base.OnRooted();
        _el = Parent as Element;
        if (!_activeSockets.Contains(this))
            _activeSockets.Add(this);
        if (_el != null)
        {
            Pointer.Pressed.AddHandler(_el, OnPressed);
            Pointer.Moved.AddHandler(_el, OnMoved);
            Pointer.Released.AddHandler(_el, OnReleased);
        }
    }

    protected override void OnUnrooted()
    {
        _activeSockets.Remove(this);
        if (_el != null)
        {
            Pointer.Pressed.RemoveHandler(_el, OnPressed);
            Pointer.Moved.RemoveHandler(_el, OnMoved);
            Pointer.Released.RemoveHandler(_el, OnReleased);
            _el = null;
        }
        if (_pointIndex != -1)
        {
            _pointIndex = -1;
            ShaderGraphEngine.Instance.SetDragWire(false, float2(0.0f), float2(0.0f), AccentColor);
        }
        base.OnUnrooted();
    }

    float2 GetCenterWorld(CanvasViewportBehavior cam)
    {
        if (_el == null || cam == null || cam.CanvasElement == null)
            return float2(0.0f);
        var m = Matrix.Mul(_el.WorldTransform, cam.CanvasElement.WorldTransformInverse);
        var centerLocal = Vector.Transform(float4(_el.ActualSize * 0.5f, 0.0f, 1.0f), m).XY;
        return (centerLocal - float2(cam.PanX, cam.PanY)) / Math.Max(0.1f, cam.Zoom);
    }

    void OnPressed(object sender, PointerPressedArgs args)
    {
        if (args.IsHandled || _pointIndex != -1) return;

        if (args.MouseButton == MouseButton.Right)
        {
            if (!IsOutput && !string.IsNullOrEmpty(NodeId))
                ShaderGraphModule.InvokeStudio("disconnectInputPort", NodeId, PortIndex);
            args.IsHandled = true;
            return;
        }

        if (args.MouseButton == MouseButton.Middle)
            return;

        var cam = CanvasViewportBehavior.Active;
        if (cam == null) return;

        if (!args.TryHardCapture(this, OnLostCapture))
            return;

        _pointIndex = args.PointIndex;
        _startWorld = GetCenterWorld(cam);
        var cur = cam.WindowToWorld(args.WindowPoint);
        ShaderGraphEngine.Instance.SetDragWire(true, IsOutput ? _startWorld : cur, IsOutput ? cur : _startWorld, AccentColor);
        args.IsHandled = true;
    }

    void OnMoved(object sender, PointerMovedArgs args)
    {
        if (args.PointIndex != _pointIndex) return;
        var cam = CanvasViewportBehavior.Active;
        if (cam == null) return;
        var cur = cam.WindowToWorld(args.WindowPoint);
        ShaderGraphEngine.Instance.SetDragWire(true, IsOutput ? _startWorld : cur, IsOutput ? cur : _startWorld, AccentColor);
        args.IsHandled = true;
    }

    void OnReleased(object sender, PointerReleasedArgs args)
    {
        if (args.PointIndex != _pointIndex) return;
        args.ReleaseCapture(this);
        _pointIndex = -1;
        ShaderGraphEngine.Instance.SetDragWire(false, float2(0.0f), float2(0.0f), AccentColor);

        var cam = CanvasViewportBehavior.Active;
        if (cam != null && !string.IsNullOrEmpty(NodeId))
        {
            var dropWorld = cam.WindowToWorld(args.WindowPoint);
            PortSocketBehavior target = FindDropTarget(cam, dropWorld, 34.0f);
            if (target != null)
            {
                if (IsOutput)
                    ShaderGraphModule.InvokeStudio("connectPorts", NodeId, PortIndex, target.NodeId, target.PortIndex);
                else
                    ShaderGraphModule.InvokeStudio("connectPorts", target.NodeId, target.PortIndex, NodeId, PortIndex);
            }
        }
        args.IsHandled = true;
    }

    PortSocketBehavior FindDropTarget(CanvasViewportBehavior cam, float2 dropWorld, float radius)
    {
        float bestSq = radius * radius;
        PortSocketBehavior best = null;
        for (int i = 0; i < _activeSockets.Count; i++)
        {
            var s = _activeSockets[i];
            if (s == this || s.IsOutput == IsOutput || s.NodeId == NodeId)
                continue;
            var d = s.GetCenterWorld(cam) - dropWorld;
            float dSq = d.X * d.X + d.Y * d.Y;
            if (dSq <= bestSq)
            {
                bestSq = dSq;
                best = s;
            }
        }
        return best;
    }

    void OnLostCapture()
    {
        _pointIndex = -1;
        ShaderGraphEngine.Instance.SetDragWire(false, float2(0.0f), float2(0.0f), AccentColor);
    }
}
