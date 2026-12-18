using Uno;
using Uno.Collections;
using Uno.Graphics;
using Uno.Threading;
using Uno.UX;
using Fuse;
using Fuse.Scripting;
using OpenGL;

public sealed class ShaderWire
{
    public string Id;
    public string FromId;
    public string ToId;
    public int ToPort;
    public float2 P0;
    public float2 P1;
    public float4 Color;
    public bool Selected;
    public bool Hovered;
}

public sealed class CompileStatusInfo
{
    public string NodeId;
    public bool Ok;
    public string Error;
    public int Line;
    public double CompileMs;
}

internal sealed class ExportRequest
{
    public int Width;
    public int Height;
    public string FileName;
    public Promise<string> Promise;
}

internal sealed class ShaderNodeState
{
    public string Id;
    public string Type;
    public float4 Params;
    public float4 Color0;
    public float4 Color1;
    public string GlslCode;
    public string In0Id;
    public string In1Id;

    // GL-thread-only resources
    public extern(OPENGL) Framebuffer WorkFb;
    public extern(OPENGL) Framebuffer FeedbackFbB;
    public bool FeedbackFlip;
    public bool FeedbackNeedsClear;
    public extern(OPENGL) GLProgramHandle CustomProgram;
    public bool HasCustomProgram;
    public bool CustomDirty;
    public string CompiledSource;

    public bool CompileOk = true;
    public string CompileError = "";
    public int CompileErrorLine = 0;
    public double CompileMs = 0.0;

    public extern(OPENGL) Texture2D CurrentTexture
    {
        get
        {
            if (Type == "feedback")
            {
                var fb = FeedbackFlip ? FeedbackFbB : WorkFb;
                return fb != null ? fb.ColorBuffer : null;
            }
            return WorkFb != null ? WorkFb.ColorBuffer : null;
        }
    }

    public extern(OPENGL) void DisposeGl()
    {
        if (WorkFb != null) { WorkFb.Dispose(); WorkFb = null; }
        if (FeedbackFbB != null) { FeedbackFbB.Dispose(); FeedbackFbB = null; }
        if (HasCustomProgram)
        {
            GL.DeleteProgram(CustomProgram);
            CustomProgram = GLProgramHandle.Zero;
            HasCustomProgram = false;
        }
        CompiledSource = null;
    }
}

public sealed class ShaderGraphEngine
{
    public static readonly ShaderGraphEngine Instance = new ShaderGraphEngine();

    public const int WorkResolution = 512;

    readonly object _lock = new object();

    // Authoritative graph state guarded by _lock
    readonly Dictionary<string, ShaderNodeState> _nodes = new Dictionary<string, ShaderNodeState>();
    readonly List<ShaderNodeState> _topoOrder = new List<ShaderNodeState>();
    readonly List<ShaderWire> _wires = new List<ShaderWire>();
    readonly List<ShaderNodeState> _pendingDispose = new List<ShaderNodeState>();
    readonly Dictionary<string, CompileStatusInfo> _compileStatuses = new Dictionary<string, CompileStatusInfo>();
    readonly Queue<ExportRequest> _exportQueue = new Queue<ExportRequest>();
    readonly List<ManualResetEvent> _compileWaiters = new List<ManualResetEvent>();

    string _outputNodeId = "";
    bool _graphDirty = true;
    bool _resetFeedbackRequested = false;
    int _wireVersion = 1;

    // Interactive drag wire / knife line state
    bool _dragWireActive;
    float2 _dragP0;
    float2 _dragP1;
    float4 _dragColor = float4(0.84f, 1.0f, 0.25f, 1.0f);

    bool _knifeActive;
    float2 _knifeP0;
    float2 _knifeP1;

    // Playback / pointer state
    float _time = 0.0f;
    bool _paused = false;
    float3 _mouse = float3(0.5f, 0.5f, 0.0f);
    int _lastStepFrame = -1;
    int _lastEvalFrame = -1;
    int _lastOutputFrame = -1;
    double _lastEvalMs = 0.0;

    // GL-thread-only shared resources
    extern(OPENGL) GLBufferHandle _quadVbo;
    bool _quadReady;
    extern(OPENGL) Texture2D _blackTex;
    extern(OPENGL) Framebuffer _outputFb;
    extern(OPENGL) readonly Dictionary<string, GLProgramHandle> _builtinPrograms = new Dictionary<string, GLProgramHandle>();

    public event Action WiresChanged;
    public event Action GraphChanged;
    public event Action<CompileStatusInfo> CompileResultReady;
    public event Action<string> ExportCompleted;

    ShaderGraphEngine() { }

    // -------------------------------------------------------------------------
    // Public state & thread-safe mutation API (callable from JS or UI thread)
    // -------------------------------------------------------------------------

    public float TimeSeconds { get { lock (_lock) { return _time; } } }
    public bool Paused
    {
        get { lock (_lock) { return _paused; } }
        set { lock (_lock) { _paused = value; } NotifyGraphChanged(); }
    }
    public int WireVersion { get { lock (_lock) { return _wireVersion; } } }

    public void ResetTime()
    {
        lock (_lock)
        {
            _time = 0.0f;
            _resetFeedbackRequested = true;
        }
        NotifyGraphChanged();
    }

    public void ResetFeedback()
    {
        lock (_lock) { _resetFeedbackRequested = true; }
        NotifyGraphChanged();
    }

    public void SetMouse(float nx, float ny, bool pressed)
    {
        lock (_lock)
        {
            _mouse = float3(Math.Clamp(nx, 0.0f, 1.0f), Math.Clamp(ny, 0.0f, 1.0f), pressed ? 1.0f : 0.0f);
        }
    }

    public void Step(float dt)
    {
        int frame = UpdateManager.FrameIndex;
        lock (_lock)
        {
            if (frame == _lastStepFrame)
                return;
            _lastStepFrame = frame;
            if (!_paused)
            {
                float clamped = Math.Clamp(dt, 0.0f, 0.08f);
                _time += clamped;
            }
        }
    }

    public bool SetGraphFromJson(string json)
    {
        if (string.IsNullOrEmpty(json))
            return false;
        var parsed = Fuse.Json.Parse(json) as Fuse.IObject;
        if (parsed != null)
            return ApplyGraphObject(parsed);
        return false;
    }

    public bool SetGraphFromObject(Fuse.IObject graphObj)
    {
        if (graphObj != null)
            return ApplyGraphObject(graphObj);
        return false;
    }

    bool ApplyGraphObject(Fuse.IObject graphObj)
    {
        var nodesArr = GetArray(graphObj, "nodes");
        var edgesArr = GetArray(graphObj, "edges");
        var wiresArr = GetArray(graphObj, "wires");
        bool hasDirtyCustom = false;

        lock (_lock)
        {
            var seenIds = new HashSet<string>();
            _outputNodeId = "";

            if (nodesArr != null)
            {
                for (int i = 0; i < nodesArr.Length; i++)
                {
                    var nObj = nodesArr[i] as Fuse.IObject;
                    if (nObj == null) continue;
                    string id = GetString(nObj, "id", "");
                    if (string.IsNullOrEmpty(id)) continue;
                    seenIds.Add(id);

                    string type = NormalizeType(GetString(nObj, "type", "noise"));
                    float4 defP = DefaultParamsFor(type);
                    float4 p = ReadNodeParams(nObj, defP);
                    float4 c0 = GetColor(nObj, "color0", float4(0.84f, 1.0f, 0.25f, 1.0f));
                    float4 c1 = GetColor(nObj, "color1", float4(0.05f, 0.85f, 1.0f, 1.0f));
                    string code = GetString(nObj, "code", "");

                    ShaderNodeState node;
                    if (!_nodes.TryGetValue(id, out node))
                    {
                        node = new ShaderNodeState();
                        node.Id = id;
                        node.Type = type;
                        node.FeedbackNeedsClear = (type == "feedback");
                        _nodes[id] = node;
                    }
                    else if (node.Type != type)
                    {
                        node.Type = type;
                        node.FeedbackNeedsClear = (type == "feedback");
                        node.CustomDirty = true;
                    }

                    node.Params = p;
                    node.Color0 = c0;
                    node.Color1 = c1;
                    node.In0Id = null;
                    node.In1Id = null;

                    if (type == "glsl")
                    {
                        if (string.IsNullOrEmpty(code))
                            code = DefaultCustomGlslBody;
                        if (node.GlslCode != code || !node.HasCustomProgram)
                        {
                            node.GlslCode = code;
                            node.CustomDirty = true;
                            hasDirtyCustom = true;
                        }
                    }

                    if (type == "output")
                        _outputNodeId = id;
                }
            }

            // Retire removed nodes cleanly on GL thread
            var toRemove = new List<string>();
            foreach (var kv in _nodes)
            {
                if (!seenIds.Contains(kv.Key))
                    toRemove.Add(kv.Key);
            }
            for (int i = 0; i < toRemove.Count; i++)
            {
                var rem = _nodes[toRemove[i]];
                _nodes.Remove(toRemove[i]);
                _compileStatuses.Remove(toRemove[i]);
                _pendingDispose.Add(rem);
            }

            // Wire connectivity from edges (supporting both fromNode/toNode and from/to)
            if (edgesArr != null)
            {
                for (int i = 0; i < edgesArr.Length; i++)
                {
                    var eObj = edgesArr[i] as Fuse.IObject;
                    if (eObj == null) continue;
                    string fromId = GetString(eObj, "fromNode", GetString(eObj, "from", ""));
                    string toId = GetString(eObj, "toNode", GetString(eObj, "to", ""));
                    int toPort = (int)Math.Floor(GetFloat(eObj, "toPort", 0.0f) + 0.5f);

                    ShaderNodeState dst = null;
                    if (!string.IsNullOrEmpty(fromId) && !string.IsNullOrEmpty(toId)
                        && _nodes.ContainsKey(fromId) && _nodes.TryGetValue(toId, out dst))
                    {
                        if (toPort == 1) dst.In1Id = fromId;
                        else dst.In0Id = fromId;
                    }
                }
            }

            // Visual Bezier wire geometry (from explicit wires array, or fallback to edges)
            var geomSource = wiresArr ?? edgesArr;
            _wires.Clear();
            if (geomSource != null)
            {
                for (int i = 0; i < geomSource.Length; i++)
                {
                    var wObj = geomSource[i] as Fuse.IObject;
                    if (wObj == null) continue;
                    _wires.Add(ParseWireObject(wObj, i));
                }
            }

            RebuildTopoOrderLocked();
            _graphDirty = true;
            _wireVersion++;
        }

        NotifyGraphChanged();
        NotifyWiresChanged();
        return hasDirtyCustom;
    }

    public void SetWiresFromJson(string json)
    {
        if (string.IsNullOrEmpty(json))
            return;
        var arr = Fuse.Json.Parse(json) as Fuse.IArray;
        if (arr != null)
            ApplyWiresArray(arr);
    }

    public void SetWiresFromArray(Fuse.IArray arr)
    {
        if (arr != null)
            ApplyWiresArray(arr);
    }

    void ApplyWiresArray(Fuse.IArray arr)
    {
        lock (_lock)
        {
            _wires.Clear();
            for (int i = 0; i < arr.Length; i++)
            {
                var eObj = arr[i] as Fuse.IObject;
                if (eObj == null) continue;
                _wires.Add(ParseWireObject(eObj, i));
            }
            _wireVersion++;
        }
        NotifyWiresChanged();
    }

    static ShaderWire ParseWireObject(Fuse.IObject wObj, int index)
    {
        int toPort = (int)Math.Floor(GetFloat(wObj, "toPort", 0.0f) + 0.5f);
        var wire = new ShaderWire();
        wire.Id = GetString(wObj, "id", "e_" + index.ToString());
        wire.FromId = GetString(wObj, "fromNode", GetString(wObj, "from", ""));
        wire.ToId = GetString(wObj, "toNode", GetString(wObj, "to", ""));
        wire.ToPort = toPort;
        wire.P0 = float2(GetFloat(wObj, "x0", 0.0f), GetFloat(wObj, "y0", 0.0f));
        wire.P1 = float2(GetFloat(wObj, "x1", 0.0f), GetFloat(wObj, "y1", 0.0f));
        wire.Color = GetColor(wObj, "color", DefaultWireColor(toPort));
        wire.Selected = GetBool(wObj, "selected", false);
        wire.Hovered = GetBool(wObj, "hovered", false);
        return wire;
    }

    public void SetDragWire(bool active, float2 p0, float2 p1, float4 color)
    {
        lock (_lock)
        {
            _dragWireActive = active;
            _dragP0 = p0;
            _dragP1 = p1;
            _dragColor = color;
            _wireVersion++;
        }
        NotifyWiresChanged();
    }

    public void SetKnifeLine(bool active, float2 p0, float2 p1)
    {
        lock (_lock)
        {
            _knifeActive = active;
            _knifeP0 = p0;
            _knifeP1 = p1;
            _wireVersion++;
        }
        NotifyWiresChanged();
    }

    public void SetParam(string nodeId, int index, float value)
    {
        if (string.IsNullOrEmpty(nodeId) || index < 0 || index > 3)
            return;
        lock (_lock)
        {
            ShaderNodeState node;
            if (_nodes.TryGetValue(nodeId, out node))
            {
                var p = node.Params;
                if (index == 0) p.X = value;
                else if (index == 1) p.Y = value;
                else if (index == 2) p.Z = value;
                else p.W = value;
                node.Params = p;
            }
        }
        NotifyGraphChanged();
    }

    public void SetParams(string nodeId, float4 values)
    {
        if (string.IsNullOrEmpty(nodeId))
            return;
        lock (_lock)
        {
            ShaderNodeState node;
            if (_nodes.TryGetValue(nodeId, out node))
                node.Params = values;
        }
        NotifyGraphChanged();
    }

    public void SetColor(string nodeId, int slot, float4 color)
    {
        if (string.IsNullOrEmpty(nodeId))
            return;
        lock (_lock)
        {
            ShaderNodeState node;
            if (_nodes.TryGetValue(nodeId, out node))
            {
                if (slot == 1) node.Color1 = color;
                else node.Color0 = color;
            }
        }
        NotifyGraphChanged();
    }

    public void SetGlsl(string nodeId, string code)
    {
        if (string.IsNullOrEmpty(nodeId))
            return;
        lock (_lock)
        {
            ShaderNodeState node;
            if (_nodes.TryGetValue(nodeId, out node))
            {
                node.GlslCode = string.IsNullOrEmpty(code) ? DefaultCustomGlslBody : code;
                node.CustomDirty = true;
                _graphDirty = true;
            }
        }
        NotifyGraphChanged();
    }

    public void WaitForPendingCompile(int timeoutMs)
    {
        var ev = new ManualResetEvent(false);
        lock (_lock)
        {
            bool anyDirty = false;
            for (int i = 0; i < _topoOrder.Count; i++)
            {
                var n = _topoOrder[i];
                if (n.Type == "glsl" && (n.CustomDirty || !n.HasCustomProgram))
                {
                    anyDirty = true;
                    break;
                }
            }
            if (!anyDirty)
            {
                ev.Dispose();
                return;
            }
            _compileWaiters.Add(ev);
        }

        NotifyGraphChanged();
        ev.WaitOne(timeoutMs);

        lock (_lock)
        {
            _compileWaiters.Remove(ev);
        }
        ev.Dispose();
    }

    public CompileStatusInfo GetCompileStatus(string nodeId)
    {
        lock (_lock)
        {
            CompileStatusInfo info = null;
            if (!string.IsNullOrEmpty(nodeId) && _compileStatuses.TryGetValue(nodeId, out info))
                return info;
            ShaderNodeState node = null;
            if (!string.IsNullOrEmpty(nodeId) && _nodes.TryGetValue(nodeId, out node))
            {
                return new CompileStatusInfo
                {
                    NodeId = node.Id,
                    Ok = node.CompileOk,
                    Error = node.CompileError ?? "",
                    Line = node.CompileErrorLine,
                    CompileMs = node.CompileMs,
                };
            }
            return null;
        }
    }

    public List<CompileStatusInfo> GetAllCompileStatuses()
    {
        var list = new List<CompileStatusInfo>();
        lock (_lock)
        {
            for (int i = 0; i < _topoOrder.Count; i++)
            {
                var n = _topoOrder[i];
                list.Add(new CompileStatusInfo
                {
                    NodeId = n.Id,
                    Ok = n.CompileOk,
                    Error = n.CompileError ?? "",
                    Line = n.CompileErrorLine,
                    CompileMs = n.CompileMs,
                });
            }
        }
        return list;
    }

    public string GetErrorMapJson()
    {
        lock (_lock)
        {
            var errs = new Dictionary<string, object>();
            for (int i = 0; i < _topoOrder.Count; i++)
            {
                var n = _topoOrder[i];
                if (!n.CompileOk && !string.IsNullOrEmpty(n.CompileError))
                    errs[n.Id] = n.CompileError;
            }
            var root = new Dictionary<string, object>();
            root["errors"] = errs;
            return Fuse.Json.Stringify(root);
        }
    }

    public string GetStatsJson()
    {
        lock (_lock)
        {
            int errCount = 0;
            for (int i = 0; i < _topoOrder.Count; i++)
            {
                if (!_topoOrder[i].CompileOk) errCount++;
            }
            var dict = new Dictionary<string, object>();
            dict["nodeCount"] = _nodes.Count;
            dict["edgeCount"] = _wires.Count;
            dict["time"] = (double)_time;
            dict["paused"] = _paused;
            dict["frame"] = _lastEvalFrame;
            dict["evalMs"] = _lastEvalMs;
            dict["errorCount"] = errCount;
            return Fuse.Json.Stringify(dict);
        }
    }

    public Future<string> RequestExport(int width, int height, string fileName)
    {
        var promise = new Promise<string>();
        var req = new ExportRequest
        {
            Width = width > 0 ? width : 1920,
            Height = height > 0 ? height : 1080,
            FileName = fileName ?? "",
            Promise = promise,
        };
        lock (_lock)
        {
            _exportQueue.Enqueue(req);
        }
        NotifyGraphChanged();
        return promise;
    }

    // -------------------------------------------------------------------------
    // Wire geometry snapshot & fast <0.02 ms hit-testing / knife-cut
    // -------------------------------------------------------------------------

    internal void SnapshotWires(
        List<ShaderWire> dst,
        out bool dragActive, out float2 dragP0, out float2 dragP1, out float4 dragColor,
        out bool knifeActive, out float2 knifeP0, out float2 knifeP1,
        out int version)
    {
        dragActive = false;
        dragP0 = float2(0.0f);
        dragP1 = float2(0.0f);
        dragColor = float4(0.84f, 1.0f, 0.25f, 1.0f);
        knifeActive = false;
        knifeP0 = float2(0.0f);
        knifeP1 = float2(0.0f);
        version = 0;
        dst.Clear();
        lock (_lock)
        {
            for (int i = 0; i < _wires.Count; i++)
                dst.Add(_wires[i]);
            dragActive = _dragWireActive;
            dragP0 = _dragP0;
            dragP1 = _dragP1;
            dragColor = _dragColor;
            knifeActive = _knifeActive;
            knifeP0 = _knifeP0;
            knifeP1 = _knifeP1;
            version = _wireVersion;
        }
    }

    public static void ComputeBezierControls(float2 p0, float2 p1, out float2 c0, out float2 c1)
    {
        float dx = Math.Abs(p1.X - p0.X);
        float dy = Math.Abs(p1.Y - p0.Y);
        float span = Math.Clamp(dx * 0.52f + dy * 0.14f, 44.0f, 220.0f);
        if (p1.X < p0.X)
            span = Math.Max(span, Math.Min(220.0f, 80.0f + (p0.X - p1.X) * 0.35f));
        c0 = float2(p0.X + span, p0.Y);
        c1 = float2(p1.X - span, p1.Y);
    }

    public static float2 EvalCubic(float2 p0, float2 c0, float2 c1, float2 p1, float t)
    {
        float u = 1.0f - t;
        float uu = u * u;
        float tt = t * t;
        return p0 * (uu * u) + c0 * (3.0f * uu * t) + c1 * (3.0f * u * tt) + p1 * (tt * t);
    }

    public string HitTestWire(float2 worldPt, float radius)
    {
        float rSq = radius * radius;
        string bestId = "";
        float bestDistSq = rSq;

        lock (_lock)
        {
            for (int i = 0; i < _wires.Count; i++)
            {
                var w = _wires[i];
                float2 c0, c1;
                ComputeBezierControls(w.P0, w.P1, out c0, out c1);

                float minX = Math.Min(Math.Min(w.P0.X, w.P1.X), Math.Min(c0.X, c1.X)) - radius;
                float maxX = Math.Max(Math.Max(w.P0.X, w.P1.X), Math.Max(c0.X, c1.X)) + radius;
                float minY = Math.Min(Math.Min(w.P0.Y, w.P1.Y), Math.Min(c0.Y, c1.Y)) - radius;
                float maxY = Math.Max(Math.Max(w.P0.Y, w.P1.Y), Math.Max(c0.Y, c1.Y)) + radius;
                if (worldPt.X < minX || worldPt.X > maxX || worldPt.Y < minY || worldPt.Y > maxY)
                    continue;

                const int segs = 20;
                float2 prev = w.P0;
                for (int s = 1; s <= segs; s++)
                {
                    float2 cur = EvalCubic(w.P0, c0, c1, w.P1, (float)s / (float)segs);
                    float d2 = PointToSegmentDistSq(worldPt, prev, cur);
                    if (d2 <= bestDistSq)
                    {
                        bestDistSq = d2;
                        bestId = w.Id;
                    }
                    prev = cur;
                }
            }
        }
        return bestId;
    }

    public List<string> CutWires(float2 a, float2 b)
    {
        var hit = new List<string>();
        lock (_lock)
        {
            for (int i = 0; i < _wires.Count; i++)
            {
                var w = _wires[i];
                float2 c0, c1;
                ComputeBezierControls(w.P0, w.P1, out c0, out c1);

                const int segs = 24;
                float2 prev = w.P0;
                for (int s = 1; s <= segs; s++)
                {
                    float2 cur = EvalCubic(w.P0, c0, c1, w.P1, (float)s / (float)segs);
                    if (SegmentsIntersect(a, b, prev, cur))
                    {
                        hit.Add(w.Id);
                        break;
                    }
                    prev = cur;
                }
            }
        }
        return hit;
    }

    static float PointToSegmentDistSq(float2 p, float2 a, float2 b)
    {
        float2 ab = b - a;
        float lenSq = ab.X * ab.X + ab.Y * ab.Y;
        if (lenSq < 1e-6f)
        {
            float2 d = p - a;
            return d.X * d.X + d.Y * d.Y;
        }
        float t = Math.Clamp(((p.X - a.X) * ab.X + (p.Y - a.Y) * ab.Y) / lenSq, 0.0f, 1.0f);
        float2 proj = a + ab * t;
        float2 diff = p - proj;
        return diff.X * diff.X + diff.Y * diff.Y;
    }

    static float Cross2(float2 a, float2 b) { return a.X * b.Y - a.Y * b.X; }

    static bool SegmentsIntersect(float2 p1, float2 p2, float2 q1, float2 q2)
    {
        float2 r = p2 - p1;
        float2 s = q2 - q1;
        float denom = Cross2(r, s);
        if (Math.Abs(denom) < 1e-6f)
            return false;
        float2 qp = q1 - p1;
        float t = Cross2(qp, s) / denom;
        float u = Cross2(qp, r) / denom;
        return t >= 0.0f && t <= 1.0f && u >= 0.0f && u <= 1.0f;
    }

    // -------------------------------------------------------------------------
    // GL-Thread Evaluation, Thumbnails, Output Pass, and 1080p Export
    // -------------------------------------------------------------------------

    public extern(OPENGL) void EnsureEvaluated(DrawContext dc)
    {
        int frame = UpdateManager.FrameIndex;
        if (frame == _lastEvalFrame && !_graphDirty && !_resetFeedbackRequested)
            return;

        double t0 = Uno.Diagnostics.Clock.GetSeconds();
        EnsureSharedGlResources();
        FlushDisposals();

        List<ShaderNodeState> order = null;
        float t = 0.0f;
        float3 mouse = float3(0.5f, 0.5f, 0.0f);
        bool resetFb = false;
        lock (_lock)
        {
            order = new List<ShaderNodeState>(_topoOrder.Count);
            for (int i = 0; i < _topoOrder.Count; i++)
                order.Add(_topoOrder[i]);
            t = _time;
            mouse = _mouse;
            resetFb = _resetFeedbackRequested;
            _resetFeedbackRequested = false;
            _graphDirty = false;
        }

        for (int i = 0; i < order.Count; i++)
        {
            var node = order[i];
            EnsureNodeGlResources(dc, node, resetFb);

            GLProgramHandle prog = ResolveNodeProgram(node);
            if (prog == GLProgramHandle.Zero)
                continue;

            Texture2D in0Tex = ResolveInputTexture(node.In0Id);
            Texture2D in1Tex = ResolveInputTexture(node.In1Id);
            bool hasIn0 = in0Tex != null;
            bool hasIn1 = in1Tex != null;

            Framebuffer dstFb;
            Texture2D prevTex = null;
            if (node.Type == "feedback")
            {
                if (node.FeedbackFlip)
                {
                    prevTex = node.FeedbackFbB.ColorBuffer;
                    dstFb = node.WorkFb;
                }
                else
                {
                    prevTex = node.WorkFb.ColorBuffer;
                    dstFb = node.FeedbackFbB;
                }
            }
            else
            {
                dstFb = node.WorkFb;
            }

            float4 p = float4(0.0f);
            float4 c0 = float4(1.0f);
            float4 c1 = float4(1.0f);
            lock (_lock)
            {
                p = node.Params;
                c0 = node.Color0;
                c1 = node.Color1;
            }

            RunFullscreenPass(
                dc, dstFb, prog,
                in0Tex ?? _blackTex,
                in1Tex ?? _blackTex,
                prevTex ?? _blackTex,
                hasIn0, hasIn1,
                t, float2((float)dstFb.Size.X, (float)dstFb.Size.Y), mouse,
                p, c0, c1);

            if (node.Type == "feedback")
                node.FeedbackFlip = !node.FeedbackFlip;
        }

        SignalCompileWaiters();
        _lastEvalFrame = frame;
        _lastEvalMs = (Uno.Diagnostics.Clock.GetSeconds() - t0) * 1000.0;
    }

    void SignalCompileWaiters()
    {
        lock (_lock)
        {
            for (int i = 0; i < _compileWaiters.Count; i++)
            {
                try { _compileWaiters[i].Set(); } catch (Exception) { }
            }
            _compileWaiters.Clear();
        }
    }

    public extern(OPENGL) Texture2D GetNodeTexture(string nodeId)
    {
        if (string.IsNullOrEmpty(nodeId))
            return null;
        lock (_lock)
        {
            ShaderNodeState node;
            if (_nodes.TryGetValue(nodeId, out node))
                return node.CurrentTexture;
        }
        return null;
    }

    public extern(OPENGL) Texture2D RenderOutput(DrawContext dc, int2 pixelSize)
    {
        EnsureEvaluated(dc);
        ProcessPendingExports(dc);

        int w = Math.Clamp(pixelSize.X, 64, 2048);
        int h = Math.Clamp(pixelSize.Y, 64, 2048);
        int2 size = int2(w, h);

        bool resized = (_outputFb == null || _outputFb.Size != size);
        if (resized)
        {
            if (_outputFb != null) _outputFb.Dispose();
            _outputFb = CreateLinearFb(size);
        }

        int frame = UpdateManager.FrameIndex;
        if (frame != _lastOutputFrame || resized)
        {
            ShaderNodeState outNode = null;
            float t = 0.0f;
            float3 mouse = float3(0.5f, 0.5f, 0.0f);
            lock (_lock)
            {
                if (!string.IsNullOrEmpty(_outputNodeId))
                    _nodes.TryGetValue(_outputNodeId, out outNode);
                if (outNode == null && _topoOrder.Count > 0)
                    outNode = _topoOrder[_topoOrder.Count - 1];
                t = _time;
                mouse = _mouse;
            }

            if (outNode != null)
            {
                if (outNode.Type == "output")
                {
                    GLProgramHandle prog = GetOrBuildBuiltin("output");
                    Texture2D in0Tex = ResolveInputTexture(outNode.In0Id);
                    float4 p = float4(1.0f);
                    float4 c0 = float4(1.0f);
                    float4 c1 = float4(1.0f);
                    lock (_lock) { p = outNode.Params; c0 = outNode.Color0; c1 = outNode.Color1; }
                    RunFullscreenPass(
                        dc, _outputFb, prog,
                        in0Tex ?? _blackTex, _blackTex, _blackTex,
                        in0Tex != null, false,
                        t, float2((float)w, (float)h), mouse,
                        p, c0, c1);
                }
                else
                {
                    GLProgramHandle prog = GetOrBuildBuiltin("output");
                    Texture2D src = outNode.CurrentTexture;
                    RunFullscreenPass(
                        dc, _outputFb, prog,
                        src ?? _blackTex, _blackTex, _blackTex,
                        src != null, false,
                        t, float2((float)w, (float)h), mouse,
                        float4(1.0f, 1.0f, 1.0f, 0.0f), float4(1.0f), float4(1.0f));
                }
            }
            else
            {
                dc.PushRenderTarget(_outputFb);
                dc.Clear(float4(0.043f, 0.051f, 0.071f, 1.0f));
                dc.PopRenderTarget();
            }
            _lastOutputFrame = frame;
        }

        return _outputFb.ColorBuffer;
    }

    internal extern(OPENGL) byte[] RenderForExport(DrawContext dc, int width, int height)
    {
        EnsureSharedGlResources();
        int2 size = int2(width, height);

        List<ShaderNodeState> order = null;
        string outId = "";
        float t = 0.0f;
        float3 mouse = float3(0.5f, 0.5f, 0.0f);
        lock (_lock)
        {
            order = new List<ShaderNodeState>(_topoOrder.Count);
            for (int i = 0; i < _topoOrder.Count; i++)
                order.Add(_topoOrder[i]);
            outId = _outputNodeId;
            t = _time;
            mouse = _mouse;
        }

        var tempFbs = new Dictionary<string, Framebuffer>();
        Framebuffer finalFb = null;
        try
        {
            for (int i = 0; i < order.Count; i++)
            {
                var node = order[i];
                var fb = CreateLinearFb(size);
                tempFbs[node.Id] = fb;

                GLProgramHandle prog = ResolveNodeProgram(node);
                if (prog == GLProgramHandle.Zero)
                    continue;

                Texture2D in0Tex = null;
                Texture2D in1Tex = null;
                Framebuffer tmp = null;
                if (!string.IsNullOrEmpty(node.In0Id) && tempFbs.TryGetValue(node.In0Id, out tmp))
                    in0Tex = tmp.ColorBuffer;
                if (!string.IsNullOrEmpty(node.In1Id) && tempFbs.TryGetValue(node.In1Id, out tmp))
                    in1Tex = tmp.ColorBuffer;

                Texture2D prevTex = null;
                if (node.Type == "feedback")
                    prevTex = node.CurrentTexture;

                float4 p = float4(0.0f);
                float4 c0 = float4(1.0f);
                float4 c1 = float4(1.0f);
                lock (_lock) { p = node.Params; c0 = node.Color0; c1 = node.Color1; }

                RunFullscreenPass(
                    dc, fb, prog,
                    in0Tex ?? _blackTex,
                    in1Tex ?? _blackTex,
                    prevTex ?? _blackTex,
                    in0Tex != null, in1Tex != null,
                    t, float2((float)width, (float)height), mouse,
                    p, c0, c1);
            }

            if (!string.IsNullOrEmpty(outId) && tempFbs.ContainsKey(outId))
                finalFb = tempFbs[outId];
            else if (order.Count > 0 && tempFbs.ContainsKey(order[order.Count - 1].Id))
                finalFb = tempFbs[order[order.Count - 1].Id];

            if (finalFb == null)
            {
                finalFb = CreateLinearFb(size);
                tempFbs["__empty__"] = finalFb;
                dc.PushRenderTarget(finalFb);
                dc.Clear(float4(0.043f, 0.051f, 0.071f, 1.0f));
                dc.PopRenderTarget();
            }

            var pixels = new byte[width * height * 4];
            dc.PushRenderTarget(finalFb);
            GL.PixelStore(GLPixelStoreParameter.PackAlignment, 1);
            GL.ReadPixels(0, 0, width, height, GLPixelFormat.Rgba, GLPixelType.UnsignedByte, pixels);
            dc.PopRenderTarget();
            return pixels;
        }
        finally
        {
            foreach (var kv in tempFbs)
            {
                if (kv.Value != null)
                    kv.Value.Dispose();
            }
        }
    }

    extern(OPENGL) void ProcessPendingExports(DrawContext dc)
    {
        while (true)
        {
            ExportRequest req = null;
            lock (_lock)
            {
                if (_exportQueue.Count > 0)
                    req = _exportQueue.Dequeue();
            }
            if (req == null)
                break;

            try
            {
                string path = PngExporter.ExportCurrentGraph(dc, this, req.Width, req.Height, req.FileName);
                req.Promise.Resolve(path);
                var handler = ExportCompleted;
                if (handler != null) handler(path);
            }
            catch (Exception e)
            {
                req.Promise.Reject(e);
            }
        }
    }

    // -------------------------------------------------------------------------
    // Internal GL Helpers & Compilation
    // -------------------------------------------------------------------------

    extern(OPENGL) void EnsureSharedGlResources()
    {
        if (!_quadReady)
        {
            var verts = new float[]
            {
                -1.0f, -1.0f,
                 1.0f, -1.0f,
                -1.0f,  1.0f,
                 1.0f,  1.0f,
            };
            _quadVbo = GL.CreateBuffer();
            GL.BindBuffer(GLBufferTarget.ArrayBuffer, _quadVbo);
            var pin = Uno.Runtime.InteropServices.GCHandle.Alloc(verts, Uno.Runtime.InteropServices.GCHandleType.Pinned);
            try
            {
                GL.BufferData(GLBufferTarget.ArrayBuffer, verts.Length * 4, pin.AddrOfPinnedObject(), GLBufferUsage.StaticDraw);
            }
            finally
            {
                pin.Free();
            }
            GL.BindBuffer(GLBufferTarget.ArrayBuffer, GLBufferHandle.Zero);
            _quadReady = true;
        }

        if (_blackTex == null)
        {
            _blackTex = new Texture2D(int2(1, 1), Format.RGBA8888, false);
            var zero = new byte[] { 0, 0, 0, 255 };
            _blackTex.Update(zero);
            ConfigureTextureClampLinear(_blackTex.GLTextureHandle);
        }
    }

    extern(OPENGL) static Framebuffer CreateLinearFb(int2 size)
    {
        var fb = new Framebuffer(size, Format.RGBA8888, FramebufferFlags.None);
        ConfigureTextureClampLinear(fb.ColorBuffer.GLTextureHandle);
        return fb;
    }

    extern(OPENGL) static void ConfigureTextureClampLinear(GLTextureHandle tex)
    {
        GL.BindTexture(GLTextureTarget.Texture2D, tex);
        GL.TexParameter(GLTextureTarget.Texture2D, GLTextureParameterName.MinFilter, GLTextureParameterValue.Linear);
        GL.TexParameter(GLTextureTarget.Texture2D, GLTextureParameterName.MagFilter, GLTextureParameterValue.Linear);
        GL.TexParameter(GLTextureTarget.Texture2D, GLTextureParameterName.WrapS, GLTextureParameterValue.ClampToEdge);
        GL.TexParameter(GLTextureTarget.Texture2D, GLTextureParameterName.WrapT, GLTextureParameterValue.ClampToEdge);
        GL.BindTexture(GLTextureTarget.Texture2D, GLTextureHandle.Zero);
    }

    extern(OPENGL) void FlushDisposals()
    {
        List<ShaderNodeState> dead = null;
        lock (_lock)
        {
            if (_pendingDispose.Count > 0)
            {
                dead = new List<ShaderNodeState>(_pendingDispose.Count);
                for (int i = 0; i < _pendingDispose.Count; i++)
                    dead.Add(_pendingDispose[i]);
                _pendingDispose.Clear();
            }
        }
        if (dead != null)
        {
            for (int i = 0; i < dead.Count; i++)
                dead[i].DisposeGl();
        }
    }

    extern(OPENGL) void EnsureNodeGlResources(DrawContext dc, ShaderNodeState node, bool forceResetFeedback)
    {
        int2 size = int2(WorkResolution, WorkResolution);
        if (node.WorkFb == null || node.WorkFb.Size != size)
        {
            if (node.WorkFb != null) node.WorkFb.Dispose();
            node.WorkFb = CreateLinearFb(size);
            if (node.Type == "feedback")
                node.FeedbackNeedsClear = true;
        }

        if (node.Type == "feedback")
        {
            if (node.FeedbackFbB == null || node.FeedbackFbB.Size != size)
            {
                if (node.FeedbackFbB != null) node.FeedbackFbB.Dispose();
                node.FeedbackFbB = CreateLinearFb(size);
                node.FeedbackNeedsClear = true;
            }
            if (forceResetFeedback || node.FeedbackNeedsClear)
            {
                dc.PushRenderTarget(node.WorkFb);
                dc.Clear(float4(0.0f, 0.0f, 0.0f, 1.0f));
                dc.PopRenderTarget();
                dc.PushRenderTarget(node.FeedbackFbB);
                dc.Clear(float4(0.0f, 0.0f, 0.0f, 1.0f));
                dc.PopRenderTarget();
                node.FeedbackFlip = false;
                node.FeedbackNeedsClear = false;
            }
        }
    }

    extern(OPENGL) Texture2D ResolveInputTexture(string nodeId)
    {
        if (string.IsNullOrEmpty(nodeId))
            return null;
        lock (_lock)
        {
            ShaderNodeState src;
            if (_nodes.TryGetValue(nodeId, out src))
                return src.CurrentTexture;
        }
        return null;
    }

    extern(OPENGL) GLProgramHandle ResolveNodeProgram(ShaderNodeState node)
    {
        if (node.Type == "glsl")
        {
            string code = DefaultCustomGlslBody;
            bool dirty = false;
            lock (_lock)
            {
                code = string.IsNullOrEmpty(node.GlslCode) ? DefaultCustomGlslBody : node.GlslCode;
                dirty = node.CustomDirty || !node.HasCustomProgram || node.CompiledSource != code;
                node.CustomDirty = false;
            }

            if (dirty)
            {
                CompileCustomGlsl(node, code);
            }
            return node.HasCustomProgram ? node.CustomProgram : GLProgramHandle.Zero;
        }

        return GetOrBuildBuiltin(node.Type);
    }

    extern(OPENGL) void CompileCustomGlsl(ShaderNodeState node, string userBody)
    {
        double t0 = Uno.Diagnostics.Clock.GetSeconds();
        string fullFrag = CustomGlslPrefix + userBody + CustomGlslSuffix;
        int prefixLines = CountLines(CustomGlslPrefix);

        string errLog;
        GLProgramHandle prog;
        bool ok = TryBuildProgram(FullscreenVertexShader, fullFrag, out prog, out errLog);
        double elapsedMs = (Uno.Diagnostics.Clock.GetSeconds() - t0) * 1000.0;

        int errLine = 0;
        string cleanError = "";

        if (ok)
        {
            if (node.HasCustomProgram)
                GL.DeleteProgram(node.CustomProgram);
            node.CustomProgram = prog;
            node.HasCustomProgram = true;
            node.CompiledSource = userBody;
        }
        else
        {
            cleanError = FormatGlslError(errLog, prefixLines, out errLine);
            node.CompiledSource = userBody;
            if (!node.HasCustomProgram)
            {
                string ignored;
                GLProgramHandle fallback;
                if (TryBuildProgram(FullscreenVertexShader, CustomGlslPrefix + DefaultCustomGlslBody + CustomGlslSuffix, out fallback, out ignored))
                {
                    node.CustomProgram = fallback;
                    node.HasCustomProgram = true;
                }
            }
        }

        var info = new CompileStatusInfo
        {
            NodeId = node.Id,
            Ok = ok,
            Error = cleanError,
            Line = errLine,
            CompileMs = elapsedMs,
        };

        lock (_lock)
        {
            node.CompileOk = ok;
            node.CompileError = cleanError;
            node.CompileErrorLine = errLine;
            node.CompileMs = elapsedMs;
            _compileStatuses[node.Id] = info;
        }

        var handler = CompileResultReady;
        if (handler != null)
            handler(info);
    }

    extern(OPENGL) GLProgramHandle GetOrBuildBuiltin(string type)
    {
        GLProgramHandle existing;
        if (_builtinPrograms.TryGetValue(type, out existing))
            return existing;

        string frag = BuiltinFragmentFor(type);
        GLProgramHandle prog;
        string err;
        if (TryBuildProgram(FullscreenVertexShader, frag, out prog, out err))
        {
            _builtinPrograms[type] = prog;
            return prog;
        }

        debug_log "ShaderGraphEngine failed to compile builtin '" + type + "': " + err;
        return GLProgramHandle.Zero;
    }

    extern(OPENGL) static bool TryBuildProgram(string vertSrc, string fragSrc, out GLProgramHandle program, out string errorLog)
    {
        program = GLProgramHandle.Zero;
        errorLog = "";

        var vs = GL.CreateShader(GLShaderType.VertexShader);
        GL.ShaderSource(vs, vertSrc);
        GL.CompileShader(vs);
        if (GL.GetShaderParameter(vs, GLShaderParameter.CompileStatus) == 0)
        {
            errorLog = "Vertex shader: " + GL.GetShaderInfoLog(vs);
            GL.DeleteShader(vs);
            return false;
        }

        var fs = GL.CreateShader(GLShaderType.FragmentShader);
        GL.ShaderSource(fs, fragSrc);
        GL.CompileShader(fs);
        if (GL.GetShaderParameter(fs, GLShaderParameter.CompileStatus) == 0)
        {
            errorLog = GL.GetShaderInfoLog(fs);
            GL.DeleteShader(vs);
            GL.DeleteShader(fs);
            return false;
        }

        var p = GL.CreateProgram();
        GL.AttachShader(p, vs);
        GL.AttachShader(p, fs);
        GL.BindAttribLocation(p, 0, "aPos");
        GL.LinkProgram(p);
        GL.DeleteShader(vs);
        GL.DeleteShader(fs);

        if (GL.GetProgramParameter(p, GLProgramParameter.LinkStatus) == 0)
        {
            errorLog = "Link error: " + GL.GetProgramInfoLog(p);
            GL.DeleteProgram(p);
            return false;
        }

        program = p;
        return true;
    }

    extern(OPENGL) void RunFullscreenPass(
        DrawContext dc,
        Framebuffer target,
        GLProgramHandle prog,
        Texture2D in0,
        Texture2D in1,
        Texture2D prev,
        bool hasIn0,
        bool hasIn1,
        float time,
        float2 resolution,
        float3 mouse,
        float4 p,
        float4 c0,
        float4 c1)
    {
        dc.PushRenderTarget(target);

        GL.Disable(GLEnableCap.Blend);
        GL.Disable(GLEnableCap.DepthTest);
        GL.Disable(GLEnableCap.CullFace);
        GL.ColorMask(true, true, true, true);

        GL.UseProgram(prog);

        GL.ActiveTexture(GLTextureUnit.Texture0);
        GL.BindTexture(GLTextureTarget.Texture2D, in0.GLTextureHandle);
        SetUniformInt(prog, "uIn0", 0);

        GL.ActiveTexture(GLTextureUnit.Texture1);
        GL.BindTexture(GLTextureTarget.Texture2D, in1.GLTextureHandle);
        SetUniformInt(prog, "uIn1", 1);

        GL.ActiveTexture(GLTextureUnit.Texture2);
        GL.BindTexture(GLTextureTarget.Texture2D, prev.GLTextureHandle);
        SetUniformInt(prog, "uPrev", 2);

        SetUniformFloat(prog, "uHasIn0", hasIn0 ? 1.0f : 0.0f);
        SetUniformFloat(prog, "uHasIn1", hasIn1 ? 1.0f : 0.0f);
        SetUniformFloat(prog, "uTime", time);
        SetUniformVec2(prog, "uResolution", resolution);
        SetUniformVec3(prog, "uMouse", mouse);
        SetUniformFloat(prog, "uP0", p.X);
        SetUniformFloat(prog, "uP1", p.Y);
        SetUniformFloat(prog, "uP2", p.Z);
        SetUniformFloat(prog, "uP3", p.W);
        SetUniformVec4(prog, "uColor0", c0);
        SetUniformVec4(prog, "uColor1", c1);

        GL.BindBuffer(GLBufferTarget.ArrayBuffer, _quadVbo);
        GL.EnableVertexAttribArray(0);
        GL.VertexAttribPointer(0, 2, GLDataType.Float, false, 8, 0);
        GL.DrawArrays(GLPrimitiveType.TriangleStrip, 0, 4);

        GL.DisableVertexAttribArray(0);
        GL.BindBuffer(GLBufferTarget.ArrayBuffer, GLBufferHandle.Zero);
        GL.ActiveTexture(GLTextureUnit.Texture2);
        GL.BindTexture(GLTextureTarget.Texture2D, GLTextureHandle.Zero);
        GL.ActiveTexture(GLTextureUnit.Texture1);
        GL.BindTexture(GLTextureTarget.Texture2D, GLTextureHandle.Zero);
        GL.ActiveTexture(GLTextureUnit.Texture0);
        GL.BindTexture(GLTextureTarget.Texture2D, GLTextureHandle.Zero);
        GL.UseProgram(GLProgramHandle.Zero);

        dc.PopRenderTarget();
    }

    extern(OPENGL) static void SetUniformInt(GLProgramHandle prog, string name, int v)
    {
        int loc = GL.GetUniformLocation(prog, name);
        if (loc >= 0) GL.Uniform1(loc, v);
    }

    extern(OPENGL) static void SetUniformFloat(GLProgramHandle prog, string name, float v)
    {
        int loc = GL.GetUniformLocation(prog, name);
        if (loc >= 0) GL.Uniform1(loc, v);
    }

    extern(OPENGL) static void SetUniformVec2(GLProgramHandle prog, string name, float2 v)
    {
        int loc = GL.GetUniformLocation(prog, name);
        if (loc >= 0) GL.Uniform2(loc, v);
    }

    extern(OPENGL) static void SetUniformVec3(GLProgramHandle prog, string name, float3 v)
    {
        int loc = GL.GetUniformLocation(prog, name);
        if (loc >= 0) GL.Uniform3(loc, v);
    }

    extern(OPENGL) static void SetUniformVec4(GLProgramHandle prog, string name, float4 v)
    {
        int loc = GL.GetUniformLocation(prog, name);
        if (loc >= 0) GL.Uniform4(loc, v);
    }

    // -------------------------------------------------------------------------
    // Topological Sort (cycle-safe) & Error Line Mapping
    // -------------------------------------------------------------------------

    void RebuildTopoOrderLocked()
    {
        _topoOrder.Clear();
        var indegree = new Dictionary<string, int>();
        var dependents = new Dictionary<string, List<string>>();

        foreach (var kv in _nodes)
        {
            indegree[kv.Key] = 0;
            dependents[kv.Key] = new List<string>();
        }

        foreach (var kv in _nodes)
        {
            var n = kv.Value;
            if (!string.IsNullOrEmpty(n.In0Id) && _nodes.ContainsKey(n.In0Id) && n.In0Id != n.Id)
            {
                dependents[n.In0Id].Add(n.Id);
                indegree[n.Id] = indegree[n.Id] + 1;
            }
            if (!string.IsNullOrEmpty(n.In1Id) && _nodes.ContainsKey(n.In1Id) && n.In1Id != n.Id && n.In1Id != n.In0Id)
            {
                dependents[n.In1Id].Add(n.Id);
                indegree[n.Id] = indegree[n.Id] + 1;
            }
        }

        var queue = new Queue<string>();
        foreach (var kv in indegree)
        {
            if (kv.Value == 0)
                queue.Enqueue(kv.Key);
        }

        var visited = new HashSet<string>();
        while (queue.Count > 0)
        {
            string id = queue.Dequeue();
            if (visited.Contains(id)) continue;
            visited.Add(id);
            _topoOrder.Add(_nodes[id]);

            var deps = dependents[id];
            for (int i = 0; i < deps.Count; i++)
            {
                string dId = deps[i];
                int nextDeg = indegree[dId] - 1;
                indegree[dId] = nextDeg;
                if (nextDeg == 0)
                    queue.Enqueue(dId);
            }
        }

        foreach (var kv in _nodes)
        {
            if (!visited.Contains(kv.Key))
                _topoOrder.Add(kv.Value);
        }
    }

    static int CountLines(string text)
    {
        int count = 0;
        for (int i = 0; i < text.Length; i++)
        {
            if (text[i] == '\n') count++;
        }
        return count;
    }

    static string FormatGlslError(string rawLog, int prefixLines, out int userLine)
    {
        userLine = 0;
        if (string.IsNullOrEmpty(rawLog))
            return "GLSL compilation failed";

        var lines = rawLog.Split('\n');
        string first = "";
        for (int i = 0; i < lines.Length; i++)
        {
            string trimmed = lines[i].Trim();
            if (trimmed.Length == 0) continue;
            first = trimmed;
            break;
        }
        if (first.Length == 0)
            return "GLSL compilation failed";

        int rawLine = 0;
        string message = first;
        int colon1 = first.IndexOf(':');
        if (colon1 >= 0 && first.StartsWith("ERROR"))
        {
            int colon2 = first.IndexOf(':', colon1 + 1);
            int colon3 = colon2 >= 0 ? first.IndexOf(':', colon2 + 1) : -1;
            if (colon2 >= 0 && colon3 > colon2)
            {
                string numStr = first.Substring(colon2 + 1, colon3 - colon2 - 1).Trim();
                int parsed;
                if (TryParsePositiveInt(numStr, out parsed))
                {
                    rawLine = parsed;
                    message = first.Substring(colon3 + 1).Trim();
                }
            }
        }
        else
        {
            int lp = first.IndexOf('(');
            int rp = lp >= 0 ? first.IndexOf(')', lp + 1) : -1;
            if (lp >= 0 && rp > lp)
            {
                string numStr = first.Substring(lp + 1, rp - lp - 1).Trim();
                int parsed;
                if (TryParsePositiveInt(numStr, out parsed))
                {
                    rawLine = parsed;
                    int c = first.IndexOf(':', rp + 1);
                    if (c >= 0) message = first.Substring(c + 1).Trim();
                }
            }
        }

        if (rawLine > 0)
        {
            userLine = Math.Max(1, rawLine - prefixLines);
            return "Line " + userLine.ToString() + ": " + message;
        }

        return message;
    }

    static bool TryParsePositiveInt(string s, out int result)
    {
        result = 0;
        if (string.IsNullOrEmpty(s)) return false;
        int val = 0;
        for (int i = 0; i < s.Length; i++)
        {
            char c = s[i];
            if (c < '0' || c > '9') return false;
            val = val * 10 + ((int)c - (int)'0');
        }
        result = val;
        return true;
    }

    // -------------------------------------------------------------------------
    // JSON / Hex Color / Type Helpers
    // -------------------------------------------------------------------------

    static string NormalizeType(string t)
    {
        if (string.IsNullOrEmpty(t)) return "noise";
        string low = t.ToLower();
        if (low == "noise" || low == "voronoi" || low == "warp" || low == "kaleido"
            || low == "ramp" || low == "fx" || low == "blend" || low == "feedback"
            || low == "glsl" || low == "output")
            return low;
        return "noise";
    }

    static float4 DefaultParamsFor(string type)
    {
        if (type == "noise")    return float4(3.5f, 5.0f, 0.45f, 0.35f);
        if (type == "voronoi")  return float4(5.0f, 0.85f, 0.60f, 0.55f);
        if (type == "warp")     return float4(0.32f, 2.6f, 0.50f, 0.65f);
        if (type == "kaleido")  return float4(6.0f, 0.50f, 1.15f, 0.25f);
        if (type == "ramp")     return float4(1.0f, 0.0f, 1.15f, 0.35f);
        if (type == "fx")       return float4(0.35f, 0.30f, 0.10f, 0.40f);
        if (type == "blend")    return float4(0.55f, 1.0f, 1.0f, 0.0f);
        if (type == "feedback") return float4(0.92f, 0.025f, 0.015f, 0.012f);
        if (type == "glsl")     return float4(0.50f, 0.45f, 0.70f, 0.75f);
        return float4(1.05f, 1.0f, 1.10f, 0.18f);
    }

    static float4 DefaultWireColor(int toPort)
    {
        if (toPort == 1) return float4(0.22f, 0.88f, 1.0f, 0.95f);
        return float4(0.84f, 1.0f, 0.25f, 0.95f);
    }

    static float4 ReadNodeParams(Fuse.IObject nObj, float4 def)
    {
        if (nObj.ContainsKey("p0") || nObj.ContainsKey("p1") || nObj.ContainsKey("p2") || nObj.ContainsKey("p3"))
        {
            return float4(
                GetFloat(nObj, "p0", def.X),
                GetFloat(nObj, "p1", def.Y),
                GetFloat(nObj, "p2", def.Z),
                GetFloat(nObj, "p3", def.W));
        }
        return GetFloat4Array(nObj, "params", def);
    }

    static string GetString(Fuse.IObject o, string key, string fallback)
    {
        if (o == null || !o.ContainsKey(key)) return fallback;
        var v = o[key];
        return v != null ? v.ToString() : fallback;
    }

    static bool GetBool(Fuse.IObject o, string key, bool fallback)
    {
        if (o == null || !o.ContainsKey(key)) return fallback;
        var v = o[key];
        if (v is bool) return (bool)v;
        return fallback;
    }

    static float GetFloat(Fuse.IObject o, string key, float fallback)
    {
        if (o == null || !o.ContainsKey(key)) return fallback;
        return ToFloat(o[key], fallback);
    }

    static float ToFloat(object v, float fallback)
    {
        if (v is double) return (float)(double)v;
        if (v is float) return (float)v;
        if (v is int) return (float)(int)v;
        return fallback;
    }

    static Fuse.IArray GetArray(Fuse.IObject o, string key)
    {
        if (o == null || !o.ContainsKey(key)) return null;
        return o[key] as Fuse.IArray;
    }

    static float4 GetFloat4Array(Fuse.IObject o, string key, float4 fallback)
    {
        var arr = GetArray(o, key);
        if (arr == null || arr.Length == 0) return fallback;
        float x = arr.Length > 0 ? ToFloat(arr[0], fallback.X) : fallback.X;
        float y = arr.Length > 1 ? ToFloat(arr[1], fallback.Y) : fallback.Y;
        float z = arr.Length > 2 ? ToFloat(arr[2], fallback.Z) : fallback.Z;
        float w = arr.Length > 3 ? ToFloat(arr[3], fallback.W) : fallback.W;
        return float4(x, y, z, w);
    }

    static float4 GetColor(Fuse.IObject o, string key, float4 fallback)
    {
        if (o == null || !o.ContainsKey(key)) return fallback;
        var v = o[key];
        var s = v as string;
        if (!string.IsNullOrEmpty(s))
            return ParseHexColor(s, fallback);
        return GetFloat4Array(o, key, fallback);
    }

    public static float4 ParseHexColor(string hex, float4 fallback)
    {
        if (string.IsNullOrEmpty(hex)) return fallback;
        string s = hex.Trim();
        if (s.StartsWith("#")) s = s.Substring(1);
        if (s.Length == 6 || s.Length == 8)
        {
            int r = HexByte(s, 0);
            int g = HexByte(s, 2);
            int b = HexByte(s, 4);
            int a = s.Length == 8 ? HexByte(s, 6) : 255;
            if (r >= 0 && g >= 0 && b >= 0 && a >= 0)
                return float4((float)r / 255.0f, (float)g / 255.0f, (float)b / 255.0f, (float)a / 255.0f);
        }
        return fallback;
    }

    static int HexByte(string s, int offset)
    {
        int hi = HexNibble(s[offset]);
        int lo = HexNibble(s[offset + 1]);
        if (hi < 0 || lo < 0) return -1;
        return (hi << 4) | lo;
    }

    static int HexNibble(char c)
    {
        if (c >= '0' && c <= '9') return (int)c - (int)'0';
        if (c >= 'a' && c <= 'f') return 10 + ((int)c - (int)'a');
        if (c >= 'A' && c <= 'F') return 10 + ((int)c - (int)'A');
        return -1;
    }

    void NotifyWiresChanged()
    {
        UpdateManager.PostAction(DispatchWiresChanged);
    }

    void DispatchWiresChanged()
    {
        var h = WiresChanged;
        if (h != null) h();
    }

    void NotifyGraphChanged()
    {
        UpdateManager.PostAction(DispatchGraphChanged);
    }

    void DispatchGraphChanged()
    {
        var h = GraphChanged;
        if (h != null) h();
    }

    // -------------------------------------------------------------------------
    // Cross-Platform GLSL ES 1.00 Shaders (identical header on VS and FS)
    // -------------------------------------------------------------------------

    const string PrecisionHeader =
        "#ifdef GL_ES\n" +
        "#ifdef GL_FRAGMENT_PRECISION_HIGH\n" +
        "precision highp float;\n" +
        "#else\n" +
        "precision mediump float;\n" +
        "#endif\n" +
        "#endif\n";

    const string FullscreenVertexShader =
        PrecisionHeader +
        "attribute vec2 aPos;\n" +
        "varying vec2 vUV;\n" +
        "void main() {\n" +
        "  vUV = aPos * 0.5 + 0.5;\n" +
        "  gl_Position = vec4(aPos, 0.0, 1.0);\n" +
        "}\n";

    const string CommonFragmentUniforms =
        PrecisionHeader +
        "uniform sampler2D uIn0;\n" +
        "uniform sampler2D uIn1;\n" +
        "uniform sampler2D uPrev;\n" +
        "uniform float uHasIn0;\n" +
        "uniform float uHasIn1;\n" +
        "uniform float uTime;\n" +
        "uniform vec2 uResolution;\n" +
        "uniform vec3 uMouse;\n" +
        "uniform float uP0;\n" +
        "uniform float uP1;\n" +
        "uniform float uP2;\n" +
        "uniform float uP3;\n" +
        "uniform vec4 uColor0;\n" +
        "uniform vec4 uColor1;\n" +
        "varying vec2 vUV;\n";

    public const string CustomGlslPrefix =
        CommonFragmentUniforms +
        "vec4 sampleIn0(vec2 uv) { return texture2D(uIn0, clamp(uv, 0.001, 0.999)); }\n" +
        "vec4 sampleIn1(vec2 uv) { return texture2D(uIn1, clamp(uv, 0.001, 0.999)); }\n" +
        "float hash21(vec2 p) { p = fract(p * vec2(234.34, 435.345)); p += dot(p, p + 34.23); return fract(p.x * p.y); }\n";

    const string CustomGlslSuffix =
        "\nvoid main() {\n" +
        "  gl_FragColor = shade(vUV);\n" +
        "}\n";

    public const string DefaultCustomGlslBody =
        "vec4 shade(vec2 uv) {\n" +
        "  vec2 p = (uv - 0.5) * vec2(uResolution.x / max(uResolution.y, 1.0), 1.0);\n" +
        "  vec3 src = sampleIn0(uv).rgb;\n" +
        "  float r = length(p);\n" +
        "  float a = atan(p.y, p.x);\n" +
        "  float wave = 0.5 + 0.5 * sin(r * (14.0 + uP0 * 10.0) - uTime * 2.2 + src.r * 4.0);\n" +
        "  float rings = smoothstep(0.25, 0.95, wave);\n" +
        "  vec3 acid = vec3(0.78, 1.0, 0.18);\n" +
        "  vec3 cyan = vec3(0.08, 0.88, 1.0);\n" +
        "  vec3 col = mix(vec3(0.04, 0.05, 0.09), mix(cyan, acid, 0.5 + 0.5 * cos(a * 3.0 + uTime)), rings);\n" +
        "  col = mix(col, col * (0.45 + src * 1.25), uHasIn0 * 0.75);\n" +
        "  return vec4(col, 1.0);\n" +
        "}\n";

    const string SimplexNoiseHelper =
        "vec3 mod289(vec3 x) { return x - floor(x * (1.0 / 289.0)) * 289.0; }\n" +
        "vec2 mod289v2(vec2 x) { return x - floor(x * (1.0 / 289.0)) * 289.0; }\n" +
        "vec3 permute(vec3 x) { return mod289(((x * 34.0) + 1.0) * x); }\n" +
        "float snoise(vec2 v) {\n" +
        "  const vec4 C = vec4(0.211324865405187, 0.366025403784439, -0.577350269189626, 0.024390243902439);\n" +
        "  vec2 i  = floor(v + dot(v, C.yy));\n" +
        "  vec2 x0 = v - i + dot(i, C.xx);\n" +
        "  vec2 i1 = (x0.x > x0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);\n" +
        "  vec4 x12 = x0.xyxy + C.xxzz;\n" +
        "  x12.xy -= i1;\n" +
        "  i = mod289v2(i);\n" +
        "  vec3 p = permute(permute(i.y + vec3(0.0, i1.y, 1.0)) + i.x + vec3(0.0, i1.x, 1.0));\n" +
        "  vec3 m = max(0.5 - vec3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)), 0.0);\n" +
        "  m = m * m;\n" +
        "  m = m * m;\n" +
        "  vec3 x = 2.0 * fract(p * C.www) - 1.0;\n" +
        "  vec3 h = abs(x) - 0.5;\n" +
        "  vec3 ox = floor(x + 0.5);\n" +
        "  vec3 a0 = x - ox;\n" +
        "  m *= 1.79284291400159 - 0.85373472095314 * (a0 * a0 + h * h);\n" +
        "  vec3 g;\n" +
        "  g.x  = a0.x * x0.x + h.x * x0.y;\n" +
        "  g.yz = a0.yz * x12.xz + h.yz * x12.yw;\n" +
        "  return 130.0 * dot(m, g);\n" +
        "}\n" +
        "float fbm(vec2 p, float octaves, float ridge) {\n" +
        "  float val = 0.0;\n" +
        "  float amp = 0.52;\n" +
        "  float norm = 0.0;\n" +
        "  mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);\n" +
        "  for (int i = 0; i < 6; i++) {\n" +
        "    if (float(i) >= octaves) break;\n" +
        "    float n = snoise(p);\n" +
        "    float smoothN = n * 0.5 + 0.5;\n" +
        "    float ridgeN = 1.0 - abs(n);\n" +
        "    ridgeN = ridgeN * ridgeN;\n" +
        "    val += amp * mix(smoothN, ridgeN, ridge);\n" +
        "    norm += amp;\n" +
        "    p = rot * p * 2.04 + vec2(17.1, -13.7);\n" +
        "    amp *= 0.52;\n" +
        "  }\n" +
        "  return val / max(norm, 0.001);\n" +
        "}\n";

    static string BuiltinFragmentFor(string type)
    {
        if (type == "noise")
        {
            return CommonFragmentUniforms + SimplexNoiseHelper +
                "void main() {\n" +
                "  float aspect = uResolution.x / max(uResolution.y, 1.0);\n" +
                "  vec2 p = (vUV - 0.5) * vec2(aspect, 1.0);\n" +
                "  float scale = max(0.5, uP0);\n" +
                "  float octaves = clamp(uP1, 1.0, 6.0);\n" +
                "  float t = uTime * uP2;\n" +
                "  float ridge = clamp(uP3, 0.0, 1.0);\n" +
                "  vec2 q = p * scale + vec2(t * 0.42, -t * 0.31);\n" +
                "  float f = fbm(q, octaves, ridge);\n" +
                "  float f2 = fbm(q + vec2(f * 1.45, -f * 1.15) + vec2(t * 0.18), octaves, ridge * 0.85);\n" +
                "  float contour = smoothstep(0.82, 0.98, abs(sin(f2 * 18.0))) * ridge * 0.32;\n" +
                "  float lum = clamp(f2 * 1.08 + contour, 0.0, 1.0);\n" +
                "  vec3 col = vec3(lum, clamp(f * 0.95 + contour * 0.8, 0.0, 1.0), clamp(0.5 * (f + f2) * 1.1, 0.0, 1.0));\n" +
                "  gl_FragColor = vec4(col, 1.0);\n" +
                "}\n";
        }

        if (type == "voronoi")
        {
            return CommonFragmentUniforms +
                "vec2 hash22(vec2 p) {\n" +
                "  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));\n" +
                "  p3 += dot(p3, p3.yzx + 33.33);\n" +
                "  return fract((p3.xx + p3.yz) * p3.zy);\n" +
                "}\n" +
                "void main() {\n" +
                "  float aspect = uResolution.x / max(uResolution.y, 1.0);\n" +
                "  vec2 uv = (vUV - 0.5) * vec2(aspect, 1.0) * max(1.0, uP0);\n" +
                "  float jitter = clamp(uP1, 0.0, 1.0);\n" +
                "  float t = uTime * uP2;\n" +
                "  float edgeGlow = clamp(uP3, 0.0, 1.5);\n" +
                "  vec2 n = floor(uv);\n" +
                "  vec2 f = fract(uv);\n" +
                "  float d1 = 8.0;\n" +
                "  float d2 = 8.0;\n" +
                "  vec2 bestId = vec2(0.0);\n" +
                "  for (int j = -1; j <= 1; j++) {\n" +
                "    for (int i = -1; i <= 1; i++) {\n" +
                "      vec2 g = vec2(float(i), float(j));\n" +
                "      vec2 o = hash22(n + g);\n" +
                "      o = 0.5 + 0.44 * jitter * sin(t + 6.28318 * o);\n" +
                "      vec2 r = g + o - f;\n" +
                "      float d = dot(r, r);\n" +
                "      if (d < d1) { d2 = d1; d1 = d; bestId = n + g; }\n" +
                "      else if (d < d2) { d2 = d; }\n" +
                "    }\n" +
                "  }\n" +
                "  float f1 = sqrt(d1);\n" +
                "  float f2 = sqrt(d2);\n" +
                "  float edge = exp(-(f2 - f1) * (10.0 + edgeGlow * 14.0));\n" +
                "  float cellShade = 1.0 - smoothstep(0.0, 0.92, f1);\n" +
                "  float idTone = fract(sin(dot(bestId, vec2(127.1, 311.7))) * 43758.5453);\n" +
                "  float v = clamp(cellShade * 0.62 + edge * (0.45 + edgeGlow * 0.65), 0.0, 1.0);\n" +
                "  vec3 col = vec3(v, clamp(v * 0.88 + idTone * 0.16, 0.0, 1.0), clamp(cellShade * 0.5 + edge * 0.95, 0.0, 1.0));\n" +
                "  gl_FragColor = vec4(col, 1.0);\n" +
                "}\n";
        }

        if (type == "warp")
        {
            return CommonFragmentUniforms + SimplexNoiseHelper +
                "vec2 mirrorUV(vec2 uv) {\n" +
                "  vec2 m = mod(uv, 2.0);\n" +
                "  return mix(m, 2.0 - m, step(1.0, m));\n" +
                "}\n" +
                "void main() {\n" +
                "  float strength = uP0;\n" +
                "  float freq = max(0.4, uP1);\n" +
                "  float t = uTime * uP2;\n" +
                "  float curl = clamp(uP3, 0.0, 1.5);\n" +
                "  vec2 disp;\n" +
                "  if (uHasIn1 > 0.5) {\n" +
                "    float e = 1.0 / max(uResolution.x, 128.0) * 3.0;\n" +
                "    vec3 cL = texture2D(uIn1, clamp(vUV - vec2(e, 0.0), 0.001, 0.999)).rgb;\n" +
                "    vec3 cR = texture2D(uIn1, clamp(vUV + vec2(e, 0.0), 0.001, 0.999)).rgb;\n" +
                "    vec3 cD = texture2D(uIn1, clamp(vUV - vec2(0.0, e), 0.001, 0.999)).rgb;\n" +
                "    vec3 cU = texture2D(uIn1, clamp(vUV + vec2(0.0, e), 0.001, 0.999)).rgb;\n" +
                "    float gx = dot(cR - cL, vec3(0.333));\n" +
                "    float gy = dot(cU - cD, vec3(0.333));\n" +
                "    vec2 grad = vec2(gx, gy) * 5.0;\n" +
                "    vec2 rotGrad = vec2(-grad.y, grad.x);\n" +
                "    vec2 s = texture2D(uIn1, vUV).rg - 0.5;\n" +
                "    disp = mix(s, rotGrad + s * 0.45, clamp(curl, 0.0, 1.0));\n" +
                "  } else {\n" +
                "    vec2 p = vUV * freq;\n" +
                "    float n1 = snoise(p + vec2(t * 0.45, -t * 0.28));\n" +
                "    float n2 = snoise(p + vec2(-t * 0.33, t * 0.51) + vec2(n1 * curl, -n1 * curl));\n" +
                "    disp = vec2(n1, n2);\n" +
                "  }\n" +
                "  vec2 warpedUV = mirrorUV(vUV + disp * strength * 0.55);\n" +
                "  vec3 col;\n" +
                "  if (uHasIn0 > 0.5) {\n" +
                "    col = texture2D(uIn0, clamp(warpedUV, 0.001, 0.999)).rgb;\n" +
                "    float sheen = clamp(length(disp) * 0.26 * curl, 0.0, 0.35);\n" +
                "    col += vec3(sheen * 0.65, sheen * 0.80, sheen);\n" +
                "  } else {\n" +
                "    float wave = 0.5 + 0.5 * sin((warpedUV.x + warpedUV.y) * 9.0 + t);\n" +
                "    col = vec3(wave * 0.85, 0.4 + 0.5 * sin(warpedUV.x * 7.0 - t), 0.5 + 0.5 * cos(warpedUV.y * 8.0));\n" +
                "  }\n" +
                "  gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);\n" +
                "}\n";
        }

        if (type == "kaleido")
        {
            return CommonFragmentUniforms +
                "void main() {\n" +
                "  float aspect = uResolution.x / max(uResolution.y, 1.0);\n" +
                "  vec2 p = (vUV - 0.5) * vec2(aspect, 1.0);\n" +
                "  float segs = max(2.0, floor(uP0 + 0.5));\n" +
                "  float rot = uP1 + uTime * uP3;\n" +
                "  float zoom = max(0.25, uP2);\n" +
                "  float r = length(p) * zoom;\n" +
                "  float a = atan(p.y, p.x) + rot;\n" +
                "  float sector = 6.2831853 / segs;\n" +
                "  a = mod(a, sector);\n" +
                "  a = abs(a - sector * 0.5);\n" +
                "  vec2 folded = vec2(cos(a), sin(a)) * r;\n" +
                "  vec2 sampleUV = fract(folded + 0.5);\n" +
                "  sampleUV = mix(sampleUV, 1.0 - sampleUV, step(0.5, mod(floor(folded + 0.5), 2.0)));\n" +
                "  vec3 col;\n" +
                "  if (uHasIn0 > 0.5) {\n" +
                "    col = texture2D(uIn0, clamp(sampleUV, 0.001, 0.999)).rgb;\n" +
                "  } else {\n" +
                "    float ring = 0.5 + 0.5 * sin(r * 18.0 - uTime * 2.0 + a * 6.0);\n" +
                "    col = vec3(ring, ring * 0.8 + 0.15, 0.25 + 0.75 * cos(a * 4.0));\n" +
                "  }\n" +
                "  gl_FragColor = vec4(col, 1.0);\n" +
                "}\n";
        }

        if (type == "ramp")
        {
            return CommonFragmentUniforms +
                "vec3 hueRotate(vec3 c, float angle) {\n" +
                "  float s = sin(angle);\n" +
                "  float co = cos(angle);\n" +
                "  vec3 k = vec3(0.57735);\n" +
                "  return c * co + cross(k, c) * s + k * dot(k, c) * (1.0 - co);\n" +
                "}\n" +
                "vec3 evalPalette(int idx, float x) {\n" +
                "  x = clamp(x, 0.0, 1.0);\n" +
                "  if (idx == 0) {\n" +
                "    vec3 a = vec3(0.027, 0.032, 0.048);\n" +
                "    vec3 b = vec3(0.11, 0.14, 0.18);\n" +
                "    vec3 c = vec3(0.78, 1.0, 0.12);\n" +
                "    vec3 d = vec3(0.97, 1.0, 0.88);\n" +
                "    vec3 m1 = mix(a, b, smoothstep(0.0, 0.36, x));\n" +
                "    vec3 m2 = mix(m1, c, smoothstep(0.32, 0.78, x));\n" +
                "    return mix(m2, d, smoothstep(0.76, 1.0, x));\n" +
                "  } else if (idx == 1) {\n" +
                "    vec3 a = vec3(0.035, 0.045, 0.075);\n" +
                "    vec3 b = vec3(0.24, 0.36, 0.50);\n" +
                "    vec3 c = vec3(0.86, 0.92, 0.98);\n" +
                "    vec3 irid = vec3(0.45 + 0.55 * sin(x * 11.0), 0.55 + 0.45 * sin(x * 11.0 + 2.1), 0.65 + 0.35 * sin(x * 11.0 + 4.2));\n" +
                "    vec3 m1 = mix(a, b, smoothstep(0.0, 0.42, x));\n" +
                "    vec3 m2 = mix(m1, c, smoothstep(0.38, 0.82, x));\n" +
                "    return mix(m2, mix(vec3(1.0), irid, 0.42), smoothstep(0.72, 1.0, x));\n" +
                "  } else if (idx == 2) {\n" +
                "    vec3 a = vec3(0.04, 0.02, 0.04);\n" +
                "    vec3 b = vec3(0.55, 0.07, 0.16);\n" +
                "    vec3 c = vec3(1.0, 0.39, 0.08);\n" +
                "    vec3 d = vec3(1.0, 0.94, 0.56);\n" +
                "    vec3 m1 = mix(a, b, smoothstep(0.0, 0.35, x));\n" +
                "    vec3 m2 = mix(m1, c, smoothstep(0.32, 0.74, x));\n" +
                "    return mix(m2, d, smoothstep(0.72, 1.0, x));\n" +
                "  } else if (idx == 3) {\n" +
                "    vec3 a = vec3(0.02, 0.035, 0.095);\n" +
                "    vec3 b = vec3(0.08, 0.25, 0.64);\n" +
                "    vec3 c = vec3(0.02, 0.90, 1.0);\n" +
                "    vec3 d = vec3(0.88, 1.0, 1.0);\n" +
                "    vec3 m1 = mix(a, b, smoothstep(0.0, 0.38, x));\n" +
                "    vec3 m2 = mix(m1, c, smoothstep(0.34, 0.78, x));\n" +
                "    return mix(m2, d, smoothstep(0.76, 1.0, x));\n" +
                "  } else {\n" +
                "    vec3 a = vec3(0.05, 0.02, 0.12);\n" +
                "    vec3 b = vec3(0.74, 0.10, 0.56);\n" +
                "    vec3 c = vec3(1.0, 0.44, 0.16);\n" +
                "    vec3 d = vec3(0.96, 1.0, 0.66);\n" +
                "    vec3 m1 = mix(a, b, smoothstep(0.0, 0.36, x));\n" +
                "    vec3 m2 = mix(m1, c, smoothstep(0.34, 0.74, x));\n" +
                "    return mix(m2, d, smoothstep(0.72, 1.0, x));\n" +
                "  }\n" +
                "}\n" +
                "void main() {\n" +
                "  vec3 src = (uHasIn0 > 0.5) ? texture2D(uIn0, vUV).rgb : vec3(vUV.x);\n" +
                "  float lum = dot(src, vec3(0.299, 0.587, 0.114));\n" +
                "  float contrast = max(0.2, uP2);\n" +
                "  float x = clamp((lum - 0.5) * contrast + 0.5, 0.0, 1.0);\n" +
                "  int palIdx = int(floor(uP0 + 0.5));\n" +
                "  vec3 col = evalPalette(palIdx, x);\n" +
                "  if (abs(uP1) > 0.001) col = hueRotate(col, uP1 * 6.28318);\n" +
                "  float glow = max(0.0, uP3);\n" +
                "  col += col * smoothstep(0.55, 1.0, x) * glow;\n" +
                "  gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);\n" +
                "}\n";
        }

        if (type == "fx")
        {
            return CommonFragmentUniforms +
                "float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }\n" +
                "void main() {\n" +
                "  vec2 centered = vUV - 0.5;\n" +
                "  float dist = length(centered);\n" +
                "  float chroma = uP0 * 0.018 * (0.4 + dist * 1.4);\n" +
                "  vec2 dir = normalize(centered + vec2(0.0001));\n" +
                "  vec3 col;\n" +
                "  if (uHasIn0 > 0.5) {\n" +
                "    float r = texture2D(uIn0, clamp(vUV + dir * chroma, 0.001, 0.999)).r;\n" +
                "    float g = texture2D(uIn0, vUV).g;\n" +
                "    float b = texture2D(uIn0, clamp(vUV - dir * chroma, 0.001, 0.999)).b;\n" +
                "    col = vec3(r, g, b);\n" +
                "    float bloomAmt = clamp(uP3, 0.0, 1.5);\n" +
                "    if (bloomAmt > 0.01) {\n" +
                "      vec2 px = vec2(2.6) / max(uResolution, vec2(128.0));\n" +
                "      vec3 acc = vec3(0.0);\n" +
                "      acc += texture2D(uIn0, clamp(vUV + vec2( px.x,  px.y), 0.001, 0.999)).rgb;\n" +
                "      acc += texture2D(uIn0, clamp(vUV + vec2(-px.x,  px.y), 0.001, 0.999)).rgb;\n" +
                "      acc += texture2D(uIn0, clamp(vUV + vec2( px.x, -px.y), 0.001, 0.999)).rgb;\n" +
                "      acc += texture2D(uIn0, clamp(vUV + vec2(-px.x, -px.y), 0.001, 0.999)).rgb;\n" +
                "      acc += texture2D(uIn0, clamp(vUV + vec2( px.x * 2.0, 0.0), 0.001, 0.999)).rgb;\n" +
                "      acc += texture2D(uIn0, clamp(vUV + vec2(-px.x * 2.0, 0.0), 0.001, 0.999)).rgb;\n" +
                "      acc += texture2D(uIn0, clamp(vUV + vec2(0.0,  px.y * 2.0), 0.001, 0.999)).rgb;\n" +
                "      acc += texture2D(uIn0, clamp(vUV + vec2(0.0, -px.y * 2.0), 0.001, 0.999)).rgb;\n" +
                "      acc *= 0.125;\n" +
                "      vec3 bright = max(acc - vec3(0.32), vec3(0.0));\n" +
                "      col += bright * bloomAmt * 0.95;\n" +
                "    }\n" +
                "  } else {\n" +
                "    col = vec3(0.05, 0.06, 0.09);\n" +
                "  }\n" +
                "  float grain = (hash(vUV * uResolution + vec2(uTime * 19.3, -uTime * 11.7)) - 0.5) * uP2 * 0.25;\n" +
                "  col += vec3(grain);\n" +
                "  float vig = smoothstep(0.95, 0.22, dist * (0.95 + uP1 * 0.9));\n" +
                "  col *= mix(1.0, vig, clamp(uP1, 0.0, 1.0));\n" +
                "  gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);\n" +
                "}\n";
        }

        if (type == "blend")
        {
            return CommonFragmentUniforms +
                "void main() {\n" +
                "  vec3 a = (uHasIn0 > 0.5) ? texture2D(uIn0, vUV).rgb : vec3(0.0);\n" +
                "  vec3 b = (uHasIn1 > 0.5) ? texture2D(uIn1, vUV).rgb : vec3(0.0);\n" +
                "  if (uP3 > 0.5) b = 1.0 - b;\n" +
                "  int mode = int(floor(uP1 + 0.5));\n" +
                "  vec3 blended;\n" +
                "  if (mode == 0) blended = clamp(a + b, 0.0, 1.0);\n" +
                "  else if (mode == 1) blended = 1.0 - (1.0 - a) * (1.0 - b);\n" +
                "  else if (mode == 2) blended = a * b;\n" +
                "  else if (mode == 3) blended = abs(a - b);\n" +
                "  else blended = b;\n" +
                "  vec3 col = mix(a, blended, clamp(uP0, 0.0, 1.0)) * clamp(uP2, 0.0, 2.0);\n" +
                "  gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);\n" +
                "}\n";
        }

        if (type == "feedback")
        {
            return CommonFragmentUniforms +
                "void main() {\n" +
                "  float decay = clamp(uP0, 0.0, 0.985);\n" +
                "  float zoomDrift = uP1;\n" +
                "  float rotDrift = uP2;\n" +
                "  float warpAmp = uP3;\n" +
                "  vec2 p = vUV - 0.5;\n" +
                "  float c = cos(rotDrift);\n" +
                "  float s = sin(rotDrift);\n" +
                "  p = mat2(c, -s, s, c) * p;\n" +
                "  p *= (1.0 - zoomDrift);\n" +
                "  p += vec2(sin(vUV.y * 9.0 + uTime * 1.4), cos(vUV.x * 9.0 - uTime * 1.2)) * warpAmp;\n" +
                "  vec2 prevUV = p + 0.5;\n" +
                "  float inBounds = step(0.0, prevUV.x) * step(prevUV.x, 1.0) * step(0.0, prevUV.y) * step(prevUV.y, 1.0);\n" +
                "  vec3 prev = texture2D(uPrev, clamp(prevUV, 0.001, 0.999)).rgb * inBounds * decay;\n" +
                "  vec3 fresh = (uHasIn0 > 0.5) ? texture2D(uIn0, vUV).rgb : vec3(0.0);\n" +
                "  float freshMask = smoothstep(0.18, 0.85, dot(fresh, vec3(0.333)));\n" +
                "  vec3 trail = prev * vec3(0.96, 0.99, 1.02);\n" +
                "  vec3 col = max(trail, fresh * (0.45 + 0.55 * freshMask));\n" +
                "  col = mix(col, 1.0 - exp(-col * 1.35), 0.25);\n" +
                "  gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);\n" +
                "}\n";
        }

        return CommonFragmentUniforms +
            "vec3 acesApprox(vec3 x) {\n" +
            "  return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);\n" +
            "}\n" +
            "void main() {\n" +
            "  vec3 col = (uHasIn0 > 0.5) ? texture2D(uIn0, vUV).rgb : vec3(0.043, 0.051, 0.071);\n" +
            "  float exposure = max(0.1, uP0);\n" +
            "  float gamma = max(0.2, uP1);\n" +
            "  float sat = max(0.0, uP2);\n" +
            "  float vigAmt = clamp(uP3, 0.0, 1.0);\n" +
            "  col *= exposure;\n" +
            "  float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));\n" +
            "  col = mix(vec3(luma), col, sat);\n" +
            "  col = mix(col, acesApprox(col * 1.12), 0.45);\n" +
            "  col = pow(max(col, vec3(0.0)), vec3(1.0 / gamma));\n" +
            "  float d = length(vUV - 0.5);\n" +
            "  col *= mix(1.0, smoothstep(0.95, 0.28, d), vigAmt);\n" +
            "  if (uMouse.z > 0.5) {\n" +
            "    float aspect = uResolution.x / max(uResolution.y, 1.0);\n" +
            "    vec2 md = (vUV - uMouse.xy) * vec2(aspect, 1.0);\n" +
            "    float ring = exp(-abs(length(md) - 0.065) * 95.0) * 0.55;\n" +
            "    col += vec3(0.84, 1.0, 0.25) * ring;\n" +
            "  }\n" +
            "  gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);\n" +
            "}\n";
    }
}

// -----------------------------------------------------------------------------
// JS NativeEventEmitterModule: require("ShaderStudio/Engine")
// -----------------------------------------------------------------------------

[UXGlobalModule]
public sealed class ShaderGraphModule : NativeEventEmitterModule
{
    static ShaderGraphModule _instance;
    static Context _jsContext;

    public ShaderGraphModule()
        : base(true, "compileResult", "exportComplete")
    {
        if (_instance != null) return;
        _instance = this;
        Resource.SetGlobalKey(this, "ShaderStudio/Engine");

        AddMember(new NativeFunction("setGraphJson", SetGraph));
        AddMember(new NativeFunction("setGraph", SetGraph));
        AddMember(new NativeFunction("updateWiresJson", SetWires));
        AddMember(new NativeFunction("setWires", SetWires));
        AddMember(new NativeFunction("setNodeParams", SetParams));
        AddMember(new NativeFunction("setParams", SetParams));
        AddMember(new NativeFunction("setParam", SetParam));
        AddMember(new NativeFunction("setColor", SetColor));
        AddMember(new NativeFunction("setNodeCode", SetGlsl));
        AddMember(new NativeFunction("setGlsl", SetGlsl));
        AddMember(new NativeFunction("getGlslStatus", GetCompileStatus));
        AddMember(new NativeFunction("getCompileStatus", GetCompileStatus));
        AddMember(new NativeFunction("getAllCompileStatus", GetAllCompileStatus));
        AddMember(new NativeFunction("setDragWire", SetDragWire));
        AddMember(new NativeFunction("setKnifeLine", SetKnifeLine));
        AddMember(new NativeFunction("hitTestWire", HitTestWire));
        AddMember(new NativeFunction("cutWires", CutWires));
        AddMember(new NativeFunction("setPaused", SetPaused));
        AddMember(new NativeFunction("resetTime", ResetTime));
        AddMember(new NativeFunction("resetFeedback", ResetFeedback));
        AddMember(new NativeFunction("getStats", GetStats));
        AddMember(new NativePromise<string, string>("exportPng", ExportPng, null));

        ShaderGraphEngine.Instance.CompileResultReady += OnCompileResult;
        ShaderGraphEngine.Instance.ExportCompleted += OnExportCompleted;
    }

    internal static void InvokeStudio(string methodName, params object[] args)
    {
        var ctx = _jsContext;
        if (ctx == null || ctx.ThreadWorker == null)
            return;
        ctx.ThreadWorker.Invoke(new StudioInvokeClosure(methodName, args).Run);
    }

    sealed class StudioInvokeClosure
    {
        readonly string _method;
        readonly object[] _args;
        public StudioInvokeClosure(string method, object[] args)
        {
            _method = method;
            _args = args;
        }
        public void Run(Context c)
        {
            if (c == null || c.GlobalObject == null) return;
            var studio = c.GlobalObject["__prismStudio"] as Fuse.Scripting.Object;
            if (studio != null)
                studio.CallMethod(c, _method, _args);
        }
    }

    void OnCompileResult(CompileStatusInfo info)
    {
        Emit("compileResult", SerializeStatus(info));
    }

    void OnExportCompleted(string path)
    {
        Emit("exportComplete", path ?? "");
    }

    static string SerializeStatus(CompileStatusInfo info)
    {
        var d = new Dictionary<string, object>();
        d["nodeId"] = info.NodeId ?? "";
        d["ok"] = info.Ok;
        d["error"] = info.Error ?? "";
        d["line"] = info.Line;
        d["compileMs"] = info.CompileMs;
        return Fuse.Json.Stringify(d);
    }

    static float ArgFloat(object[] args, int idx, float fallback)
    {
        if (args == null || idx >= args.Length || args[idx] == null) return fallback;
        var v = args[idx];
        if (v is double) return (float)(double)v;
        if (v is float) return (float)v;
        if (v is int) return (float)(int)v;
        return fallback;
    }

    static int ArgInt(object[] args, int idx, int fallback)
    {
        return (int)Math.Floor(ArgFloat(args, idx, (float)fallback) + 0.5f);
    }

    static bool ArgBool(object[] args, int idx, bool fallback)
    {
        if (args == null || idx >= args.Length || args[idx] == null) return fallback;
        if (args[idx] is bool) return (bool)args[idx];
        return fallback;
    }

    static string ArgString(object[] args, int idx, string fallback)
    {
        if (args == null || idx >= args.Length || args[idx] == null) return fallback;
        return args[idx].ToString();
    }

    object SetGraph(Context c, object[] args)
    {
        _jsContext = c;
        if (args == null || args.Length == 0 || args[0] == null) return "{}";
        bool hasDirtyCustom = false;
        var str = args[0] as string;
        if (str != null)
            hasDirtyCustom = ShaderGraphEngine.Instance.SetGraphFromJson(str);
        else if (args[0] is Fuse.IObject)
            hasDirtyCustom = ShaderGraphEngine.Instance.SetGraphFromObject((Fuse.IObject)args[0]);

        if (hasDirtyCustom)
            ShaderGraphEngine.Instance.WaitForPendingCompile(350);

        return ShaderGraphEngine.Instance.GetErrorMapJson();
    }

    object SetParam(Context c, object[] args)
    {
        _jsContext = c;
        ShaderGraphEngine.Instance.SetParam(ArgString(args, 0, ""), ArgInt(args, 1, 0), ArgFloat(args, 2, 0.0f));
        return null;
    }

    object SetParams(Context c, object[] args)
    {
        _jsContext = c;
        ShaderGraphEngine.Instance.SetParams(
            ArgString(args, 0, ""),
            float4(ArgFloat(args, 1, 0.0f), ArgFloat(args, 2, 0.0f), ArgFloat(args, 3, 0.0f), ArgFloat(args, 4, 0.0f)));
        return null;
    }

    object SetColor(Context c, object[] args)
    {
        _jsContext = c;
        ShaderGraphEngine.Instance.SetColor(
            ArgString(args, 0, ""),
            ArgInt(args, 1, 0),
            float4(ArgFloat(args, 2, 1.0f), ArgFloat(args, 3, 1.0f), ArgFloat(args, 4, 1.0f), ArgFloat(args, 5, 1.0f)));
        return null;
    }

    object SetGlsl(Context c, object[] args)
    {
        _jsContext = c;
        string nodeId = ArgString(args, 0, "");
        ShaderGraphEngine.Instance.SetGlsl(nodeId, ArgString(args, 1, ""));
        ShaderGraphEngine.Instance.WaitForPendingCompile(350);
        var info = ShaderGraphEngine.Instance.GetCompileStatus(nodeId);
        return info != null ? SerializeStatus(info) : "{}";
    }

    object GetCompileStatus(Context c, object[] args)
    {
        _jsContext = c;
        var info = ShaderGraphEngine.Instance.GetCompileStatus(ArgString(args, 0, ""));
        return info != null ? SerializeStatus(info) : "{}";
    }

    object GetAllCompileStatus(Context c, object[] args)
    {
        _jsContext = c;
        var list = ShaderGraphEngine.Instance.GetAllCompileStatuses();
        var sb = new Uno.Text.StringBuilder();
        sb.Append("[");
        for (int i = 0; i < list.Count; i++)
        {
            if (i > 0) sb.Append(",");
            sb.Append(SerializeStatus(list[i]));
        }
        sb.Append("]");
        return sb.ToString();
    }

    object SetWires(Context c, object[] args)
    {
        _jsContext = c;
        if (args == null || args.Length == 0 || args[0] == null) return null;
        var str = args[0] as string;
        if (str != null)
            ShaderGraphEngine.Instance.SetWiresFromJson(str);
        else if (args[0] is Fuse.IArray)
            ShaderGraphEngine.Instance.SetWiresFromArray((Fuse.IArray)args[0]);
        return null;
    }

    object SetDragWire(Context c, object[] args)
    {
        _jsContext = c;
        bool active = ArgBool(args, 0, false);
        float2 p0 = float2(ArgFloat(args, 1, 0.0f), ArgFloat(args, 2, 0.0f));
        float2 p1 = float2(ArgFloat(args, 3, 0.0f), ArgFloat(args, 4, 0.0f));
        float4 col = float4(ArgFloat(args, 5, 0.84f), ArgFloat(args, 6, 1.0f), ArgFloat(args, 7, 0.25f), 1.0f);
        ShaderGraphEngine.Instance.SetDragWire(active, p0, p1, col);
        return null;
    }

    object SetKnifeLine(Context c, object[] args)
    {
        _jsContext = c;
        bool active = ArgBool(args, 0, false);
        float2 p0 = float2(ArgFloat(args, 1, 0.0f), ArgFloat(args, 2, 0.0f));
        float2 p1 = float2(ArgFloat(args, 3, 0.0f), ArgFloat(args, 4, 0.0f));
        ShaderGraphEngine.Instance.SetKnifeLine(active, p0, p1);
        return null;
    }

    object HitTestWire(Context c, object[] args)
    {
        _jsContext = c;
        float2 pt = float2(ArgFloat(args, 0, 0.0f), ArgFloat(args, 1, 0.0f));
        float rad = ArgFloat(args, 2, 10.0f);
        return ShaderGraphEngine.Instance.HitTestWire(pt, rad);
    }

    object CutWires(Context c, object[] args)
    {
        _jsContext = c;
        float2 a = float2(ArgFloat(args, 0, 0.0f), ArgFloat(args, 1, 0.0f));
        float2 b = float2(ArgFloat(args, 2, 0.0f), ArgFloat(args, 3, 0.0f));
        var hits = ShaderGraphEngine.Instance.CutWires(a, b);
        var vals = new object[hits.Count];
        for (int i = 0; i < hits.Count; i++)
            vals[i] = hits[i];
        return c.NewArray(vals);
    }

    object SetPaused(Context c, object[] args)
    {
        _jsContext = c;
        ShaderGraphEngine.Instance.Paused = ArgBool(args, 0, false);
        return null;
    }

    object ResetTime(Context c, object[] args)
    {
        _jsContext = c;
        ShaderGraphEngine.Instance.ResetTime();
        return null;
    }

    object ResetFeedback(Context c, object[] args)
    {
        _jsContext = c;
        ShaderGraphEngine.Instance.ResetFeedback();
        return null;
    }

    object GetStats(Context c, object[] args)
    {
        _jsContext = c;
        return ShaderGraphEngine.Instance.GetStatsJson();
    }

    Future<string> ExportPng(Context c, object[] args)
    {
        _jsContext = c;
        int w = ArgInt(args, 0, 1920);
        int h = ArgInt(args, 1, 1080);
        string name = ArgString(args, 2, "");
        return ShaderGraphEngine.Instance.RequestExport(w, h, name);
    }
}
