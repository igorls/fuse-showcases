// PRISM — Infinite Node-Graph & Live GLSL Shader Studio Model
// Bridges UX controls, presets, graph undo/redo, live GLSL editor, and the native GPU ShaderGraphEngine.

var Observable = require("FuseJS/Observable");
var Presets = require("Presets");

// Optional native module exported by Native/ShaderGraphEngine.uno (wired cleanly once loaded).
var NativeEngine = null;
try { NativeEngine = require("ShaderStudio/Engine"); } catch (e) { NativeEngine = null; }

var NODE_W = 188;
var NODE_H = 174;
var MAX_GRAPH_UNDO = 60;

function deepClone(obj) {
    return JSON.parse(JSON.stringify(obj));
}

function portY(index, count) {
    if (count <= 1) return 148;
    return index === 0 ? 140 : 156;
}

function getPortWorldPos(node, isOutput, portIndex) {
    var spec = Presets.NODE_TYPES[node.type] || Presets.NODE_TYPES.noise;
    var count = isOutput ? spec.outputs.length : spec.inputs.length;
    return {
        x: node.x + (isOutput ? NODE_W : 0),
        y: node.y + portY(portIndex, count)
    };
}

// --- Core Reactive State ---
var activePresetId = Observable("chrome");
var activePresetName = Observable("Liquid Chrome");
var panX = Observable(24);
var panY = Observable(95);
var zoom = Observable(0.76);
var isPaused = Observable(false);
var previewExpanded = Observable(false);
var paletteOpen = Observable(false);
var paletteQuery = Observable("");
var toastMessage = Observable("");
var hasToast = toastMessage.map(function (t) { return !!t; });
var lastExportPath = "";

var selectedId = Observable("n_warp");
var selectedTitle = Observable("Domain Warp");
var selectedCategory = Observable("TRANSFORM");
var selectedAccent = Observable("#C084FC");
var selectedIsGlsl = Observable(false);
var canDeleteSelected = Observable(true);
var selectedParams = Observable();
var selectedCode = Observable("");

var glslError = Observable("");
var glslCompileMs = Observable("0.0");
var glslHasError = glslError.map(function (e) { return !!(e && e.length > 0); });
var glslStatusLabel = Observable("Compiled · 0.0 ms");

var nodesObs = Observable();
var minimapNodes = Observable();
var graphStats = Observable("0 nodes · 0 wires");

var graph = { nodes: [], edges: [] };
var undoStack = [];
var redoStack = [];
var nextNodeSeq = 1;
var nextEdgeSeq = 1;
var suppressCodeSync = false;
var toastTimer = null;

function showToast(msg, ms) {
    toastMessage.value = msg || "";
    if (toastTimer) {
        clearTimeout(toastTimer);
        toastTimer = null;
    }
    if (msg) {
        toastTimer = setTimeout(function () {
            toastMessage.value = "";
            toastTimer = null;
        }, ms || 3500);
    }
}

function findNode(id) {
    for (var i = 0; i < graph.nodes.length; i++) {
        if (graph.nodes[i].id === id) return graph.nodes[i];
    }
    return null;
}

function buildNodeViewModel(n) {
    var spec = Presets.NODE_TYPES[n.type] || Presets.NODE_TYPES.noise;
    var inPorts = spec.inputs.map(function (lbl, idx) {
        return {
            nodeId: n.id,
            index: idx,
            label: lbl,
            accent: spec.accent,
            py: portY(idx, spec.inputs.length)
        };
    });
    var outPorts = spec.outputs.map(function (lbl, idx) {
        return {
            nodeId: n.id,
            index: idx,
            label: lbl,
            accent: spec.accent,
            py: portY(idx, spec.outputs.length)
        };
    });
    var vm = {
        id: n.id,
        type: n.type,
        title: n.title || spec.title,
        shortTag: spec.shortTag || spec.category,
        accent: spec.accent,
        x: Observable(n.x),
        y: Observable(n.y),
        selected: Observable(n.id === selectedId.value),
        hasError: Observable(false),
        inputPorts: inPorts,
        outputPorts: outPorts
    };
    return vm;
}

var nodeVMs = {};

function rebuildMinimap() {
    if (graph.nodes.length === 0) {
        minimapNodes.replaceAll([]);
        graphStats.value = "0 nodes · 0 wires";
        return;
    }
    var minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
    for (var i = 0; i < graph.nodes.length; i++) {
        var n = graph.nodes[i];
        if (n.x < minX) minX = n.x;
        if (n.y < minY) minY = n.y;
        if (n.x + NODE_W > maxX) maxX = n.x + NODE_W;
        if (n.y + NODE_H > maxY) maxY = n.y + NODE_H;
    }
    var pad = 40;
    var spanX = Math.max(1, (maxX - minX) + pad * 2);
    var spanY = Math.max(1, (maxY - minY) + pad * 2);
    var mapW = 168;
    var mapH = 74;
    var scale = Math.min(mapW / spanX, mapH / spanY);
    var offX = (mapW - spanX * scale) * 0.5;
    var offY = 14 + (mapH - spanY * scale) * 0.5;

    var items = graph.nodes.map(function (n) {
        var spec = Presets.NODE_TYPES[n.type] || Presets.NODE_TYPES.noise;
        return {
            mx: Math.round(offX + (n.x - minX + pad) * scale),
            my: Math.round(offY + (n.y - minY + pad) * scale),
            w: Math.max(12, Math.round(NODE_W * scale)),
            h: Math.max(8, Math.round(NODE_H * scale)),
            accent: spec.accent,
            op: n.id === selectedId.value ? 1.0 : 0.65
        };
    });
    minimapNodes.replaceAll(items);
    graphStats.value = graph.nodes.length + " nodes · " + graph.edges.length + " wires";
}

function buildEnginePayload() {
    var wires = [];
    for (var i = 0; i < graph.edges.length; i++) {
        var e = graph.edges[i];
        var fn = findNode(e.fromNode);
        var tn = findNode(e.toNode);
        if (!fn || !tn) continue;
        var p0 = getPortWorldPos(fn, true, e.fromPort || 0);
        var p1 = getPortWorldPos(tn, false, e.toPort || 0);
        var fSpec = Presets.NODE_TYPES[fn.type] || Presets.NODE_TYPES.noise;
        wires.push({
            id: e.id,
            fromNode: e.fromNode,
            fromPort: e.fromPort || 0,
            toNode: e.toNode,
            toPort: e.toPort || 0,
            x0: p0.x, y0: p0.y,
            x1: p1.x, y1: p1.y,
            color: fSpec.accent,
            selected: (e.fromNode === selectedId.value || e.toNode === selectedId.value)
        });
    }
    return {
        nodes: graph.nodes,
        edges: graph.edges,
        wires: wires,
        selectedId: selectedId.value
    };
}

function syncCompileStatus() {
    if (!NativeEngine || !NativeEngine.getGlslStatus) return;
    var n = findNode(selectedId.value);
    if (!n || n.type !== "glsl") return;
    try {
        var raw = NativeEngine.getGlslStatus(n.id);
        var st = typeof raw === "string" ? JSON.parse(raw) : raw;
        if (!st) return;
        var err = st.error || "";
        var ms = (typeof st.compileMs === "number") ? st.compileMs.toFixed(1) : "0.0";
        glslError.value = err;
        glslCompileMs.value = ms;
        glslStatusLabel.value = err ? "Error" : ("Compiled · " + ms + " ms");
        if (nodeVMs[n.id]) nodeVMs[n.id].hasError.value = !!err;
    } catch (e) { }
}

function pushGraphToEngine() {
    rebuildMinimap();
    if (!NativeEngine || !NativeEngine.setGraphJson) return;
    try {
        var result = NativeEngine.setGraphJson(JSON.stringify(buildEnginePayload()));
        if (result) {
            var parsed = typeof result === "string" ? JSON.parse(result) : result;
            if (parsed && parsed.errors) {
                for (var id in nodeVMs) {
                    nodeVMs[id].hasError.value = !!parsed.errors[id];
                }
            }
        }
    } catch (e) { }
    syncCompileStatus();
}

function pushNodePositionsToEngine() {
    rebuildMinimap();
    if (!NativeEngine) return;
    if (NativeEngine.updateWiresJson) {
        try { NativeEngine.updateWiresJson(JSON.stringify(buildEnginePayload().wires)); } catch (e) { }
    } else if (NativeEngine.setGraphJson) {
        pushGraphToEngine();
    }
}

function pushParamToEngine(node) {
    if (!NativeEngine) return;
    if (NativeEngine.setNodeParams) {
        try {
            NativeEngine.setNodeParams(node.id, node.p0, node.p1, node.p2, node.p3);
            return;
        } catch (e) { }
    }
    pushGraphToEngine();
}

function pushCodeToEngine(node) {
    if (!NativeEngine) return;
    if (NativeEngine.setNodeCode) {
        try {
            var raw = NativeEngine.setNodeCode(node.id, node.code || "");
            var st = typeof raw === "string" ? JSON.parse(raw) : raw;
            if (st) {
                var err = st.error || "";
                var ms = (typeof st.compileMs === "number") ? st.compileMs.toFixed(1) : "0.0";
                glslError.value = err;
                glslCompileMs.value = ms;
                glslStatusLabel.value = err ? "Error" : ("Compiled · " + ms + " ms");
                if (nodeVMs[node.id]) nodeVMs[node.id].hasError.value = !!err;
            }
            return;
        } catch (e) { }
    }
    pushGraphToEngine();
}

function rebuildInspector() {
    var n = findNode(selectedId.value);
    if (!n && graph.nodes.length > 0) {
        n = graph.nodes[0];
        selectedId.value = n.id;
    }
    if (!n) return;

    var spec = Presets.NODE_TYPES[n.type] || Presets.NODE_TYPES.noise;
    selectedTitle.value = n.title || spec.title;
    selectedCategory.value = spec.category;
    selectedAccent.value = spec.accent;
    selectedIsGlsl.value = (n.type === "glsl");
    canDeleteSelected.value = (n.type !== "output");

    var paramItems = spec.params.map(function (pSpec) {
        var valObs = Observable(typeof n[pSpec.key] === "number" ? n[pSpec.key] : pSpec.def);
        valObs.onValueChanged(module, function (v) {
            if (typeof v !== "number" || isNaN(v)) return;
            n[pSpec.key] = v;
            pushParamToEngine(n);
        });
        return {
            key: pSpec.key,
            label: pSpec.label,
            min: pSpec.min,
            max: pSpec.max,
            value: valObs,
            formatted: valObs.map(function (v) {
                return (typeof v === "number" && !isNaN(v)) ? v.toFixed(2) : "0.00";
            })
        };
    });
    selectedParams.replaceAll(paramItems);

    suppressCodeSync = true;
    selectedCode.value = n.type === "glsl" ? (n.code || Presets.DEFAULT_GLSL_CODE) : "";
    suppressCodeSync = false;

    if (n.type === "glsl") {
        syncCompileStatus();
    } else {
        glslError.value = "";
        glslStatusLabel.value = "Compiled · 0.0 ms";
    }
}

selectedCode.onValueChanged(module, function (code) {
    if (suppressCodeSync) return;
    var n = findNode(selectedId.value);
    if (!n || n.type !== "glsl") return;
    if (n.code === code) return;
    n.code = code;
    pushCodeToEngine(n);
});

function rebuildAllNodeVMs() {
    nodeVMs = {};
    var vms = graph.nodes.map(function (n) {
        var vm = buildNodeViewModel(n);
        nodeVMs[n.id] = vm;
        return vm;
    });
    nodesObs.replaceAll(vms);
    rebuildInspector();
    pushGraphToEngine();
}

function selectNode(id) {
    if (!findNode(id)) return;
    selectedId.value = id;
    for (var k in nodeVMs) {
        nodeVMs[k].selected.value = (k === id);
    }
    rebuildInspector();
    pushNodePositionsToEngine();
}

function recordUndo() {
    undoStack.push({
        graph: deepClone(graph),
        selectedId: selectedId.value
    });
    if (undoStack.length > MAX_GRAPH_UNDO) undoStack.shift();
    redoStack = [];
}

function undoGraph() {
    if (undoStack.length === 0) return;
    redoStack.push({ graph: deepClone(graph), selectedId: selectedId.value });
    var snap = undoStack.pop();
    graph = snap.graph;
    selectedId.value = snap.selectedId;
    rebuildAllNodeVMs();
    showToast("Undid graph change", 1600);
}

function redoGraph() {
    if (redoStack.length === 0) return;
    undoStack.push({ graph: deepClone(graph), selectedId: selectedId.value });
    var snap = redoStack.pop();
    graph = snap.graph;
    selectedId.value = snap.selectedId;
    rebuildAllNodeVMs();
    showToast("Redid graph change", 1600);
}

function fitView() {
    if (graph.nodes.length === 0) {
        panX.value = 40; panY.value = 80; zoom.value = 1.0;
        return;
    }
    var minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
    for (var i = 0; i < graph.nodes.length; i++) {
        var n = graph.nodes[i];
        if (n.x < minX) minX = n.x;
        if (n.y < minY) minY = n.y;
        if (n.x + NODE_W > maxX) maxX = n.x + NODE_W;
        if (n.y + NODE_H > maxY) maxY = n.y + NODE_H;
    }
    var viewW = 940;
    var viewH = 780;
    var pad = 64;
    var contentW = Math.max(200, maxX - minX);
    var contentH = Math.max(200, maxY - minY);
    var z = Math.min(1.05, Math.max(0.45, Math.min((viewW - pad * 2) / contentW, (viewH - pad * 2) / contentH)));
    zoom.value = Math.round(z * 100) / 100;
    panX.value = Math.round((viewW - contentW * zoom.value) * 0.5 - minX * zoom.value);
    panY.value = Math.round((viewH - contentH * zoom.value) * 0.5 - minY * zoom.value);
}

function resetZoom() {
    zoom.value = 1.0;
}

function zoomIn() {
    zoom.value = Math.min(2.5, Math.round((zoom.value * 1.15) * 100) / 100);
}

function zoomOut() {
    zoom.value = Math.max(0.35, Math.round((zoom.value / 1.15) * 100) / 100);
}

function loadPreset(presetId) {
    var found = null;
    for (var i = 0; i < Presets.PRESETS.length; i++) {
        if (Presets.PRESETS[i].id === presetId) { found = Presets.PRESETS[i]; break; }
    }
    if (!found) found = Presets.PRESETS[0];
    activePresetId.value = found.id;
    activePresetName.value = found.name;
    undoStack = [];
    redoStack = [];
    graph = {
        nodes: deepClone(found.nodes),
        edges: deepClone(found.edges)
    };
    selectedId.value = found.selected || graph.nodes[0].id;
    rebuildAllNodeVMs();
    fitView();
}

// --- Graph Mutations ---
function createsCycle(fromNodeId, toNodeId) {
    if (fromNodeId === toNodeId) return true;
    var visited = {};
    var stack = [toNodeId];
    while (stack.length > 0) {
        var cur = stack.pop();
        if (cur === fromNodeId) return true;
        if (visited[cur]) continue;
        visited[cur] = true;
        for (var i = 0; i < graph.edges.length; i++) {
            if (graph.edges[i].fromNode === cur) stack.push(graph.edges[i].toNode);
        }
    }
    return false;
}

function connectPorts(fromNodeId, fromPort, toNodeId, toPort) {
    var fn = findNode(fromNodeId);
    var tn = findNode(toNodeId);
    if (!fn || !tn) return false;
    if (createsCycle(fromNodeId, toNodeId)) {
        showToast("Cycle rejected — use Temporal Feedback for recursion", 2200);
        return false;
    }
    recordUndo();
    // Single incoming wire per input socket: replace any existing wire into (toNodeId, toPort)
    graph.edges = graph.edges.filter(function (e) {
        return !(e.toNode === toNodeId && (e.toPort || 0) === toPort);
    });
    graph.edges.push({
        id: "e_u_" + (nextEdgeSeq++),
        fromNode: fromNodeId,
        fromPort: fromPort || 0,
        toNode: toNodeId,
        toPort: toPort || 0
    });
    pushGraphToEngine();
    return true;
}

function disconnectEdge(edgeId) {
    var before = graph.edges.length;
    var remaining = graph.edges.filter(function (e) { return e.id !== edgeId; });
    if (remaining.length === before) return;
    recordUndo();
    graph.edges = remaining;
    pushGraphToEngine();
}

function disconnectInputPort(nodeId, portIndex) {
    var before = graph.edges.length;
    var remaining = graph.edges.filter(function (e) {
        return !(e.toNode === nodeId && (e.toPort || 0) === portIndex);
    });
    if (remaining.length === before) return;
    recordUndo();
    graph.edges = remaining;
    pushGraphToEngine();
}

function disconnectSelected() {
    var id = selectedId.value;
    var before = graph.edges.length;
    var remaining = graph.edges.filter(function (e) {
        return e.fromNode !== id && e.toNode !== id;
    });
    if (remaining.length === before) return;
    recordUndo();
    graph.edges = remaining;
    pushGraphToEngine();
    showToast("Disconnected node wires", 1600);
}

function deleteSelected() {
    var n = findNode(selectedId.value);
    if (!n || n.type === "output") return;
    recordUndo();
    graph.nodes = graph.nodes.filter(function (x) { return x.id !== n.id; });
    graph.edges = graph.edges.filter(function (e) { return e.fromNode !== n.id && e.toNode !== n.id; });
    selectedId.value = graph.nodes.length > 0 ? graph.nodes[0].id : "";
    rebuildAllNodeVMs();
    showToast("Deleted " + (n.title || n.type), 1600);
}

function spawnNode(type) {
    var spec = Presets.NODE_TYPES[type];
    if (!spec) return;
    recordUndo();
    var id = "n_" + type + "_" + (nextNodeSeq++);
    var cx = Math.round((380 - panX.value) / zoom.value + ((nextNodeSeq % 4) * 28));
    var cy = Math.round((280 - panY.value) / zoom.value + ((nextNodeSeq % 3) * 24));
    var node = {
        id: id,
        type: type,
        title: spec.title,
        x: cx,
        y: cy,
        p0: spec.params[0].def,
        p1: spec.params[1].def,
        p2: spec.params[2].def,
        p3: spec.params[3].def
    };
    if (type === "glsl") node.code = Presets.DEFAULT_GLSL_CODE;
    graph.nodes.push(node);
    selectedId.value = id;
    paletteOpen.value = false;
    paletteQuery.value = "";
    rebuildAllNodeVMs();
    showToast("Added " + spec.title, 1600);
}

// --- Native Drag & Wire Callbacks ---
function onNodeSelected(nodeId) {
    selectNode(nodeId);
}

function onNodeMoved(nodeId, x, y, commit) {
    var n = findNode(nodeId);
    if (!n) return;
    if (commit) recordUndo();
    n.x = Math.round(x);
    n.y = Math.round(y);
    if (nodeVMs[nodeId]) {
        nodeVMs[nodeId].x.value = n.x;
        nodeVMs[nodeId].y.value = n.y;
    }
    pushNodePositionsToEngine();
}

function onWireCut(args) {
    if (args && args.edgeId) {
        disconnectEdge(args.edgeId);
        showToast("Cut wire", 1400);
    }
}

function onBackgroundContext() {
    paletteOpen.value = true;
}

// --- Playback & PNG Export ---
function togglePlay() {
    isPaused.value = !isPaused.value;
    if (NativeEngine && NativeEngine.setPaused) {
        try { NativeEngine.setPaused(isPaused.value); } catch (e) { }
    }
}

function resetTime() {
    if (NativeEngine && NativeEngine.resetTime) {
        try { NativeEngine.resetTime(); } catch (e) { }
    }
    showToast("Reset uTime = 0.0s", 1400);
}

function toggleExpandPreview() {
    previewExpanded.value = !previewExpanded.value;
}

function exportPng() {
    if (!NativeEngine || !NativeEngine.exportPng) {
        showToast("PNG exporter unavailable", 2500);
        return;
    }
    showToast("Rendering 1920x1080 PNG...", 4000);
    try {
        var res = NativeEngine.exportPng(1920, 1080);
        if (res && typeof res.then === "function") {
            res.then(function (p) {
                lastExportPath = p || "";
                showToast("Exported 1080p PNG -> " + p, 5000);
            }).catch(function (err) {
                showToast("Export failed: " + err, 4000);
            });
        } else if (typeof res === "string" && res.length > 0) {
            lastExportPath = res;
            showToast("Exported 1080p PNG -> " + res, 5000);
        }
    } catch (e) {
        showToast("Export error: " + e, 4000);
    }
}

// --- Palette & Presets UI ---
var presetItems = Presets.PRESETS.map(function (p) {
    return {
        id: p.id,
        name: p.name,
        active: activePresetId.map(function (cur) { return cur === p.id; }),
        select: function () { loadPreset(p.id); }
    };
});

var paletteItems = paletteQuery.map(function (q) {
    var needle = (q || "").trim().toLowerCase();
    var list = [];
    for (var i = 0; i < Presets.SPAWNABLE_TYPES.length; i++) {
        var t = Presets.SPAWNABLE_TYPES[i];
        var spec = Presets.NODE_TYPES[t];
        var hay = (spec.title + " " + spec.category + " " + t).toLowerCase();
        if (needle && hay.indexOf(needle) === -1) continue;
        (function (typeKey, s) {
            list.push({
                type: typeKey,
                title: s.title,
                category: s.category,
                accent: s.accent,
                ioSummary: s.inputs.length + " in -> " + s.outputs.length + " out",
                spawn: function () { spawnNode(typeKey); }
            });
        })(t, spec);
    }
    return list;
}).expand();

function togglePalette() {
    paletteOpen.value = !paletteOpen.value;
    if (!paletteOpen.value) paletteQuery.value = "";
}

function closePalette() {
    paletteOpen.value = false;
    paletteQuery.value = "";
}

function onShortcut(args) {
    var cmd = args && args.command;
    if (!cmd) return;
    if (cmd === "escape") {
        if (paletteOpen.value) closePalette();
        else if (previewExpanded.value) previewExpanded.value = false;
    } else if (cmd === "toggle_palette") {
        togglePalette();
    } else if (cmd === "undo") {
        undoGraph();
    } else if (cmd === "redo") {
        redoGraph();
    } else if (cmd === "delete_selected") {
        deleteSelected();
    } else if (cmd === "fit_view") {
        fitView();
    } else if (cmd === "reset_zoom") {
        resetZoom();
    } else if (cmd === "toggle_play") {
        togglePlay();
    } else if (cmd === "export_png") {
        exportPng();
    } else if (cmd.indexOf("preset_") === 0) {
        var idx = parseInt(cmd.slice(7), 10);
        if (Presets.PRESETS[idx]) loadPreset(Presets.PRESETS[idx].id);
    }
}

// Expose on V8 global object so Native behaviors & MCP automation can drive/inspect cleanly.
var _rootObj = (typeof globalThis !== "undefined") ? globalThis : Function("return this")();
_rootObj.__prismStudio = {
    selectNode: selectNode,
    onNodeMoved: onNodeMoved,
    connectPorts: connectPorts,
    disconnectEdge: disconnectEdge,
    disconnectInputPort: disconnectInputPort,
    loadPreset: loadPreset,
    spawnNode: spawnNode,
    undoGraph: undoGraph,
    redoGraph: redoGraph,
    fitView: fitView,
    resetZoom: resetZoom,
    setCamera: function (px, py, z) { panX.value = px; panY.value = py; zoom.value = z; },
    getState: function () {
        return {
            preset: activePresetId.value,
            panX: panX.value,
            panY: panY.value,
            zoom: zoom.value,
            selectedId: selectedId.value,
            nodeCount: graph.nodes.length,
            edgeCount: graph.edges.length,
            glslError: glslError.value,
            glslStatus: glslStatusLabel.value,
            paletteOpen: paletteOpen.value,
            toast: toastMessage.value,
            lastExportPath: lastExportPath
        };
    },
    exportPng: exportPng
};

// Subscribe to live GL-thread compile results so GLSL badge updates instantaneously.
if (NativeEngine && typeof NativeEngine.on === "function") {
    NativeEngine.on("compileResult", function (raw) {
        try {
            var st = typeof raw === "string" ? JSON.parse(raw) : raw;
            if (!st || !st.nodeId) return;
            var err = st.error || "";
            if (nodeVMs[st.nodeId]) nodeVMs[st.nodeId].hasError.value = !!err;
            if (st.nodeId === selectedId.value) {
                var ms = (typeof st.compileMs === "number") ? st.compileMs.toFixed(1) : "0.0";
                glslError.value = err;
                glslCompileMs.value = ms;
                glslStatusLabel.value = err ? "Error" : ("Compiled · " + ms + " ms");
            }
        } catch (e) { }
    });
}

// Boot with Liquid Chrome preset!
loadPreset("chrome");

module.exports = {
    presets: presetItems,
    activePresetName: activePresetName,
    nodes: nodesObs,
    minimapNodes: minimapNodes,
    graphStats: graphStats,
    panX: panX,
    panY: panY,
    zoom: zoom,
    zoomPercent: zoom.map(function (z) { return Math.round((z || 1) * 100) + "%"; }),
    isPaused: isPaused,
    playPauseLabel: isPaused.map(function (p) { return p ? "Play" : "Pause"; }),
    previewExpanded: previewExpanded,
    expandLabel: previewExpanded.map(function (e) { return e ? "Split" : "Expand"; }),
    hasToast: hasToast,
    toastMessage: toastMessage,

    selectedTitle: selectedTitle,
    selectedCategory: selectedCategory,
    selectedAccent: selectedAccent,
    selectedIsGlsl: selectedIsGlsl,
    canDeleteSelected: canDeleteSelected,
    selectedParams: selectedParams,
    selectedCode: selectedCode,
    glslError: glslError,
    glslHasError: glslHasError,
    glslStatusLabel: glslStatusLabel,

    paletteOpen: paletteOpen,
    paletteQuery: paletteQuery,
    paletteItems: paletteItems,

    togglePalette: togglePalette,
    closePalette: closePalette,
    undoGraph: undoGraph,
    redoGraph: redoGraph,
    fitView: fitView,
    resetZoom: resetZoom,
    zoomIn: zoomIn,
    zoomOut: zoomOut,
    togglePlay: togglePlay,
    resetTime: resetTime,
    toggleExpandPreview: toggleExpandPreview,
    exportPng: exportPng,
    disconnectSelected: disconnectSelected,
    deleteSelected: deleteSelected,
    onWireCut: onWireCut,
    onBackgroundContext: onBackgroundContext,
    onShortcut: onShortcut
};
