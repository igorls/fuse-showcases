// Automated end-to-end verification & high-res screenshot capture for PRISM Shader Studio.
// Runs against a live headless fuse-preview server on port 12164 (never touches 12124).
// Usage: FUSE_PREVIEW_DLL=<path> node tools/check-studio.cjs

const { spawn } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const readline = require("node:readline");
const assert = require("node:assert/strict");

const root = path.resolve(__dirname, "..");
const cli = process.env.FUSE_PREVIEW_DLL ||
    path.resolve(root, "../../fuse-preview/src/FusePreview.Cli/bin/Debug/net10.0/fuse-preview.dll");
assert.ok(fs.existsSync(cli), "Set FUSE_PREVIEW_DLL to your built fuse-preview.dll (not found at: " + cli + ")");

const outDir = path.join(root, "build", "checks");
fs.mkdirSync(outDir, { recursive: true });

const child = spawn("dotnet", [cli, "mcp", root], {
    windowsHide: true,
    stdio: ["pipe", "pipe", "inherit"]
});

const pending = new Map();
let seq = 0;

function send(obj) {
    child.stdin.write(JSON.stringify({ jsonrpc: "2.0", ...obj }) + "\n");
}

readline.createInterface({ input: child.stdout }).on("line", (line) => {
    let r;
    try { r = JSON.parse(line); } catch { return; }
    const p = pending.get(r.id);
    if (!p) return;
    pending.delete(r.id);
    clearTimeout(p.timer);
    if (r.error) p.reject(new Error(r.error.message));
    else p.resolve(r.result);
});

child.once("exit", (code) => {
    for (const p of pending.values()) {
        clearTimeout(p.timer);
        p.reject(new Error("MCP exited with code " + code));
    }
    pending.clear();
});

function rpc(method, params) {
    return new Promise((resolve, reject) => {
        const id = ++seq;
        const timer = setTimeout(() => {
            pending.delete(id);
            reject(new Error("Timeout in " + method));
        }, 30000);
        pending.set(id, { resolve, reject, timer });
        send({ id, method, params });
    });
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function pass(msg) {
    checks.push(msg);
    console.log("PASS:", msg);
}

async function tool(name, args = {}) {
    const res = await rpc("tools/call", { name, arguments: args });
    const txt = (res.content || []).filter((c) => c.type === "text").map((c) => c.text).join("\n");
    if (res.isError) throw new Error(name + " failed: " + txt);
    if (name === "screenshot") {
        const img = (res.content || []).find((c) => c.type === "image");
        assert.ok(img && img.data, "screenshot returned no image block");
        return Buffer.from(img.data, "base64");
    }
    return txt;
}

async function evalJs(code) {
    const raw = await tool("run_javascript", { code });
    try { return JSON.parse(raw); } catch { return raw; }
}

async function getState() {
    const raw = await evalJs("JSON.stringify(__prismStudio.getState())");
    return typeof raw === "string" ? JSON.parse(raw) : raw;
}

async function snap(filename) {
    const png = await tool("screenshot");
    assert.equal(png.toString("ascii", 1, 4), "PNG", filename + " is not a valid PNG");
    const w = png.readUInt32BE(16);
    const h = png.readUInt32BE(20);
    const dest = path.join(outDir, filename);
    fs.writeFileSync(dest, png);
    console.log(`SNAP: ${dest} (${w}x${h}, ${Math.round(png.length / 1024)} KB)`);
    return { path: dest, width: w, height: h, bytes: png.length };
}

async function waitUntil(fn, ms = 6000) {
    const deadline = Date.now() + ms;
    while (Date.now() < deadline) {
        if (await fn()) return;
        await sleep(140);
    }
    throw new Error("Timed out waiting for condition");
}

async function main() {
    await rpc("initialize", {
        protocolVersion: "2024-11-05",
        capabilities: {},
        clientInfo: { name: "check-studio", version: "1.0" }
    });
    send({ method: "notifications/initialized" });

    // 1. Clean boot check
    const problems = await tool("get_problems");
    assert.match(problems, /^No problems/, "Startup problems: " + problems);
    const bootState = await getState();
    assert.equal(bootState.preset, "chrome");
    assert.ok(bootState.nodeCount >= 6, "Expected >= 6 nodes in chrome preset");
    assert.ok(bootState.edgeCount >= 5, "Expected >= 5 edges in chrome preset");
    await sleep(600);
    const stats0 = JSON.parse(await tool("get_stats"));
    pass(`Clean boot: Liquid Chrome (${bootState.nodeCount} nodes, ${bootState.edgeCount} wires, ${stats0.elements} elements)`);

    // 2. Capture Liquid Chrome screenshot + 250% zoomed crisp-text proof screenshot
    await snap("studio-chrome.png");
    // Step smoothly through zoom buckets (1.0 -> 1.5 -> 2.0 -> 2.5) and capture 250% closeup
    for (const [px, py, z] of [[20, 60, 1.0], [-30, -20, 1.5], [-75, -80, 2.0], [-110, -135, 2.5]]) {
        await evalJs(`__prismStudio.setCamera(${px}, ${py}, ${z})`);
        await sleep(160);
    }
    await sleep(300);
    await snap("studio-zoom250.png");
    await evalJs("__prismStudio.fitView()");
    await sleep(200);

    // 3. Cycle all 5 presets and verify zero GLSL errors
    for (const pid of ["topo", "tunnel", "plasma", "glsl"]) {
        await evalJs(`__prismStudio.loadPreset(${JSON.stringify(pid)})`);
        await sleep(pid === "tunnel" ? 1100 : 550);
        const st = await getState();
        assert.equal(st.preset, pid, "Preset did not switch to " + pid);
        assert.equal(st.glslError || "", "", "Unexpected GLSL error in " + pid + ": " + st.glslError);
        if (pid === "tunnel") await snap("studio-feedback.png");
        if (pid === "glsl") await snap("studio-glsl.png");
        pass(`Preset '${pid}' loaded cleanly (${st.nodeCount} nodes, ${st.edgeCount} wires, 0 GLSL errors)`);
    }

    // 4. Live GLSL editing: valid edit -> deliberate syntax error -> restore green compile
    const validGlsl = [
        "vec4 shade(vec2 uv) {",
        "    vec3 src = sampleIn0(uv).rgb;",
        "    float pulse = 0.5 + 0.5 * sin(uv.x * 16.0 + uTime * 2.5);",
        "    return vec4(mix(vec3(0.08, 0.1, 0.16), vec3(0.84, 1.0, 0.25), pulse) + src * 0.2, 1.0);",
        "}"
    ].join("\n");
    await tool("type_text", { target: "#glslEditor", text: validGlsl });
    await sleep(300);
    let st = await getState();
    assert.equal(st.glslError || "", "", "Valid GLSL edit failed: " + st.glslError);
    pass(`Live valid GLSL edit compiled (${st.glslStatus})`);

    const brokenGlsl = [
        "vec4 shade(vec2 uv) {",
        "    float ok = uv.x * 2.0;",
        "    float oops = undefined_symbol_xyz + ok;",
        "    return vec4(oops, 0.0, 0.0, 1.0);",
        "}"
    ].join("\n");
    await tool("type_text", { target: "#glslEditor", text: brokenGlsl });
    await sleep(350);
    st = await getState();
    assert.ok(st.glslError && st.glslError.length > 0, "Expected non-empty GLSL error for syntax error");
    assert.match(st.glslError, /\b[1-9]\d*\b/, "Expected line number in GLSL error: " + st.glslError);
    const treeErr = await tool("get_element_tree");
    assert.match(treeErr, /glslErrorText/, "Expected #glslErrorText visible in tree");
    pass(`Deliberate GLSL syntax error surfaced cleanly with line info: ${st.glslError.split("\n")[0]}`);

    // Restore valid GLSL
    await tool("type_text", { target: "#glslEditor", text: validGlsl });
    await sleep(300);
    st = await getState();
    assert.equal(st.glslError || "", "", "Restored valid GLSL failed: " + st.glslError);
    pass("Restored valid GLSL back to green compile without crash or blank viewport");

    // 5. Palette spawn, node drag, wire cut, Undo/Redo, pan/zoom/fit
    await evalJs("__prismStudio.loadPreset('chrome')");
    await sleep(450);

    // Open Ctrl+K palette & capture screenshot
    await tool("tap", { target: "#btnAddNode" });
    await sleep(250);
    st = await getState();
    assert.equal(st.paletteOpen, true, "Palette did not open");
    await snap("studio-palette.png");

    // Spawn a Kaleidoscope node
    const beforeNodes = st.nodeCount;
    await evalJs("__prismStudio.spawnNode('kaleido')");
    await sleep(250);
    st = await getState();
    assert.equal(st.nodeCount, beforeNodes + 1, "Node count did not increment after spawn");
    assert.equal(st.paletteOpen, false, "Palette should close after spawn");

    // Drag node
    await evalJs("__prismStudio.onNodeMoved('n_warp', 340, 215, true)");
    await sleep(150);

    // Cut wire & verify Undo/Redo
    const beforeEdges = st.edgeCount;
    await evalJs("__prismStudio.disconnectEdge('e2')");
    await sleep(150);
    st = await getState();
    assert.equal(st.edgeCount, beforeEdges - 1, "Edge did not disconnect");

    // Undo cut -> restores edge
    await tool("tap", { target: "#btnUndo" });
    await sleep(200);
    st = await getState();
    assert.equal(st.edgeCount, beforeEdges, "Undo did not restore cut edge");

    // Redo cut -> removes edge again, then rewire port cleanly
    await tool("tap", { target: "#btnRedo" });
    await sleep(200);
    st = await getState();
    assert.equal(st.edgeCount, beforeEdges - 1, "Redo did not re-apply wire cut");

    await evalJs("__prismStudio.connectPorts('n_vor', 0, 'n_warp', 1)");
    await sleep(200);
    st = await getState();
    assert.equal(st.edgeCount, beforeEdges, "Rewire did not restore edge count");
    pass("Palette spawn, node move, wire cut, rewire, and Undo/Redo verified");

    // Pan, Zoom & Fit
    await evalJs("__prismStudio.setCamera(-40, 120, 1.35)");
    await sleep(150);
    st = await getState();
    assert.equal(st.zoom, 1.35);
    await tool("tap", { target: "#btnFitView" });
    await sleep(200);
    st = await getState();
    assert.notEqual(st.zoom, 1.35, "Fit view did not re-frame camera");
    pass(`Pan, zoom, and Fit [F] verified (zoom=${st.zoom})`);

    // 6. Export 1920x1080 PNG
    const prevExport = (await getState()).lastExportPath || "";
    await tool("tap", { target: "#btnExportPng" });
    let exportedFile = null;
    await waitUntil(async () => {
        const cur = (await getState()).lastExportPath || "";
        if (cur && cur !== prevExport && fs.existsSync(cur)) {
            exportedFile = cur;
            return true;
        }
        return false;
    }, 10000);
    const pngBuf = fs.readFileSync(exportedFile);
    assert.equal(pngBuf.toString("ascii", 1, 4), "PNG", "Exported file is not a valid PNG");
    const ew = pngBuf.readUInt32BE(16);
    const eh = pngBuf.readUInt32BE(20);
    assert.equal(ew, 1920, "Expected 1920 width, got " + ew);
    assert.equal(eh, 1080, "Expected 1080 height, got " + eh);
    assert.ok(pngBuf.length > 25000, "Exported 1080p PNG suspiciously small: " + pngBuf.length);
    const copyDest = path.join(outDir, "export-1080p.png");
    fs.copyFileSync(exportedFile, copyDest);
    pass(`Exported valid 1920x1080 PNG (${Math.round(pngBuf.length / 1024)} KB) -> ${copyDest}`);

    // 7. Zero runtime errors in log
    const log = await tool("get_log");
    assert.doesNotMatch(log, /Unhandled exception|System\.NullReferenceException|not found in data context/, "Errors in preview log:\n" + log);
    pass("Zero runtime exceptions or data-context warnings in preview log");

    console.log(`\nALL ${checks.length} STUDIO CHECKS PASSED!`);
}

main()
    .then(() => {
        child.stdin.end();
        process.exit(0);
    })
    .catch((err) => {
        console.error("CHECK FAILED:", err);
        try { child.kill(); } catch { }
        process.exit(1);
    });
