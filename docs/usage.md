# Usage reference

[Back to README](../README.md) · [Security](../SECURITY.md)

- [Installing Docker](#installing-docker)
- [Advanced installation](#advanced-installation)
- [Windows installation](#windows-installation)
- [Server deployment](#server-deployment)
- [Agent profile](#agent-profile)
- [Shell configuration](#shell-configuration)
- [Editor configuration](#editor-configuration)
- [SDK configuration](#sdk-configuration)
- [Help and reconfiguration](#help-and-reconfiguration)
- [Aliases](#aliases)
- [Rex server](#rex-server)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Updates and rebuilds](#updates-and-rebuilds)
- [Dev Containers and Codespaces](#dev-containers-and-codespaces)
- [Uninstall and recovery](#uninstall-and-recovery)
- [Verify a Release](#verify-a-release)

## Installing Docker

**macOS** (via [Homebrew](https://brew.sh)):

    brew install --cask docker-desktop

**Linux** (official convenience script - inspect it first at [get.docker.com](https://get.docker.com)):

    curl -fsSL https://get.docker.com | sh && sudo usermod -aG docker $USER

Log out and back in (or run `newgrp docker`) so your shell picks up the new group.

**Windows** (via [winget](https://learn.microsoft.com/en-us/windows/package-manager/winget/), in PowerShell 7.2+):

    winget install --id Docker.DockerDesktop -e

On macOS and Windows, start Docker Desktop once after install so the daemon is
running before you continue.

## Advanced installation

By default the installer pulls the latest published Release. To read the script before you
run it:

```bash
(
  set -euo pipefail
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  curl -fsSLo "$tmp/install.sh" \
    https://github.com/SquareWaveSystems/squarebox/releases/latest/download/install.sh
  less "$tmp/install.sh"
  bash "$tmp/install.sh"
)
```

| Flag | Purpose |
|------|---------|
| `--build` | Build the Release from source instead of pulling it |
| `--edge` | Build the latest commit on `main` |
| `--adopt` | Take over an installation made before v1.1 (needed once) |
| `--verbose` | Show full build, pull, and Git output |

To pass a flag to the one-line installer:

```bash
curl -fsSL https://github.com/SquareWaveSystems/squarebox/releases/latest/download/install.sh | bash -s -- --edge
```

You can also set these variables. The installer remembers them, so `sqrbx-rebuild` reuses
your choices.

| Variable | Default | Purpose |
|----------|---------|---------|
| `SQUAREBOX_DIR` | `~/squarebox` | Install location. Use durable storage if your home directory isn't, such as `/mnt/user/appdata/squarebox` on Unraid. |
| `SQUAREBOX_WORKSPACE` | `$SQUAREBOX_DIR/workspace` | Host directory mounted at `/workspace`. Use a dedicated project directory; [some paths are refused](../SECURITY.md#the-workspace-can-change-what-the-host-runs). |
| `SQUAREBOX_TAG` | latest stable | Release to install, such as `v1.2.1`. Rebuilds stay on it until you set `latest`. |
| `SQUAREBOX_IMAGE` | from the Release | Image repository, for development and testing. |
| `SQUAREBOX_BUILD` | `0` | `1` is the same as `--build`. |
| `SQUAREBOX_EDGE` | `0` | `1` is the same as `--edge`. |
| `SQUAREBOX_RUNTIME` | detected | `docker` or `podman`. |
| `SQUAREBOX_HOME_VOLUME` | `squarebox-home` | Volume that holds `/home/dev`. |
| `SQUAREBOX_MEMORY_LIMIT` | `auto` | Such as `8g` or `4096m`. `auto` is three quarters of the runtime's memory; `0` removes the limit. PowerShell: `-MemoryLimit`. |
| `SQUAREBOX_CPU_LIMIT` | `auto` | Such as `4` or `2.5`. `auto` leaves one CPU for the host; `0` removes the limit. PowerShell: `-CpuLimit`. |
| `SQUAREBOX_FORWARD_SSH_AGENT` | `0` | `1` forwards your SSH agent. See [SSH access](../SECURITY.md#ssh-access). |
| `SQUAREBOX_MOUNT_SSH` | `0` | `1` mounts `~/.ssh`, **private keys included**. See [SSH access](../SECURITY.md#ssh-access). |
| `PUID` / `PGID` | your user (Linux) | Owner of files on the host. Only an install run as root can change these, for example to `99` / `100` on Unraid. |

**Non-interactive provisioning** — set any of these to a comma-separated list to
pre-select a toolset and install it without prompts (handy for servers and
scripted installs). Values use the same keys as `sqrbx-setup`:

| Variable | Selects |
|----------|---------|
| `SQUAREBOX_AI` | AI assistants (`claude,copilot,gemini,codex,opencode,pi,omp`) |
| `SQUAREBOX_SDKS` | language SDKs (`node,python,go,dotnet,rust`) |
| `SQUAREBOX_EDITORS` | editors (`micro,edit,fresh,helix,nvim,ttt`; Helix launches as `hx`) |
| `SQUAREBOX_TUIS` | TUI tools (`lazygit,gh-dash,yazi,elio`) |
| `SQUAREBOX_MULTIPLEXERS` | multiplexers (`tmux,zellij,herdr,rex`) |
| `SQUAREBOX_GIT_NAME` / `SQUAREBOX_GIT_EMAIL` | git identity (when no host gitconfig) |

Example:

```bash
curl -fsSL https://github.com/SquareWaveSystems/squarebox/releases/latest/download/install.sh \
  | env SQUAREBOX_AI=claude SQUAREBOX_SDKS=node,python bash
```

The settings are stored in `<SQUAREBOX_DIR>/.squarebox/install-state`. Don't edit that file
by hand.

## Windows installation

In PowerShell 7.2 or newer:

    irm https://github.com/SquareWaveSystems/squarebox/releases/latest/download/install.ps1 | iex

That form can't take flags. After the first install, run the local copy instead:

    .\install.ps1              # reinstall or update
    .\install.ps1 -Edge        # build the latest main
    .\install.ps1 -Build       # build the Release from source
    .\install.ps1 -Adopt       # take over an installation made before v1.1
    .\install.ps1 -MountSsh    # mount %USERPROFILE%\.ssh read-only

You can also use the Bash installer from Git Bash, which can forward an SSH agent. Install,
rebuild, and uninstall from the same one: cross-adapter state consumption is rejected. To
switch, run this from PowerShell 7:

    ./scripts/migrate-windows-adapter.ps1 -Target PowerShell    # or -Target GitBash

## Server deployment

The `curl | bash` installer is built around an interactive desktop shell. To run
squarebox as a persistent server container you attach into on demand — on
Unraid, a NAS, or a VPS — use the prebuilt image directly with the bundled
`docker-compose.yml`:

    cp .env.example .env        # set PUID/PGID, the workspace path, and a tag
    docker compose up -d
    docker compose exec -u dev squarebox bash

Set `PUID`/`PGID` in `.env` to match your host so files squarebox writes to the
workspace mount are owned correctly — on Unraid that's `99` / `100`. The `-u dev`
on `exec` is needed because the container starts as root (to apply PUID/PGID)
then drops to the `dev` user; `exec` bypasses that, so `-u dev` lands you where
you want to be.

Per-user state (shell history, gh auth, mise toolchains, AI-assistant state)
lives in the `squarebox-home` named volume and survives image updates; your code
lives on the host at the workspace path. To update, pull a newer tag and
`docker compose up -d`. The published image is multi-arch (amd64 + arm64), so it
also runs on ARM NAS/VPS hosts.

The `latest` tag moves. To stay on one Release, set `SQUAREBOX_IMAGE_REF` to the `image_ref`
in its `release.json`.

On a shared server, give each user their own container under rootless Docker or Podman.
Anyone who can run `docker exec` against rootful Docker is effectively root on the host.

> **Unraid:** `/root` is cleared on reboot, so a plain `curl | bash` install is lost. Use
> Compose with a workspace under `/mnt/user/appdata`, or point `SQUAREBOX_DIR` and
> `SQUAREBOX_WORKSPACE` there. Never use all of `/mnt/user` or `/boot` as the workspace.

## Agent profile

A second squarebox for AI agents that run unattended. It has its own empty home, so your
everyday logins aren't in it, and it can only reach listed hosts. It limits what a misled
agent can do, but it isn't a sandbox: see
[Running unattended AI agents](../SECURITY.md#running-unattended-ai-agents) for what it
does and doesn't stop.

It needs Docker 28 or newer with Compose, and runs beside your normal squarebox:

    cd ~/squarebox                    # or any clone of this repository
    cp agent.env.example agent.env    # then set SQUAREBOX_WORKSPACE to one project
    docker compose --env-file agent.env up -d
    docker compose --env-file agent.env exec -u dev squarebox bash

Choose a workspace outside `~/squarebox`, because `sqrbx-uninstall --purge` deletes that
directory. Inside the container, run `sqrbx-setup`, then sign in with
[tokens made for this agent](../SECURITY.md#what-the-agent-profile-does).

### Allowing more hosts

[`egress/default-allowlist`](../egress/default-allowlist) already covers squarebox's setup
and updates, common package registries, and the supported assistants. To see what was
refused:

    docker compose --env-file agent.env logs --no-log-prefix egress | grep DENY

To add hosts, run `cp egress/allowlist.example agent-allowlist`, set
`SQUAREBOX_EGRESS_ALLOWLIST=./agent-allowlist` in `agent.env`, and list one per line:

    registry.example.com          # ports 80 and 443
    *.internal.example.com        # subdomains, not internal.example.com itself
    git.example.com:8443          # one specific port

Run `docker compose --env-file agent.env up -d` once to use the new file, and
`docker compose --env-file agent.env restart egress` after each later edit. A mistake in the
file stops the proxy and leaves the container offline.

If you don't know which hosts you need, set `SQUAREBOX_EGRESS=audit` for a while. It allows
unlisted hosts and logs them as `WOULD-DENY`.

A host with a private address needs its exact name on the list, not a wildcard.

Only HTTP and HTTPS work. Use HTTPS Git remotes, not SSH. Programs that ignore the proxy
variables fail to connect.

### Removing it

This deletes the container, its home, and every login in it. Revoke the agent's tokens too.

    docker compose --env-file agent.env down -v

## Shell configuration

Bash is the default. Choose Zsh, Fish, or PowerShell during setup, or later with
`sqrbx-setup shell`. All of them get the same prompt, aliases, zoxide, and SDK paths.
Squarebox is tested mainly with Bash, so please report any problems in the others.

| Shell | What setup installs |
|-------|---------------------|
| Zsh | [zsh](https://www.zsh.org), [Oh My Zsh](https://ohmyz.sh), [autosuggestions](https://github.com/zsh-users/zsh-autosuggestions), and [syntax highlighting](https://github.com/zsh-users/zsh-syntax-highlighting) |
| Fish | [fish](https://fishshell.com) |
| PowerShell | PowerShell 7 (`pwsh`) from its [GitHub release](https://github.com/PowerShell/PowerShell/releases) |

**Your own Bash settings go in `~/.bashrc.local`.** Squarebox replaces `~/.bashrc` at every
start, but never touches that file, and loads it last. In the other shells, edit the shell's
own configuration file.

To use Bash for one session, set `SQUAREBOX_NO_ZSH=1`, `SQUAREBOX_NO_FISH=1`, or
`SQUAREBOX_NO_PWSH=1`.

## Editor configuration

Selecting **nvim** offers to install the [LazyVim](https://www.lazyvim.org/) starter config to `~/.config/nvim`, turning Neovim into a preconfigured IDE. Plugins sync on first launch and persist in the `squarebox-home` volume. A Nerd Font in your terminal is recommended for icons; the starter is skipped if `~/.config/nvim` already exists, so your own config is never overwritten.

## SDK configuration

All SDKs are managed by [mise](https://github.com/jdx/mise) — a single
polyglot version manager. Selections are written to `~/.config/mise/config.toml`
and `mise activate` wires up shims and PATH automatically across bash, zsh,
and fish.

| SDK   | mise tool |
|-------|-----------|
| Node.js | `node` |
| Python  | `python` |
| Go      | `go` |
| .NET    | `dotnet` |
| Rust    | `rust` |

## Help and reconfiguration

Run `sqrbx-help` inside the container for a one-screen overview of the
`sqrbx-*` commands, Bash's fzf (`Ctrl+R`/`Ctrl+T`/`Alt+C`/`**<Tab>`) bindings,
and zoxide (`z`/`zi`) navigation. Zsh and Fish retain the `fzf`, `ff`, and
`eff` commands but do not claim those Bash-specific bindings. The MOTD points
to the help command on every shell start.

Re-run the first-run wizard at any time from inside the container with
`sqrbx-setup`. With no arguments it walks every section; pass one or more
section names to reconfigure just those: `git`, `github`, `ai`, `editors`,
`tuis`, `multiplexers`, `sdks`, `shell`. `sqrbx-setup --list` shows your
current selections and `sqrbx-setup --help` the usage.

## Aliases

| Alias | Command | Description |
|-------|---------|-------------|
| `ls` | `eza --icons` | Modern ls with icons |
| `ll` | `eza -la --icons` | Long listing with icons |
| `lsa` | `ls -a` (resolves to `eza --icons -a`) | List all including hidden files |
| `lt` | `eza --tree --level=2 --long --icons --git` | Tree view with git status |
| `lta` | `lt -a` | Tree view including hidden files |
| `cat` | `bat --paging=never` | Syntax-highlighted cat |
| `ff` | `fzf --preview 'bat ...'` | Fuzzy find with preview |
| `eff` | `$EDITOR "$(ff)"` | Fuzzy find and edit |
| `..` | `cd ..` | Go up one directory |
| `...` | `cd ../..` | Go up two directories |
| `....` | `cd ../../..` | Go up three directories |
| `c` | first selected AI tool | Launch selected AI assistant |
| `g` | `git` | Git shorthand |
| `gcm` | `git commit -m` | Commit with message |
| `gcam` | `git commit -a -m` | Stage all and commit |
| `gcad` | `git commit -a --amend` | Stage all and amend |
| `lg` | `lazygit` | Launch lazygit (if installed) |
| `claude-yolo` | `claude --dangerously-skip-permissions` | Claude without prompts |
| `copilot-yolo` | `copilot --allow-all` | Copilot CLI without permission prompts |
| `codex-yolo` | `codex --dangerously-bypass-approvals-and-sandbox` | Codex without prompts or sandboxing |
| `gemini-yolo` | `gemini --approval-mode=yolo` | Gemini CLI without prompts |
| `opencode-yolo` | `opencode --dangerously-skip-permissions` | OpenCode without prompts |
| `omp-yolo` | `omp --approval-mode yolo` | Oh My Pi without prompts |

The `*-yolo` aliases are generated only for selected AI tools that are
installed. They disable that tool's normal approval prompts; `codex-yolo` also
disables Codex's sandbox. Use them only in a workspace whose contents and
commands you trust, and consider the [agent profile](#agent-profile).

## Rex server

Choose `rex` under multiplexers to run a [Rex](https://www.superlogical.com/rex/)
server in squarebox for the Rex Mac and iOS apps. Rex is proprietary (free) and is
installed from Superlogical's signed APT repository (see
[where tools come from](maintaining.md#where-tools-come-from)).

The container starts your Rex server whenever it starts. By default the server listens
only on its owner-only Unix socket inside squarebox, so nothing outside can reach
it. To attach from your Mac or iPhone, answer yes to the Tailscale question in
`sqrbx-setup multiplexers`, or create the marker yourself:

```bash
touch ~/.squarebox-rex-tailscale
rex server stop; rex server start --tailscale
rex server status        # first time only: open the sign-in link it shows
rex server tailscale pair  # QR code for pairing a phone
```

Squarebox joins your tailnet as the device `rex` by default. Every Rex server
uses that default, so with several of them Tailscale renames the extra ones to
`rex-1`, `rex-2` and so on. To give this container a name that says where it runs,
put the name on the first line of the marker (one DNS label: letters, digits
and hyphens, at most 63 characters):

```bash
echo tower-squarebox-rex > ~/.squarebox-rex-tailscale
rex server stop; rex server start --tailscale --tailscale-hostname tower-squarebox-rex
```

Squarebox passes that name to Rex at every start. Rex has no other persistent
name setting, so `rex server tailscale rename` lasts only until the server
restarts. Only your own Tailscale identity is admitted. The enrolled identity and Rex's sessions are
kept in the Managed home (`~/.local/state/rex`), so they survive container
replacement. Rex keys them to the machine ID, which squarebox keeps in
`~/.squarebox-machine-id` and restores at every start. Under rootless Podman
squarebox can't restore it, so expect to sign in again after a replacement. To stop serving over Tailscale, delete `~/.squarebox-rex-tailscale`
and restart the server, or run `rex server tailscale logout` to remove the
device as well.

`sqrbx-update` does not upgrade Rex. Every container replacement (for example an image
upgrade) reinstalls the current stable release.

## Keyboard shortcuts

Squarebox uses one portable rule: `Super` belongs
to the OS/window manager, while `Ctrl` acts immediately in the focused app.
Herdr uses `Ctrl+Alt` for direct letter chords because many terminals collapse
`Ctrl+Shift+letter` into the unshifted control key. Its `F12` prefix remains
available as a compatibility fallback.

Herdr's generated default uses familiar app shortcuts:

| Feature | Herdr |
|---------|-------|
| New / close | `Ctrl+T` / `Ctrl+W` |
| Cycle / select tabs | `Ctrl+Tab`, `Ctrl+Shift+Tab` / `Ctrl+1-9` |
| Focus / swap pane | `Ctrl+Arrow` / `Ctrl+Shift+Arrow` |
| Sidebar / go to | `Ctrl+B` / `Ctrl+G` |
| Split right / down | `Ctrl+\\` / `Ctrl+Alt+\\` |
| Zoom / new workspace | `Ctrl+Alt+Z` / `Ctrl+Alt+N` |
| Compatibility prefix | `F12` |

These bindings intentionally take precedence over matching shell or nested-app
shortcuts while Herdr is focused. Existing `~/.config/herdr/config.toml` files
remain user-managed and are never replaced by setup.

Tmux and Zellij use matching defaults:

| Feature | Tmux | Zellij |
|---------|------|--------|
| Config path | `~/.config/tmux/tmux.conf` | `~/.config/zellij/config.kdl` |
| Prefix | `Ctrl+Space` | `Ctrl+Space` (Tmux mode) |
| Alternate prefix | `Ctrl+B` | `Ctrl+B` (Tmux mode) |
| Prefix help | — | `prefix ?` |
| Pane navigation | `Ctrl+Alt+Arrow` | `Ctrl+Alt+Arrow` |
| Pane resizing | `Ctrl+Alt+Shift+Arrow` | `Ctrl+Alt+Shift+Arrow` |
| Tab/window select | `Alt+1-9` | `Alt+1-9` |
| Tab/window cycle | `Alt+Left/Right` | `Alt+Left/Right` |
| Split horizontal | `prefix h` | `prefix h` |
| Split vertical | `prefix v` | `prefix v` |
| Scrollback | 50,000 lines | 50,000 lines |
| Copy mode | Vi keys | Vi-style scroll |
| Theme | Blue accent, top bar | Blue accent, compact layout |

## Updates and rebuilds

### Update tools (inside the container)

    sqrbx-update              # show available updates
    sqrbx-update --apply      # update every installed tool it manages
    sqrbx-update lazygit      # update one tool, or install it if it's missing
    sqrbx-update --list       # list tools and their versions

Some tools are part of the image, and usually update only when you rebuild. `sqrbx-update`
tells you which. If an update fails, the previous version is restored and the log is kept.

GitHub allows 60 anonymous API requests an hour from one address. If you see HTTP 403 errors
on a shared network, run `gh auth login` in squarebox, or set `GH_TOKEN`.

### Rebuild squarebox (from the host)

    sqrbx-rebuild

This gets the latest Release, or stays on the tag or edge build you chose, and replaces the
container.

| Kept | Reinstalled | Lost |
|------|-------------|------|
| Your workspace | Tools you chose in setup | APT packages you installed by hand |
| Your home: history, logins, assistant data, SDKs | Squarebox's own dotfiles | |
| Your install settings, including SSH access and limits | | |

To delete saved data as well, use `sqrbx-uninstall --purge` instead of removing the volume
by name.

## Dev Containers and Codespaces

Open this repository in VS Code with the
[Dev Containers extension](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers),
or launch it in [GitHub Codespaces](https://github.com/features/codespaces). It builds the
full image and mounts the repository at `/workspace`. Each Dev Container has its own home
volume, which survives rebuilds.

The setup wizard can't run while the container is being created, so Claude Code and Node.js
are installed for you. To change that, set these variables, or set one to an empty string to
skip it:

| Variable | Default | Selects |
|----------|---------|---------|
| `SQUAREBOX_DC_AI` | `claude` | AI assistants (`claude,copilot,gemini,codex,opencode,pi,omp`) |
| `SQUAREBOX_DC_SDKS` | `node` | SDKs (`node,python,go,dotnet,rust`) |
| `SQUAREBOX_DC_EDITORS` | _(none)_ | Editors (`micro,edit,fresh,helix,nvim,ttt`; Helix launches as `hx`) |
| `SQUAREBOX_DC_TUIS` | _(none)_ | TUI tools (`lazygit,gh-dash,yazi,elio`) |
| `SQUAREBOX_DC_MULTIPLEXERS` | _(none)_ | Multiplexers (`tmux,zellij,herdr,rex`) |

To change tools later, run `sqrbx-setup` in the integrated terminal.

To connect to a running codespace from your own terminal, use `gh codespace ssh`.

## Uninstall and recovery

| Bash | PowerShell | Effect |
|------|------------|--------|
| `sqrbx-uninstall` | `sqrbx-uninstall` | Remove the container, its image tag, and shell integration |
| `--purge` | `-Purge` | Also delete your squarebox home and the install directory |
| `--yes` | `-Yes` | Skip the prompts |
| `--delete-workspace` | `-DeleteWorkspace` | Needed with `--purge --yes` if the default workspace has files in it |

**`--purge` deletes the default workspace**, because it is inside the install directory. It
lists the workspace and asks a second time if it isn't empty. A workspace anywhere else is
always kept.

An installation from before v1.1 needs `--adopt`, and purging its home volume also needs
`--force`.

If the `sqrbx` commands are missing, for example after a failed install, run the script for
the shell you installed from:

    ~/squarebox/uninstall.sh              # Linux, macOS, Git Bash
    ~/squarebox/uninstall.ps1             # PowerShell

Then start a new shell.

### Repairing file ownership on Linux

If your account's IDs changed since you installed, run the installer as your current user:

```bash
PUID="$(id -u)" PGID="$(id -g)" "$SQUAREBOX_DIR/install.sh"
```

Older releases could also change the owner of the files they mounted. To undo that, stop the
container and run this script. It works on installs last rebuilt before v1.3.0 and changes
only the paths squarebox mounts; don't point it at your home or install directory.

```bash
set -euo pipefail
case "${SQUAREBOX_DIR:-}" in /*) ;; *) exit 64 ;; esac
[ "$SQUAREBOX_DIR" != / ] && [ ! -L "$SQUAREBOX_DIR" ] || exit 64
state="$SQUAREBOX_DIR/.squarebox/install-state"
sudo test -f "$state" && sudo test ! -L "$state" || exit 1
state_value() {
  sudo awk -F= -v wanted="$1" '
    $1 == wanted { count++; value = substr($0, index($0, "=") + 1) }
    END { if (count != 1) exit 1; print value }
  ' "$state"
}
format=$(state_value FORMAT)
recorded_install=$(state_value INSTALL_DIR)
workspace=$(state_value WORKSPACE_DIR)
[ "$format" = 1 ] && [ "$recorded_install" = "$SQUAREBOX_DIR" ] || exit 64
case "$workspace" in /*) ;; *) exit 64 ;; esac
[ "$workspace" != / ] && sudo test -d "$workspace" \
  && sudo test ! -L "$workspace" || exit 64

git_identity="$SQUAREBOX_DIR/.squarebox/identity/git"
lazygit_config="$SQUAREBOX_DIR/.config/lazygit"
starship_config="$SQUAREBOX_DIR/.config/starship.toml"
sudo test -d "$git_identity" && sudo test ! -L "$git_identity" || exit 1
sudo test -d "$lazygit_config" && sudo test ! -L "$lazygit_config" || exit 1
sudo test -f "$starship_config" && sudo test ! -L "$starship_config" || exit 1

owner="$(id -u):$(id -g)"
sudo chown -R --preserve-root -- "$owner" "$git_identity" "$lazygit_config"
sudo chown --no-dereference -- "$owner" "$starship_config" "$workspace"
PUID="$(id -u)" PGID="$(id -g)" "$SQUAREBOX_DIR/install.sh"
```

## Verify a Release

Every Release since v1.1 has signed checksums, a `release.json` that names the exact source
commit and image digest, and a report of the tests that image passed. The image also has an
SBOM and build provenance.

You need `jq`, [Cosign](https://github.com/sigstore/cosign), and a GitHub CLI that has
`gh release verify`. Download the Release's assets into one directory, then check them:

```bash
(
  set -euo pipefail
  if command -v sha256sum >/dev/null; then
    sha256sum --check SHA256SUMS
  else
    shasum -a 256 --check SHA256SUMS
  fi
  version=$(jq -er .version release.json)
  gh release verify "$version" --repo SquareWaveSystems/squarebox
  workflow_identity="https://github.com/SquareWaveSystems/squarebox/.github/workflows/e2e.yml@refs/tags/$version"
  cosign verify-blob \
    --bundle SHA256SUMS.sigstore.json \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com \
    --certificate-identity "$workflow_identity" \
    SHA256SUMS
)
```

Then check the image that `release.json` names:

```bash
(
  set -euo pipefail
  image_ref=$(jq -er .image_ref release.json)
  version=$(jq -er .version release.json)
  workflow_identity="https://github.com/SquareWaveSystems/squarebox/.github/workflows/e2e.yml@refs/tags/$version"
  cosign verify \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com \
    --certificate-identity "$workflow_identity" \
    "$image_ref"
)
```
