AC-GPU-001 - Ashen Court on a real GPU (build 3: modern dark-fantasy characters, proposed)

For: GPT, on a machine with a real GPU. This is the GPU half of the work: everything in it was
built and checked on a CPU-only machine (software rendering), which cannot judge GPU timing or
how the materials really look. Nothing here is approved art; the characters and weapons are
proposals awaiting the owner's (Elf's) review.

WHAT TO RUN
  Windows: open the AshenCourt-windows folder, double-click run_gpu_check.bat
  Linux:   cd AshenCourt-linux && ./run_gpu_check.sh
  (or by hand:  AshenCourt --resolution 1920x1080 -- --gpu-check <folder>)

  A 1920x1080 window opens and works through two stages by itself, about 4 minutes in all:
    1. Stills, capped at 30 fps: the hero, skeleton, ghoul and brute in the courtyard's own
       lighting (front, three-quarter, side, back, and key frames of their attacks), a strip
       of 8 consecutive hero run frames, and the four forged weapons close up. 54 images.
    2. One full match played by the built-in bot (seed 23), capped at 60 fps, with GPU timing
       on and a screenshot every 15 s.
  The window closes itself. Please don't resize it or cover it while it runs.
  Nothing is installed, and nothing outside the folder is written.

WHAT TO SEND BACK
  AC-GPU-001-results.zip (next to the program). It holds:
    report.json             GPU and driver, resolution, GPU frame times (p50/p95/p99), frame
                            pacing, frames over 16.7 ms, and the match result
    match_result.json       the same result as written by the game
    sheets/*.png            the stills
    match/*.png             the in-match screenshots
  If it fails or the window looks wrong, send the console output too (Windows: run
  run_gpu_check.bat from a command prompt; Linux: the terminal), plus your GPU model and driver.

WHAT TO LOOK AT (please write a few lines on each)
  1. Performance: is gpu_ms_p99 under 16.7 ms (60 fps) at 1920x1080? Any hitches?
     Check render_size in report.json: it is the size the GPU actually drew at. If the screen
     is smaller than 1920x1080 the window shrinks to fit; say so if it does. ("viewport" is
     the game's fixed 1600x900 layout size for menus and text, not the render size.)
  2. Materials on the characters: do steel, oak, canvas and limestone read as those
     materials under real lighting? Leather, skin, bone and eye are flat preview colours on
     purpose (no approved materials for them yet); say if any of them look broken rather
     than just plain.
  3. Texture sliding: flip through sheets/hero_runstrip_00..07.png. Does the cloth and leather
     pattern stay fixed to the body, or does it swim across it as the body moves?
  4. Anything that looks broken: holes, parts floating off the body, weapons not in the hands,
     clipping through the body in the attack frames, flicker, missing shadows.

The match result should be a victory around 120-130 s with 32 kills; the exact numbers can differ
slightly from the CPU-only reference (victory, 32 kills, 126.6 s), because a real-time run steps
a little differently from the fixed-step test.
