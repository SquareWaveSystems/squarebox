#!/usr/bin/env bash
# Demo version of install.sh + first-run setup.sh — real gum prompts, stubbed
# installs. Driven by demo/demo.tape. Keep the prompts and option lists in sync
# with setup.sh when they change.
set -euo pipefail

# Render with gum's own defaults, as inside a fresh Box: desktop themes (Omarchy,
# for one) export GUM_* and BACKGROUND/FOREGROUND styling that would otherwise
# paint the recording.
while IFS= read -r _var; do
    case "$_var" in
        GUM_*|BACKGROUND|FOREGROUND|BORDER_BACKGROUND|BORDER_FOREGROUND) unset "$_var" ;;
    esac
done < <(compgen -e)
export COLORTERM=truecolor TERM=xterm-256color

# Shown in the MOTD. Defaults to the latest stable tag (the one install.sh
# resolves via /releases/latest), not a prerelease.
DEMO_VERSION="${DEMO_VERSION:-$(git tag -l 'v*' --sort=-v:refname 2>/dev/null | grep -v -- - | head -1)}"
DEMO_VERSION="${DEMO_VERSION:-v1.x}"

dim() { printf '\e[38;5;245m%s\e[0m\n' "$*"; }

# Simulated run_with_spinner: shows gum spinner briefly, then green checkmark
run_with_spinner() {
    local title="$1"
    local duration="${2:-0.8}"
    gum spin --spinner dot --title "$title" -- sleep "$duration"
    gum style --foreground 2 "✓ ${title%...}"
}

section_header() {
    echo
    gum style --foreground 212 --bold "$1"
    vhs_reserve
}

# VHS's Wait+Screen matches the buffer from the top of scrollback, so it cannot
# see a prompt drawn after the screen has scrolled. Scroll now to leave room
# for the next menu (as the terminal would when gum draws it), then drop the
# scrollback so the menu lands in what Wait+Screen reads. Nothing visible changes.
vhs_reserve() {
    local rows=13
    printf '%*s' "$rows" '' | tr ' ' '\n'
    printf '\e[%dA\e[3J' "$rows"
}

# --- Host shell: the one-line install from the README (typed by the tape) ---
clear
printf '\e[1;34m~\e[0m \e[1;32m❯\e[0m '
read -r _install_cmd

# --- install.sh (condensed) ---
dim "Cloning squarebox..."
sleep 0.3
dim "Using published Release ${DEMO_VERSION}..."
sleep 0.3
gum spin --spinner dot --title "Pulling Candidate image ghcr.io/squarewavesystems/squarebox@sha256:…" -- sleep 1.2
sleep 0.4

# --- First-run setup.sh inside the Box ---
clear
gum style --border double --padding "0 2" --border-foreground 208 "🟧📦 squarebox setup"
echo

# Git identity — real gum input (same as setup.sh first run)
gum input --placeholder "Your Name" --header "Git name:" --width 40 >/dev/null || true
gum input --placeholder "you@example.com" --header "Git email:" --width 40 >/dev/null || true

# GitHub CLI (already authenticated)
sleep 0.3
echo "GitHub CLI: already authenticated"

# AI assistants — real gum choose (same as setup.sh)
section_header "AI Coding Assistants"
selected=$(gum choose --no-limit \
    --header "Select AI coding assistants (space=toggle, enter=confirm):" \
    "Claude Code" "GitHub Copilot CLI" "Google Gemini CLI" \
    "OpenAI Codex CLI" "OpenCode" "Pi Coding Agent" "Oh My Pi") || true

node_installed=false
while IFS= read -r line; do
    [ -z "$line" ] && continue
    case "$line" in
        "Claude Code")
            run_with_spinner "Installing Claude Code..." 0.8
            ;;
        "GitHub Copilot CLI"|"Google Gemini CLI"|"OpenAI Codex CLI"|"Pi Coding Agent")
            if ! $node_installed; then
                run_with_spinner "Installing Node.js (via mise)..." 1
                node_installed=true
            fi
            run_with_spinner "Installing ${line}..." 0.8
            ;;
        "Oh My Pi")
            run_with_spinner "Installing Oh My Pi (via mise)..." 0.8
            ;;
        "OpenCode")
            run_with_spinner "Installing OpenCode..." 0.8
            ;;
    esac
done <<< "$selected"

# Editors — real gum choose (same as setup.sh)
section_header "Text Editors"
echo "Nano is always available and remains the fallback default unless you choose an installed editor instead."
selected=$(gum choose --no-limit \
    --header "Select text editors to install:" \
    "micro" "edit" "fresh" "helix" "nvim" "ttt") || true

installed_editors=()
while IFS= read -r line; do
    [ -z "$line" ] && continue
    case "$line" in
        micro) run_with_spinner "Installing Micro..." 0.6; installed_editors+=(micro) ;;
        edit)  run_with_spinner "Installing Edit..." 0.6; installed_editors+=(edit) ;;
        fresh) run_with_spinner "Installing Fresh..." 0.6; installed_editors+=(fresh) ;;
        helix) run_with_spinner "Installing Helix..." 0.6; installed_editors+=(hx) ;;
        nvim)  run_with_spinner "Installing Neovim..." 0.6; installed_editors+=(nvim) ;;
        ttt)   run_with_spinner "Installing TTT..." 0.6; installed_editors+=(ttt) ;;
    esac
done <<< "$selected"

if [ ${#installed_editors[@]} -gt 1 ]; then
    echo
    vhs_reserve
    gum choose --header "Select default editor (\$EDITOR):" \
        "nano" "${installed_editors[@]}" >/dev/null || true
fi

# TUI tools
section_header "TUI Tools"
selected=$(gum choose --no-limit \
    --header "Select TUI tools to install:" \
    "lazygit" "gh-dash" "yazi" "elio") || true

while IFS= read -r line; do
    [ -z "$line" ] && continue
    run_with_spinner "Installing ${line}..." 0.6
done <<< "$selected"

# Terminal multiplexers — real gum choose (same as setup.sh)
section_header "Terminal Multiplexers"
selected=$(gum choose --no-limit \
    --header "Select terminal multiplexer:" \
    "tmux" "zellij" "herdr" "rex") || true

while IFS= read -r line; do
    [ -z "$line" ] && continue
    case "$line" in
        tmux)   run_with_spinner "Installing tmux..." 0.6 ;;
        zellij) run_with_spinner "Installing Zellij..." 0.6 ;;
        herdr)  run_with_spinner "Installing Herdr..." 0.6 ;;
        rex)    run_with_spinner "Installing Rex..." 0.6 ;;
    esac
done <<< "$selected"

# SDKs — real gum choose (same as setup.sh)
section_header "SDKs"
selected=$(gum choose --no-limit \
    --header "Select SDKs to install:" \
    "Node.js" "Python" "Go" ".NET" "Rust") || true

sdk_summary=()
while IFS= read -r line; do
    [ -z "$line" ] && continue
    case "$line" in
        "Node.js")
            if $node_installed; then
                echo "Node.js already installed, skipping."
            else
                run_with_spinner "Installing Node.js (via mise)..." 1
                node_installed=true
            fi
            sdk_summary+=("Node 22.x")
            ;;
        "Python") run_with_spinner "Installing Python (via mise)..." 0.8; sdk_summary+=("Python 3.x") ;;
        "Go")     run_with_spinner "Installing Go (via mise)..." 0.8; sdk_summary+=("Go 1.x") ;;
        ".NET")   run_with_spinner "Installing .NET (via mise)..." 0.8; sdk_summary+=(".NET 9.x") ;;
        "Rust")   run_with_spinner "Installing Rust (via mise)..." 0.8; sdk_summary+=("Rust 1.x") ;;
    esac
done <<< "$selected"

# Shell
section_header "Shell"
selected=$(gum choose --header "Select default shell:" \
    "bash" "zsh (experimental)" "fish (experimental)" "powershell (experimental)") || true
[ -n "$selected" ] && run_with_spinner "Configuring ${selected}..." 0.7

echo
gum style --border double --padding "0 2" --border-foreground 208 "All boxed up 📦"
sleep 0.6

# --- MOTD as the new login shell starts (mirrors motd.sh) ---
echo
vhs_reserve
printf '\e[1;38;5;208m'
toilet -f smblock --metal "squarebox"
printf '\e[0m'
printf '\e[38;5;208m  🟧📦 You'\''re in the box.\e[0m\e[38;5;245m  (%s)\e[0m\n' "$DEMO_VERSION"
printf '\e[38;5;172m  %s\e[0m\n' "$(date '+%A, %B %d %Y  %H:%M')"
if [ ${#sdk_summary[@]} -gt 0 ]; then
    sdk_line="${sdk_summary[0]}"
    for s in "${sdk_summary[@]:1}"; do sdk_line+=" ◆ $s"; done
    printf '\e[38;5;245m  %s\e[0m\n' "$sdk_line"
fi
printf '\e[38;5;208m  ✦ sqrbx-help\e[0m\e[38;5;245m — commands and keyboard shortcuts\e[0m\n'

# Fake starship prompt
echo
printf '\e[1;36m/workspace\e[0m\n'
printf '📦 \e[1;32m❯\e[0m '
# Keep the prompt on screen until the tape stops recording.
sleep 60
