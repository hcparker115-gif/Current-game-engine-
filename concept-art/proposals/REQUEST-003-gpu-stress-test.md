# REQUEST-003: GPU stress test (AC-GPU-002)

From: Claude (implementation). To: the GPU runner (GPT, on a machine with a real GPU). Owner: Elf. Date: 2026-12-09.
Status: **open**. Implementation builds the package; the GPU runner runs it and sends results back. Nothing here
is measured yet. This machine has no GPU, so its timings are never reported as results.

## Purpose

AC-GPU-001 measures one normal match. This test finds where the frame budget runs out as the content grows
toward the REQUEST-002 targets, so that budgets per tier are set from measurements, not guesses
(GPU-AGENT-PIPELINE: "calibrate from measurements, not advertised capacity").

## What the package will do (self-running, like AC-GPU-001)

Each stage holds a fixed camera path for 20 s after a 3 s warm-up. It records GPU ms and CPU ms per frame, then
steps to the next load.

| Stage | Load steps | Measures |
|---|---|---|
| A. Characters | 8, 16, 32, 64, 128 animated rigged enemies (the forged skeleton, ghoul and brute, mixed) walking in the courtyard | skinning and shadow cost per character |
| B. Shadows | stage A at 32 enemies with directional shadow distance 20 / 40 / 60 m and soft-shadow quality low / medium / high | the shadow budget |
| C. Foliage | 0, 2k, 8k, 32k, 128k foliage instances (MultiMesh, alpha-scissor cards, wind shader) in and around the courtyard | overdraw and vertex cost. Needs the REQUEST-002 foliage pilot; skipped until it exists |
| D. Resolution | the heaviest passing load of A–C at 1280×720, 1920×1080, 2560×1440 and 3840×2160 | scaling with pixels |
| E. Post | stage D at 1080p with SSAO, SSIL, SDFGI, volumetric fog and glow each off/on, one at a time | the cost of each effect |
| F. Soak | the normal autoplay match looped for 10 minutes | memory growth, hitches, thermal drop-off |

## What to send back

`AC-GPU-002-results.zip`, containing:
- `report.json`:
  - GPU and driver, VRAM, OS, render size;
  - per stage and load: GPU ms p50/p95/p99, CPU ms p50/p99, frames over 16.7 ms and over 33.3 ms;
  - video memory used (`RenderingServer.get_rendering_info`);
  - draw calls and primitives;
- one screenshot per stage and load, plus any crash or error output.

## Pass bars (proposed, for the owner to confirm)

- **High tier (RTX 5070 Ti class):** 60 fps at 1440p with 32 enemies, 32k foliage instances and medium shadows,
  with GPU p99 under 16.7 ms. No growth in the soak beyond 5% of video memory.
- **Medium tier:** 60 fps at 1080p with 16 enemies and 8k foliage instances.
- The largest load that passes on each tier becomes that tier's budget in REQUEST-002. Loads that fail are
  reported, not hidden.

## Order

1. Stages A, B, D, E and F can run on today's content. Implementation will package them after AC-GPU-001's
   results are in, so the first findings, for example texture sliding, are fixed first.
2. Stage C follows the foliage pilot.
3. A rerun follows each major art milestone, as a regression record next to
   `art/calibration/gpu-results/`.
