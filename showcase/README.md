# The Current: engine showcase

A river of agents flows from the left edge to the beacon on the right. Movement, flow-field pathing,
separation, wall-breaking and drawing all run in Current Native's `CrowdSim`; `showcase.gd` only owns the map,
the tools and the HUD.

| Input | Action |
|---|---|
| Left-drag | Paint with the current tool: Wall (breakable), Rock (solid), Erase, Blast |
| Right-drag | Erase |
| 1–4 | Choose a tool |
| F | Show the flow field |
| Space | Pause |
| R | New map |

The crowd size buttons go from 1,000 to 10,000 agents. The panel shows the simulation time per step, the crowd's
draw time (always 3 draw calls), the platform, and a state checksum that is identical for identical inputs.

## Run on desktop

Build Current Native first (`cd ../native && ./bootstrap.sh && scons`), then open this folder in Godot 4.5+.
`addons/current_native` is a link to `../native/addons/current_native`.

A headless check that saves a screenshot:

```bash
godot --path . -- --shot=/tmp/showcase.png --frames=400
```

## Web build

1. Build the native module for the web (Emscripten, no threads):

```bash
cd ../native && scons platform=web threads=no target=template_release
```

2. Export with the `Web` preset; it needs Godot's `web_dlink_nothreads_release` export template:

```bash
godot --headless --path . --export-release "Web" ../build/web/index.html
```

3. To host where files must stay under 15 MB, publish `web/shell.html` as the page. Split `index.side.wasm` into
   `side.0.wasm` … `side.3.wasm` (`split -b 11500000 -d -a 1 index.side.wasm side.`, then add `.wasm`) and rename
   `index.pck` to `index.pck.wasm`. The shell downloads the chunks with a progress bar and joins them. Update
   `fileSizes['index.pck']` in the shell if the pack size changes.

### Threaded web build

The `Web (threads)` preset exports a build where `CrowdSim` runs on Web Workers. Build the threaded module, then
export with Godot's `web_dlink_release` template:

```bash
cd ../native && scons platform=web threads=yes target=template_release
```

```bash
godot --headless --path . --export-release "Web (threads)" ../build/web-threads/index.html
```

Threads need `SharedArrayBuffer`, so the page must be served cross-origin isolated, with
`Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp`. On a host that can't set
headers, enable the preset's Progressive Web App option; Godot's service worker then adds them. The results are
bit-identical to the single-threaded build. In headless Chromium with two workers, a 10,000-agent step took
2.9 ms threaded against 4.8 ms single-threaded.
