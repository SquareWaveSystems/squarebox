Regenerate the demo animation for the README.

## Prerequisites

Make sure VHS and its dependencies are installed:
- `vhs` — https://github.com/charmbracelet/vhs
- `ffmpeg`
- `ttyd`

If VHS is not installed, install it before proceeding. On macOS: `brew install vhs`. On Linux, download the latest .deb or binary from the VHS GitHub releases page.

## Steps

1. Work from the current review branch and keep the generated asset with the
   source changes that produced it.

2. If the setup flow changed, update `demo/setup-demo.sh`. It simulates the
   first-run experience and should match `setup.sh`. Keep these sections in sync:
   - Git identity prompts
   - GitHub CLI auth
   - AI coding assistant selection
   - Text editor (including Helix and TTT), default-editor, and TUI selection
   - Multiplexer (including Rex) and shell selection
   - SDK selection (Node.js, Python, Go, .NET, Rust)

3. If the user wants to change the recording settings (dimensions, theme, timing), update `demo/demo.tape`.

4. Run VHS to regenerate the animation:
   ```
   vhs demo/demo.tape
   ```
   This produces `demo/squarebox-setup.gif`.

   Tape gotchas, already handled in the current files:
   - Toggle `gum choose` items with `x`: gum 2.x no longer toggles on Space.
   - `Wait+Screen` reads the buffer from the top of scrollback, so prompts
     drawn after the screen scrolls are invisible to it. `vhs_reserve` in
     `setup-demo.sh` scrolls ahead and drops scrollback before each menu;
     call it before any new prompt the tape waits on.
   - `setup-demo.sh` unsets desktop-theme `GUM_*`/`BACKGROUND`/`FOREGROUND`
     variables (Omarchy exports them) so the recording uses gum defaults.

5. Verify the output looks correct by checking the file size and extracting a few sample frames with ffmpeg if available.

6. Confirm README references the tracked `demo/squarebox-setup.gif` asset and
   include the regenerated GIF in the same review as the flow changes.

## Website card animation

The squarewavesystems.com.au squarebox card uses a separate cool-retro-term
recording that matches the opcilloscope card:

```
demo/record-website.sh            # writes demo/squarebox-retro.webp
```

It plays `demo/website-demo.sh` (a self-playing ~8.6s loop) in cool-retro-term
on a headless Xvfb display with the CRT look from `demo/website-crt-profile.json`,
cuts exactly one cycle, and encodes a 400x400 looping WebP. Requires
`cool-retro-term`, `xorg-server-xvfb`, `ffmpeg`, `sqlite3`, `gum`, and `toilet`.
Copy the result to the website repository's `src/images/squarebox-retro.webp`.
