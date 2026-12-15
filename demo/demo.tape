# SquareBox install + first-run demo — https://github.com/charmbracelet/vhs
#
# Record:
#   vhs demo/demo.tape      (or demo/record.sh)
#
# Requires: vhs, ttyd, ffmpeg, gum, toilet
#
# Each step waits for the prompt it drives to be on screen, so timing follows
# demo/setup-demo.sh rather than hand-tuned sleeps. Toggle with "x": gum 2.x
# dropped Space as a toggle key, and gum 0.17 (the Box) accepts both.

Output demo/squarebox-setup.gif

Set Shell "bash"
Set FontSize 16
Set Width 900
Set Height 600
Set Padding 24
Set Margin 0
Set Theme "Catppuccin Frappe"
Set TypingSpeed 60ms
Set WindowBar Colorful
Set BorderRadius 8
Set CursorBlink false
Set LoopOffset 0

Hide
Type "bash demo/setup-demo.sh"
Enter
Wait+Screen@5s /❯/
Show

# --- The README one-liner on the host ---
Sleep 600ms
Type@22ms "curl -fsSL https://github.com/SquareWaveSystems/squarebox/releases/latest/download/install.sh | bash"
Sleep 500ms
Enter

# --- Git identity (first run) ---
Wait+Screen@15s /Git name:/
Sleep 500ms
Type "Ada Lovelace"
Sleep 300ms
Enter
Wait+Screen@5s /Git email:/
Sleep 300ms
Type@40ms "ada@example.com"
Sleep 300ms
Enter

# --- AI assistants: Claude Code (1st) + OpenAI Codex CLI (4th) ---
Wait+Screen@10s /Select AI coding assistants/
Sleep 700ms
Type "x"
Sleep 250ms
Down 3
Sleep 250ms
Type "x"
Sleep 600ms
Enter

# --- Editors: micro (1st) + helix (4th) ---
Wait+Screen@15s /Select text editors/
Sleep 600ms
Type "x"
Sleep 250ms
Down 3
Sleep 250ms
Type "x"
Sleep 600ms
Enter

# --- Default editor: nano, micro, hx -> hx ---
Wait+Screen@10s /Select default editor/
Sleep 500ms
Down 2
Sleep 500ms
Enter

# --- TUI tools: lazygit (1st) + yazi (3rd) ---
Wait+Screen@10s /Select TUI tools/
Sleep 500ms
Type "x"
Sleep 250ms
Down 2
Sleep 250ms
Type "x"
Sleep 500ms
Enter

# --- Multiplexer: tmux (1st) ---
Wait+Screen@10s /Select terminal multiplexer/
Sleep 500ms
Type "x"
Sleep 500ms
Enter

# --- SDKs: Node.js (already there via Codex) + Python ---
Wait+Screen@10s /Select SDKs/
Sleep 500ms
Type "x"
Sleep 250ms
Down
Sleep 250ms
Type "x"
Sleep 500ms
Enter

# --- Shell: keep bash ---
Wait+Screen@10s /Select default shell/
Sleep 700ms
Enter

# --- Linger on the MOTD so the loop ends on the payoff ---
Wait+Screen@15s /You're in the box/
Sleep 5s
