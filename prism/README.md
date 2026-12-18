# PRISM — Live GLSL Shader Studio

A real-time GLSL ES 1.00 node-graph shader editor built with Fuse 3 (`UX` + `JavaScript` + native `Uno`/OpenGL).

![PRISM Desktop Liquid Chrome](../media/prism-desktop.png)

## What It Stresses

- **Multi-pass OpenGL DAG (`Native/ShaderGraphEngine.uno`):** Compiles and runs per-node GLSL ES 1.00 shaders into offscreen FBOs every frame, including ping-pong temporal feedback buffers (`Feedback Tunnel`), multi-input compositing (`Plasma Composite`), and live thumbnail previews on every node card.
- **Live GLSL code editing:** Edit fragment shader code directly in `Custom GLSL Lab` with instant recompile timings, inline GLSL compiler error diagnostics, `Tab` indent, and undo/redo (`fuselibs#1548`).
- **Crisp zoomed UI (`Native/NodeCanvasElements.uno`):** Smooth mouse-wheel zoom on desktop and two-finger pinch/pan on touch up to 250%, exercising scaled text rasterization (`fuselibs#1550`) and native desktop pointer buttons (`fuselibs#1547`).
- **Cross-platform native chrome & export:** Bespoke Windows title bar via `Window.ExtendContentIntoTitleBar` (`uno#552`), responsive folded-phone/tablet layout on Android with `<GraphicsView>` + clipped native `EditText` (`fuselibs#1553`, `#1554`, `#1555`), and native 1080p PNG export (`Native/PngExporter.uno`).

| Custom GLSL Lab (Desktop, 234 fps) | 250% Zoomed Text | Android 17 (120 fps) |
|---|---|---|
| ![PRISM GLSL Lab](../media/prism-glsl-desktop.png) | ![PRISM 250% Zoom](../media/prism-zoom250.png) | ![PRISM Android](../media/prism-android.png) |

## Controls

- **Mouse wheel / Two-finger pinch:** Zoom canvas (`35%` to `250%`)
- **Middle-drag or Space/Canvas drag (desktop) / Two-finger drag (touch):** Pan canvas
- **Right-click wire or port:** Disconnect wire
- **`Ctrl+K`:** Open searchable node palette
- **`Ctrl+Z` / `Ctrl+Y`:** Undo / Redo
- **`F`:** Fit graph to viewport

## Running

```bash
uno build dotnet --run
# or Android:
uno build android --run
```

If running against local `uno` / `fuselibs` checkouts, add a gitignored `.unoconfig` in this folder pointing to `../../uno/lib` and `../../fuselibs/Source`.

### Automated MCP Check
With a built `fuse-preview` CLI (from `fuse-open/fuse-preview#4`):

```bash
FUSE_PREVIEW_DLL=/path/to/fuse-preview.dll node tools/check-studio.cjs
```

## Attribution

- `Assets/Fonts/CascadiaMono.ttf` is Microsoft Cascadia Mono, licensed under the SIL Open Font License 1.1.
