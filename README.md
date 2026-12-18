# Fuse 3 Showcases

Real-world showcase and stress-test apps built with [Fuse Open](https://github.com/fuse-open) (`uno`, `fuselibs`, and `fuse-preview`) across Windows desktop, macOS, and Android.

We built these apps to push Fuse 3 hard with dense layouts, custom OpenGL shaders, 250k-particle scenes, multi-cue audio/video, custom desktop window chrome, and touch/foldable layouts, and opened upstream PRs for every rough edge we hit along the way. More showcase apps will be added here over time.

---

## Apps

### 1. [PRISM](./prism) (`prism/`)
A real-time **GLSL ES 1.00 node-graph shader studio** (~0.6 MB of pure UX, JS, Uno, and GLSL, zero media blobs).

- Multi-pass procedural shader DAG with live per-node thumbnails and ping-pong temporal feedback FBOs
- Live in-app GLSL code editor with instant recompile timings and error diagnostics
- Infinite pan/zoom canvas (mouse wheel + middle/right-click on desktop, two-finger pinch/pan on Android), minimap, undo/redo, `Ctrl+K` node palette, and wire cutting
- Bespoke native Windows title bar (`Window.ExtendContentIntoTitleBar`) and responsive tablet/folded-phone Android layout
- Native 1080p PNG export (`glReadPixels` + WinForms/Android `Bitmap.compress`)
- Runs at **230+ fps** on Windows desktop and **120 fps** on Galaxy Z Fold 8 (Android 17)

| Windows Desktop (Liquid Chrome, 238 fps) | Windows Desktop (Custom GLSL Lab, 234 fps) |
|---|---|
| ![PRISM Desktop Liquid Chrome](media/prism-desktop.png) | ![PRISM Desktop Custom GLSL Lab](media/prism-glsl-desktop.png) |

| 250% Zoomed Crisp Text (`fuselibs#1550`) | Android 17 / Galaxy Z Fold 8 (120 fps) |
|---|---|
| ![PRISM 250% Zoom](media/prism-zoom250.png) | ![PRISM Android](media/prism-android.png) |

<!-- Video slots: drag-and-drop prism-desktop.mp4 and prism-android.mp4 into the GitHub README editor for inline video players -->

---

### 2. [FUSE / 27](./fuse-27) (`fuse-27/`)
A fictional São Paulo electronic music festival app combining editorial UI, audio/video synthesis, interactive routing, and a **250,000-particle audio-reactive GPU light field**.

- Editorial Discover feed, full searchable schedule with overlap detection, personal planner, and `.ics` calendar export
- Interactive venue map with shortest-path walking routes between stages and pins
- 15 original synthesized tracks (`tools/render-music.cjs`) packed into a single cue-indexed `Music/Fuse27.mp4` + extracted frequency bands (`Music/Fuse27.bands`)
- Custom OpenGL `<LightField>` (up to 250k audio-reactive particles at **240 fps** desktop / **120 fps** Android) and spinning `<Lacquer>` vinyl shader
- 3D-flipping digital pass, poster creator, typography showcase, bespoke Windows title bar, and JS unit tests (`tools/feed.test.cjs`, `tools/logic.test.cjs`)

| Windows Desktop (Discover) | Windows Desktop (250k Particles, 236 fps) |
|---|---|
| ![FUSE / 27 Discover Desktop](media/fuse27-discover-desktop.png) | ![FUSE / 27 250k Particles Desktop](media/fuse27-lights-desktop.png) |

| Android 17 / Galaxy Z Fold 8 |
|---|
| ![FUSE / 27 Android](media/fuse27-android.png) |

<!-- Video slots: drag-and-drop fuse27-desktop.mp4 and fuse27-android.mp4 into the GitHub README editor for inline video players -->

---

## Running Locally

### With installed Fuse 3 packages (npm `@beta`)
```bash
# PRISM
cd prism
uno build dotnet --run
# or Android:
uno build android --run

# FUSE / 27
cd fuse-27
uno build dotnet --run
```

### Against local `uno` + `fuselibs` checkouts
Create a gitignored `.unoconfig` inside `prism/` or `fuse-27/` using relative paths (avoid Windows drive colons in `.unoconfig`):

```ini
searchPaths.sources += ../../uno/lib
searchPaths.sources += ../../fuselibs/Source
```

Then run either `uno build dotnet --run`, `uno build android --run`, or live hot-reload with `fuse-preview`:

```bash
fuse-preview desktop ./prism
fuse-preview android ./prism
```

---

## Upstream PRs Surfaced by These Apps

Both apps compile against current `uno/master` + `fuselibs/master`. Several runtime polish fixes we discovered while building and testing them are in the upstream PRs below:

| Repo | PRs | What they fix |
|---|---|---|
| [`fuse-open/uno`](https://github.com/fuse-open/uno) | [#550](https://github.com/fuse-open/uno/pull/550), [#551](https://github.com/fuse-open/uno/pull/551), [#552](https://github.com/fuse-open/uno/pull/552), [#553](https://github.com/fuse-open/uno/pull/553), [#554](https://github.com/fuse-open/uno/pull/554) | Windows keyboard modifiers, smooth live resize + Per-Monitor V2 DPI + horizontal wheel, native extended title bar, zero-alloc idle `MainLoop`, resize cursors + `Cursor.Hide`/`Show` balance |
| [`fuse-open/fuselibs`](https://github.com/fuse-open/fuselibs) | [#1542](https://github.com/fuse-open/fuselibs/pull/1542), [#1543](https://github.com/fuse-open/fuselibs/pull/1543), [#1544](https://github.com/fuse-open/fuselibs/pull/1544), [#1546](https://github.com/fuse-open/fuselibs/pull/1546), [#1547](https://github.com/fuse-open/fuselibs/pull/1547), [#1548](https://github.com/fuse-open/fuselibs/pull/1548), [#1549](https://github.com/fuse-open/fuselibs/pull/1549), [#1550](https://github.com/fuse-open/fuselibs/pull/1550), [#1551](https://github.com/fuse-open/fuselibs/pull/1551), [#1553](https://github.com/fuse-open/fuselibs/pull/1553), [#1554](https://github.com/fuse-open/fuselibs/pull/1554), [#1555](https://github.com/fuse-open/fuselibs/pull/1555) | Video triggers/temp-file isolation/WPF idle polling, smooth desktop wheel scrolling, desktop pointer buttons & `Panel.Capture` PNG pinning, desktop `FuseTextEdit` editing, pure-Uno EXIF reader, crisp zoomed text rasterization, Android `VideoView` state/units, transparent `<GraphicsView>` redraws, Android status bar contrast, Android `SingleViewHost` clipping |
| [`fuse-open/fuse-preview`](https://github.com/fuse-open/fuse-preview) | [#4](https://github.com/fuse-open/fuse-preview/pull/4), [#5](https://github.com/fuse-open/fuse-preview/pull/5) | Windows desktop preview + headless MCP automation mode, detaching compiler type metadata after builds |

## License

Source code is MIT licensed ([`LICENSE`](LICENSE)). See [`fuse-27/ARTWORK.md`](fuse-27/ARTWORK.md) for FUSE / 27 art and synthesized audio provenance, and [`prism/README.md`](prism/README.md) for font attribution.
