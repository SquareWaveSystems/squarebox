# Usage reference

[Back to README](../README.md) · [Security](../SECURITY.md)

- [Installing Docker](#installing-docker)
- [Advanced installation](#advanced-installation)
- [Windows installation](#windows-installation)
- [Server deployment](#server-deployment)
- [Shell configuration](#shell-configuration)
- [Editor configuration](#editor-configuration)
- [SDK configuration](#sdk-configuration)
- [Help and reconfiguration](#help-and-reconfiguration)
- [Aliases](#aliases)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Updates and rebuilds](#updates-and-rebuilds)
- [Dev Containers and Codespaces](#dev-containers-and-codespaces)
- [Uninstall and recovery](#uninstall-and-recovery)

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

Stable resolves the latest published GitHub Release and pulls the immutable
image digest recorded in its `release.json`. Raw Git tags are not installable
stable releases. An explicit `SQUAREBOX_TAG=v…` resolves that published Release
and its matching source revision. Edge builds the latest commit on `main`. To
build a published Release from source instead of pulling, pass `--build`.

Install edge from Bash:

```bash
curl -fsSL https://github.com/SquareWaveSystems/squarebox/releases/latest/download/install.sh | bash -s -- --edge
```

If the install fails or you want to see the full build/pull and git output,
re-run with `--verbose`.

Flags: `--build` (build from source), `--edge` (latest `main`), `--adopt`
(one-time migration of a legacy installation), and `--verbose`.

| Variable | Default | Purpose |
|----------|---------|---------|
| `SQUAREBOX_DIR` | `~/squarebox` | Install location (repo + workspace). Point at durable storage on hosts where `$HOME` is volatile — e.g. Unraid `/mnt/user/appdata/squarebox`. |
| `SQUAREBOX_WORKSPACE` | `$SQUAREBOX_DIR/workspace` | Host path mounted as `/workspace`. Must be a dedicated project directory: the installer refuses one that contains your home or the install directory, or sits in a hidden home directory, `~/bin`, `~/Library`, or a system directory (including `/opt` and the macOS `/Library`, `/System`, and `/Applications`). See [Running unattended AI agents](../SECURITY.md#running-unattended-ai-agents). |
| `SQUAREBOX_TAG` | latest published stable | Published Release to install (for example `v1.2.1`). Tags use `vMAJOR.MINOR.PATCH[-prerelease]`; build metadata is not published. |
| `SQUAREBOX_IMAGE` | value from `release.json` | Optional image-repository override for development/testing. |
| `SQUAREBOX_BUILD` | `0` | `1` is equivalent to `--build`. |
| `PUID` / `PGID` | invoking Linux user | Host uid/gid that should own bind-mounted files. Unprivileged Linux installs must match the invoking account. Root-run rootful runtimes, including Docker or Podman on NAS and Unraid, may override these (typically `99` / `100`); rootless Podman also requires the invoking host identity. |
| `SQUAREBOX_RUNTIME` | auto | Force `docker` or `podman`. |
| `SQUAREBOX_HOME_VOLUME` | `squarebox-home` | Name of the named volume backing `/home/dev`. |
| `SQUAREBOX_EDGE` | `0` | `1` is equivalent to `--edge`. |
| `SQUAREBOX_FORWARD_SSH_AGENT` | `0` | `1` forwards your running SSH agent (Bash/POSIX and Git Bash only), with read-only `~/.ssh/config` and `known_hosts`. Every container process, including AI agents, can then sign with your loaded keys; prefer keys added with `ssh-add -c`. Recorded for rebuilds; set `0` to turn it back off. |
| `SQUAREBOX_MOUNT_SSH` | `0` | `1` mounts your host `~/.ssh` directory, **private keys included**, read-only into squarebox when no SSH agent is forwarded. Recorded for rebuilds; set `0` to turn it back off. See [SSH access](../SECURITY.md#ssh-access). |
| `SQUAREBOX_MEMORY_LIMIT` | `auto` | Container memory limit, such as `8g` or `4096m`. `auto` uses three quarters of the runtime's memory; `0` removes the limit. Recorded for rebuilds (PowerShell: `-MemoryLimit`). |
| `SQUAREBOX_CPU_LIMIT` | `auto` | Container CPU limit, such as `4` or `2.5`. `auto` leaves one CPU for the host; `0` removes the limit. Recorded for rebuilds (PowerShell: `-CpuLimit`). |
| `SQUAREBOX_EGRESS` | `open` | `allowlist` limits outbound traffic to listed hosts; `audit` allows everything but logs what `allowlist` would refuse. Recorded for rebuilds (PowerShell: `-Egress`). See [Filtering egress](#filtering-egress). |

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

Each successful v1.1-or-newer install records its effective lifecycle settings at
`<SQUAREBOX_DIR>/.squarebox/install-state` (mode 0600 on POSIX; inherited
current-user install-directory ACL on native Windows). Rebuild and uninstall
parse this file as data; they do not reconstruct defaults or source it as shell
code. Release pulls record an immutable image digest; source/edge builds record
their local image ID/reference. Existing pre-v1.1 checkouts require a one-time
reviewed `--adopt`/`-Adopt`.

## Windows installation

Windows users can install directly from PowerShell - no Git Bash required.
This handles Release resolution, pull/build, container creation, and PowerShell functions
(`sqrbx`, `squarebox`, etc.) natively:

    irm https://github.com/SquareWaveSystems/squarebox/releases/latest/download/install.ps1 | iex

Once installed, you can re-run or pass flags from the local copy:

    .\install.ps1              # re-install / update
    .\install.ps1 -Edge        # latest main instead of latest release
    .\install.ps1 -Build       # build the resolved source locally
    .\install.ps1 -Adopt       # migrate a legacy pre-v1.1 installation
    .\install.ps1 -MountSsh    # opt in to mounting %USERPROFILE%\.ssh read-only

> **Note:** `irm ... | iex` does not support flags - PowerShell interprets them
> as arguments to `Invoke-Expression`, not the script. Use the local
> `.\install.ps1` form for `-Edge`, `-Build`, `-Adopt`, or `-MountSsh`.
> PowerShell streams runtime and Git failures directly by default.

> **Windows adapter boundary:** Keep install, rebuild, and uninstall on the
> adapter that created the Install identity. Native PowerShell and Git Bash
> use the same Install identity field names, but their native path and
> shell-profile values are not interchangeable;
> cross-adapter state consumption is rejected.
> Native PowerShell does not forward `SSH_AUTH_SOCK` and mounts
> `%USERPROFILE%\.ssh` read-only only when you opt in with `-MountSsh` or
> `SQUAREBOX_MOUNT_SSH=1`. The separate Git Bash adapter supports opt-in SSH
> agent-socket forwarding (`SQUAREBOX_FORWARD_SSH_AGENT=1`) with its Bash
> lifecycle.
> Use `./scripts/migrate-windows-adapter.ps1 -Target PowerShell` or
> `-Target GitBash` from PowerShell 7 for an explicit cross-adapter migration.
> Normal installers and uninstallers continue to reject foreign adapter state.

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

> **Unraid note:** the host's `/root` is tmpfs and wiped on reboot, so a raw
> `curl | bash` install there won't persist. Either use compose (above) with the
> workspace path under `/mnt/user/appdata`, or run the installer with
> `SQUAREBOX_DIR` and `SQUAREBOX_WORKSPACE` pointed at appdata.

### Agent profile

`agent.env.example` defines a second Compose container for unattended agents. It has
its own name, Workspace, and Managed home, and filters egress. Because the home
starts empty, an agent there can't use your everyday GitHub or assistant logins:

    cp agent.env.example agent.env      # set SQUAREBOX_WORKSPACE to one project
    docker compose --env-file agent.env up -d
    docker compose --env-file agent.env exec -u dev squarebox bash

Inside, run `sqrbx-setup`, then sign in with credentials made for this container:
see [Scoped credentials for unattended agents](../SECURITY.md#scoped-credentials-for-unattended-agents).

It runs beside an installer-managed squarebox. `docker compose --env-file agent.env
down -v` removes it, its home, and every login in it.

## Filtering egress

With `SQUAREBOX_EGRESS=allowlist`, squarebox can only reach listed hosts, through a
proxy container that it can't configure. Start with `audit`, which refuses only
[addresses that are never allowed](../SECURITY.md#filtering-egress) and logs the rest:

    SQUAREBOX_EGRESS=audit sqrbx-rebuild
    # ...work normally for a while...
    sqrbx-egress denied                       # what allowlist would refuse
    SQUAREBOX_EGRESS=allowlist sqrbx-rebuild

The mode is recorded, so later rebuilds keep it. `SQUAREBOX_EGRESS=open` turns it off.
In PowerShell, use `sqrbx-rebuild -Egress audit`.

Run these on the host:

| Command | Purpose |
|---------|---------|
| `sqrbx-egress status` | Show the mode and check the proxy |
| `sqrbx-egress denied` | Count refused (or would-be refused) hosts |
| `sqrbx-egress log [-f]` | Show every decision |
| `sqrbx-egress reload` | Apply changes to your allowlist |

[`egress/default-allowlist`](../egress/default-allowlist) ships in the image and covers
squarebox's own setup and updates, common package registries, and the supported
assistants. Add your own hosts to `~/squarebox/.squarebox/egress-allowlist`, one per
line, then run `sqrbx-egress reload`:

    registry.example.com          # ports 80 and 443
    *.internal.example.com        # subdomains, not internal.example.com itself
    git.example.com:8443          # one specific port

A typing mistake in that file stops the proxy and leaves squarebox offline, rather
than applying part of the list.

Know before you turn it on:

- Only HTTP and HTTPS work, through the proxy variables that squarebox sets. Git over
  SSH does not; use HTTPS remotes. Neither does Rex over Tailscale.
- Programs that ignore proxy variables fail to connect. They do not bypass the filter.
- Containers can't reach a server on your host unless you list a hostname for it.
- Docker 28 or newer also blocks host services that listen on all interfaces. With
  older Docker or Podman, install warns that those stay reachable.

With Compose, add `-f docker-compose.egress.yml` (needs Docker 28), set
`SQUAREBOX_EGRESS` and `SQUAREBOX_EGRESS_ALLOWLIST` in `.env`, and restart the `egress`
service after editing the list. Dev Containers and Codespaces do not support this.

## Shell configuration

By default, squarebox uses Bash. During first-run setup you can opt in to
**Zsh**, **Fish**, or **PowerShell** instead.

Personal Bash customizations belong in `~/.bashrc.local`. `~/.bashrc` is
image-managed and re-seeded on every start, so edits to it are lost; the
`.local` file lives in the Managed home, is never refreshed, and is sourced
last, so its aliases, functions, and exports override Squarebox's defaults.
It applies to Bash only; Zsh, Fish, and PowerShell users customize their own
shell's files.

**Zsh** installs:

| Name | Description |
|------|-------------|
| [zsh](https://www.zsh.org) | Z shell (via apt) |
| [Oh My Zsh](https://ohmyz.sh) | Community framework for managing zsh config |
| [zsh-autosuggestions](https://github.com/zsh-users/zsh-autosuggestions) | Fish-like history-based suggestions |
| [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting) | Inline command syntax highlighting |

The generated `~/.zshrc` mirrors the default bashrc — same aliases, starship
prompt, zoxide, and AI/editor/SDK sourcing — layered on top of Oh My Zsh.

**Fish** installs [fish](https://fishshell.com) (via apt), which ships with
autosuggestions and syntax highlighting built in. The generated
`~/.config/fish/config.fish` mirrors the default bashrc in fish-native syntax;
AI/editor/TUI/SDK selections are translated from their bash files into
`~/.config/fish/conf.d/squarebox-selections.fish` at setup time.

**PowerShell** installs PowerShell 7 (`pwsh`) from Microsoft's official
[GitHub release](https://github.com/PowerShell/PowerShell/releases) `.deb`
(asset SHA-256 verified against the release metadata before install). The
generated `~/.config/powershell/profile.ps1` mirrors the default bashrc in
PowerShell-native syntax — starship, zoxide, and mise activate, plus the
standard aliases as functions (PowerShell `Set-Alias` cannot attach
arguments); AI/editor/TUI selections are translated from their bash files into
`~/.config/powershell/squarebox-selections.ps1` at setup time.

> The marker file `~/.squarebox-use-zsh`,
> `~/.squarebox-use-fish`, or `~/.squarebox-use-pwsh` causes `~/.bashrc` to
> `exec` the chosen shell on every interactive login, so the next shell start
> picks up the new shell. Set `SQUAREBOX_NO_ZSH=1`, `SQUAREBOX_NO_FISH=1`, or
> `SQUAREBOX_NO_PWSH=1` to force bash for a single session, or re-run
> `sqrbx-setup shell` to switch back permanently. Tooling is primarily tested
> against bash, so a few edge cases may need polish — please file an issue if
> you hit one. SDK shims are wired into all four shells via
> `mise activate {bash,zsh,fish,pwsh}`.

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
[SECURITY.md](../SECURITY.md#download-trust-by-tool-tier)).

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

### Quick update (from inside the container)

    sqrbx-update

Checks installed registered tools against upstream releases. A dry run never
installs absent optional tools; `--apply` updates the installed set only. Naming
an absent tool explicitly is an install request. Failures are aggregated,
reported with preserved logs, and return nonzero. Managed-home tools can advance
in place. Image-tier tools advance only through a newer Squarebox Candidate and
container rebuild unless the current Candidate already authorizes the exact release
asset; an unvetted upstream release is reported but never advertised as applyable.
Broken version probes and incomplete Yazi, Helix, or Neovim output sets are
reported as repairs; a failed post-install verification restores prior managed
outputs.

    sqrbx-update              # show available updates (dry run)
    sqrbx-update --apply      # update all installed registered tools
    sqrbx-update lazygit      # update, or explicitly install, one tool
    sqrbx-update --list       # list all tools and current versions

Setup and `sqrbx-update` read GitHub release metadata through the GitHub API,
which allows only 60 unauthenticated requests per hour per IP address. On a
shared NAT or CI runner, authenticate those requests to avoid HTTP 403 rate
limits: export `GH_TOKEN` (or `GITHUB_TOKEN`), or run `gh auth login` inside
squarebox. The token is optional, is sent only to the GitHub API, and a rejected
token falls back to unauthenticated requests.

### Full rebuild (from the host)

    sqrbx-rebuild

Resolves the requested published Release, pulls its immutable image digest, and
replaces squarebox. Installations created with `--build` retain that choice and
build the matching source instead.
Your code in ~/squarebox/workspace is safe since it lives on the host. Most
in-container state (shell history, GitHub auth, SDK toolchains) survives
because /home/dev is backed by the `squarebox-home` named Docker volume.
Manually installed apt packages are still lost, since the image is rebuilt.

#### What survives a rebuild

| Survives | Reconciled or lost |
|----------|--------------------|
| Workspace code on the host | Selected tmux/Zsh/Fish packages are reconciled into the new container |
| Managed home: history, auth, assistant data, mise toolchains | Manually installed, unselected APT packages are lost |
| Selection state in `/workspace/.squarebox` | Image-tier binaries are replaced by the Candidate digest |
| Host SSH access (the recorded `SQUAREBOX_FORWARD_SSH_AGENT` or `SQUAREBOX_MOUNT_SSH` opt-in) | Image-managed dotfiles are safely refreshed |

Use `sqrbx-uninstall --purge` to wipe recorded state. Do not remove a volume by
name alone; lifecycle commands verify the Install identity and ownership
labels before deleting a Managed resource.

> **Tip:** Use `sqrbx-update` from inside the container for Managed-home tools.
> Use `sqrbx-rebuild` for image-tier binaries, new APT packages, base-tool
> changes, or any upstream release the current Candidate cannot authorize.

## Dev Containers and Codespaces

Open this repo in VS Code with the
[Dev Containers extension](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers),
or launch it in [GitHub Codespaces](https://github.com/features/codespaces).
The included `.devcontainer/devcontainer.json` builds the full **squarebox** image
automatically and mounts the cloned repository at `/workspace`, matching setup
and Selection state. A per-container named volume, derived from the stable
Dev Container identity, mounts at `/home/dev` so authentication, history, and
mise toolchains survive container rebuilds without being shared across
unrelated workspaces.

The interactive first-run wizard can't run in devcontainer mode (no TTY at
create time), so a default toolset — **Claude Code + Node.js** — is installed
non-interactively by `postCreateCommand`. Override the defaults with these
container environment variables (set to an empty string to opt out of a tier):

| Variable | Default | Selects |
|----------|---------|---------|
| `SQUAREBOX_DC_AI` | `claude` | AI assistants (`claude,copilot,gemini,codex,opencode,pi,omp`) |
| `SQUAREBOX_DC_SDKS` | `node` | SDKs (`node,python,go,dotnet,rust`) |
| `SQUAREBOX_DC_EDITORS` | _(none)_ | Editors (`micro,edit,fresh,helix,nvim,ttt`; Helix launches as `hx`) |
| `SQUAREBOX_DC_TUIS` | _(none)_ | TUI tools (`lazygit,gh-dash,yazi,elio`) |
| `SQUAREBOX_DC_MULTIPLEXERS` | _(none)_ | Multiplexers (`tmux,zellij,herdr,rex`) |

To add or change tools after the fact, run `sqrbx-setup` from the integrated
terminal.

You can also attach to a running codespace directly from your local terminal
using `gh codespace ssh`. The official Dev Containers SSH server Feature is
version- and digest-locked for this path. It is added only to the derived Dev
Container image, not the published Squarebox Candidate, and remote-forwarded
ports remain bound to loopback by default.

## Uninstall and recovery

sqrbx-uninstall

Removes the recorded container, any egress proxy and networks, the owned image reference, and shell integration but **keeps**
the install directory/Workspace and Managed-home volume
(shell history, gh auth, mise toolchains) so your code and per-user state are
safe by default. Pass `--purge` to remove the Managed home and recorded install
directory. The default Workspace nested inside that directory is removed with
it; a custom external Workspace is always preserved:

    sqrbx-uninstall --purge

The confirmation summary lists a non-empty nested Workspace, with its item count,
as something that will be deleted, and a second confirmation is required.
Pass `-y` (or `-Yes` on PowerShell) to skip prompts for scripting. Unattended
purge refuses, before removing anything, to delete a non-empty nested
Workspace unless you also pass `--delete-workspace` (`-DeleteWorkspace` on
PowerShell):

    sqrbx-uninstall --purge --yes --delete-workspace

An empty Workspace or an external Workspace needs no extra flag.
Idempotent for a valid Install identity. Legacy resources require `--adopt`;
purging an adopted, unlabeled volume additionally requires `--force`.

**Windows (PowerShell 7.2+):**

    sqrbx-uninstall                # keep ~/squarebox
    sqrbx-uninstall -Purge         # also remove ~/squarebox
    sqrbx-uninstall -Yes           # skip confirmations
    sqrbx-uninstall -Purge -Yes -DeleteWorkspace  # also delete a non-empty nested Workspace

**Broken-state recovery** (e.g. shell functions are missing, or after partial
install): run the script matching the adapter that created the Install identity
directly from the install directory. PowerShell and Git Bash lifecycle state is
not cross-consumed:

    ~/squarebox/uninstall.sh              # Linux / macOS / Git Bash
    ~/squarebox/uninstall.ps1             # Windows PowerShell

Start a new shell afterwards (or `exec bash` / `exec zsh`) so the `sqrbx` and
`squarebox` functions are dropped from the current session.
