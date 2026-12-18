# FUSE / 27

A fictional São Paulo electronic music festival showcase app built with Fuse 3 (`UX` + `JavaScript` + native `Uno`/OpenGL).

![FUSE / 27 Discover Desktop](../media/fuse27-discover-desktop.png)

## What It Stresses

- **250,000 audio-reactive GPU particles (`Native/LightField.uno`):** Interactive 3D OpenGL particle field (`Knot`, `Bloom`, `Spiral`) driven by pre-extracted stereo frequency bands (`Music/Fuse27.bands`) at 240 fps on Windows desktop and 120 fps on Android.
- **Multi-cue audio & phase scope (`Native/CueDeck.uno`, `Native/AudioMeter.uno`):** 15 original synthesized eight-bar loops packed into one keyframe-aligned `Music/Fuse27.mp4` (`tools/render-music.cjs`), exercising `Fuse.Controls.Video` autoplay/looping/seeking on Windows WPF and Android `MediaPlayer` (`fuselibs#1542`, `#1543`, `#1546`, `#1551`).
- **Transparent `<GraphicsView>` & spinning vinyl (`Native/Lacquer.uno`):** Custom OpenGL shader disc composited cleanly over native UI on both Desktop and Android (`fuselibs#1553`).
- **Rich multi-page UX:** Discover feed, searchable schedule with overlap detection, personal weekend planner with `.ics` export, shortest-path venue walking map, 3D-flipping festival pass, poster creator, typography showcase, and bespoke Windows title bar (`uno#552`).

| 250k Audio-Reactive Particles (Desktop, 236 fps) | Android 17 / Galaxy Z Fold 8 |
|---|---|
| ![FUSE / 27 Lights Desktop](../media/fuse27-lights-desktop.png) | ![FUSE / 27 Android](../media/fuse27-android.png) |

## Running

```bash
uno build dotnet --run
# or Android:
uno build android --run
```

If running against local `uno` / `fuselibs` checkouts, add a gitignored `.unoconfig` in this folder pointing to `../../uno/lib` and `../../fuselibs/Source`.

### Tests & Media Regeneration

```bash
node tools/feed.test.cjs
node tools/logic.test.cjs

# Optional (requires ffmpeg on PATH):
node tools/render-music.cjs
node tools/extract-audio-bands.cjs
node tools/check-media.cjs
```

## Art & Audio Provenance

All festival branding, artist portraits, and synthesized audio tracks are original fictional content created specifically for this demo. See [`ARTWORK.md`](ARTWORK.md) for details and prompts.
