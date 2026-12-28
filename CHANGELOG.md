# Changelog

## Unreleased (v1.4 candidate)

### Added

- Opt-in egress filtering: `SQUAREBOX_EGRESS=allowlist` (PowerShell: `-Egress`)
  limits squarebox to listed hosts through a proxy it can't configure, and `audit`
  logs what would be refused. The new host command `sqrbx-egress` shows and reloads the
  policy, and `docker-compose.egress.yml` does the same for Compose. The default stays
  `open`. The Install identity is now `FORMAT=4`; older records still load (ADR 0013).
- `agent.env.example`: a separate Compose container for unattended agents, with its own
  empty Managed home and filtered egress, so agents don't share your everyday logins.
- Experimental Docker Sandboxes (`sbx`) kit in `contrib/sbx`. It builds, but has not
  been started under `sbx`.
- `rex` multiplexer choice: a Rex server for the Rex Mac/iOS apps. It is
  installed from Superlogical's signed APT repository through a private APT
  configuration with a pinned signing-key fingerprint, and the vendor
  repository is never added to squarebox's system sources. The package is held so
  `apt upgrade` cannot swap in the archive's unrelated `rex`, and a vendor
  outage never stops a container from starting. It is started with squarebox and is
  socket-only unless you opt in to serving it over Tailscale (ADR 0012).
- Rex tailnet device name: the first line of `~/.squarebox-rex-tailscale`, if
  any, is passed as `--tailscale-hostname` at every container start, so a container can
  join the tailnet under a name that says where it runs instead of reverting
  to `rex` (which Tailscale then suffixes as `rex-1`, `rex-2` when there are
  several). Re-running setup no longer empties the marker.
- `ttt` editor choice: TTT (Terminal Text Tool), an optional terminal editor
  offered in setup and through `SQUAREBOX_EDITORS`.
- `~/.bashrc.local` hook: the image-managed bashrc sources it last, so
  personal Bash aliases, functions, and exports survive dotfile refreshes and
  container replacement.

### Changed

- Docs and installer messages no longer call the environment "the Box": they
  say squarebox for the whole environment and container for the replaceable
  runtime container (container replacement, container-tier packages).
- **Security:** SSH agent forwarding is now opt-in
  (`SQUAREBOX_FORWARD_SSH_AGENT=1`), so unattended AI agents cannot sign with
  your loaded keys by default. The choice is recorded in a new `FORMAT=3`
  Install identity; `FORMAT=1` and `FORMAT=2` state load with forwarding off
  (ADR 0011). On Bash and Git Bash an older `MOUNT_SSH=1`, which applied only
  without an agent, is turned off with a note until confirmed again.
- **Security:** the lifecycle adapters bound container memory and CPU
  (`SQUAREBOX_MEMORY_LIMIT`, `SQUAREBOX_CPU_LIMIT`, default `auto`), and
  Compose defaults to an 8 GB memory limit. `auto` skips a limit the runtime
  cannot apply.
- `install.ps1` requires PowerShell 7.2 or newer.
- **Security:** both installers refuse a Workspace that contains your home or
  the install directory, sits in a hidden home or system directory (including
  Windows, Program Files and ProgramData), or (on Windows) overlaps AppData or
  your PowerShell profile directory, after resolving symlinks and ignoring case
  on Windows and macOS. These would let container processes change files the host
  executes.
- SECURITY.md documents running unattended AI agents: host-side Git hooks in
  the Workspace, scoped credentials, and server deployment.

### Fixed

- Rex stays signed in to Tailscale across container replacement. The image's empty
  `/etc/machine-id` was filled with a random ID at every reconcile, so Rex
  treated each new container as a new machine and started a signed-out node. The
  entrypoint now keeps one machine ID per Managed home
  (`~/.squarebox-machine-id`) and restores it before reconciliation. The first
  start after upgrading saves the current ID, so an install that already needed to
  sign in again does so once more. Rootless Podman can't write
  `/etc/machine-id` and is unchanged.
- Copilot, Gemini, Codex, and Pi keep working when the active Node.js version
  changes. They are now installed as mise `npm:` tools in their own prefix instead
  of under one Node.js version, and setup no longer counts a leftover mise shim as
  an installed assistant. An older global npm copy is removed only after the new
  install succeeds.

## v1.3.0 — 2026-10-01

### Added

- Explicit, transactional conversion between native PowerShell and Git Bash
  lifecycle adapters without changing squarebox, image, Workspace, or Managed home.
- Recoverable container replacement: handled late failures restore the prior runnable
  container and its recorded Install identity.
- A mechanically verified, shared Install identity schema contract for the Bash
  and PowerShell adapters.
- Trust-explicit `*-yolo` aliases for installed AI assistants.
- Setup offers PowerShell 7 (`pwsh`) as an alternative default shell, installed
  from Microsoft's GitHub release `.deb` after its release-asset SHA-256 is
  verified. A managed `~/.config/powershell/profile.ps1` mirrors the bashrc
  (starship, zoxide, mise, aliases) and a `~/.squarebox-use-pwsh` marker hands
  interactive logins off to pwsh, matching the existing Zsh/Fish flow.
- Optional GitHub API authentication for setup and `sqrbx-update` via
  `GH_TOKEN`, `GITHUB_TOKEN`, or an existing `gh` login, avoiding the
  unauthenticated 60 requests/hour limit. The token is sent only to the API
  host, never on curl's command line, and a rejected token falls back to
  unauthenticated requests.

### Changed

- Herdr uses terminal-safe direct shortcuts while retaining `F12` as a
  compatibility prefix.
- The selected default shell is exported consistently to child processes.
- Lifecycle adapters and Compose bound squarebox to 4096 PIDs
  (`--pids-limit=4096` / `pids_limit`), so a runaway container process cannot
  exhaust the host process table.
- **Security:** the host `~/.ssh` directory (private keys) is no longer mounted
  into squarebox by default; SSH agent forwarding is unchanged. Opt in with
  `SQUAREBOX_MOUNT_SSH=1` (or `-MountSsh` on PowerShell). The choice is
  recorded in a new `FORMAT=2` Install identity; `FORMAT=1` state loads as
  opted out. Releases before v1.3 cannot read `FORMAT=2` state (ADR 0010).
- **Security:** the image build verifies the GitHub CLI and Eza APT signing
  keys against pinned primary-key fingerprints and fetches the Eza key from an
  immutable commit; a mismatch fails the build.
- The Dev Container applies the installers' `--cap-drop=ALL` capability set and
  `--pids-limit=4096`, adding only `SYS_CHROOT` for the SSH server Feature.
- `--purge --yes` (`-Purge -Yes`) refuses to delete a non-empty Workspace inside
  the install directory unless `--delete-workspace` (`-DeleteWorkspace`) is
  passed, and the confirmation summary lists that Workspace.
- difftastic is pinned to 0.71.0, whose release assets now carry the version
  in their names; the registry artifact pattern follows that change.
- Image-tier tools refreshed: yq 4.54.1, glow 3.0.0, just 1.58.0, and mise
  2026.9.18 (checksums from GitHub's release-asset digests).

### Removed

- The unshipped `sqrbx-learn` and `sqrbx-agent-tool-log` scripts.

See the [v1.3 migration guide](docs/releases/v1.3.0.md).

## v1.2.3 — 2026-08-05

- Suppressed Squarebox's MOTD inside Herdr-managed panes.

## v1.2.2 — 2026-08-05

- Fixed Rust SDK detection so an installed toolchain is not repeatedly
  reconciled as missing.

## v1.2.1 — 2026-07-31

v1.2.0 was built as a draft Candidate but was never published after final
qualification found a Dev Container persistence defect. v1.2.1 is the first
stable v1.2 release and includes that fix.

### Added

- `bubblewrap` in the base image so the OpenAI Codex CLI uses the system
  `bwrap` for its Linux sandbox instead of warning and falling back to its
  bundled helper.
- Herdr is available as a selectable agent multiplexer, installed from its
  verified GitHub release asset into the Managed home.
- Fresh managed Zellij configuration offers Ctrl+B as an alternate leader and
  a prefix-mode help popup without shadowing scroll/search page-up.
- Oh My Pi (`omp`) is available as a selectable coding harness, installed and
  managed through mise in the persistent Managed home.
- `elio` as a selectable TUI file manager alongside Yazi, installed from its
  verified GitHub release asset into the Managed home.

### Fixed

- New managed Zellij configuration detaches sessions when a client disappears;
  exact unmodified legacy defaults migrate without overwriting user-edited or
  symlinked configuration.
- Dev Containers mount `/home/dev` from an isolated, rebuild-stable named
  volume so authentication, history, and mise toolchains survive Box
  replacement.
- Dev Container and Codespaces post-create defaults now support terminal
  multiplexers alongside assistants, SDKs, editors, and TUIs.
- Codespaces created from the custom Squarebox image include a digest-locked
  SSH server Feature, so `gh codespace ssh` can attach as documented.
- Codespaces reconcile their post-create default Selections without opening
  interactive pickers when the orchestrator assigns a pseudo-TTY.
- Docker Boxes can remap `dev` to a non-default PUID/PGID even with read-only
  managed files beneath the Managed home. Native unprivileged Linux lifecycle
  installs now require those IDs to match the invoking account; intentional
  NAS/Unraid remapping remains available to root-run rootful runtimes.

### Changed

- Image-tier pins and their reviewed amd64/arm64 checksums were refreshed for
  xh 0.26.2, just 1.57.0, and mise 2026.7.18.
- Stable and prerelease publication use reusable protected and automated
  environments while preserving the same immutable-Candidate promotion model.

### Migration notes

See [`docs/releases/v1.2.1.md`](docs/releases/v1.2.1.md).

## v1.1.0 — 2026-07-16

### Added

- Re-runnable setup sections through `sqrbx-setup`.
- Bash, experimental Zsh, and experimental Fish selection.
- tmux and Zellij selection with aligned keybindings.
- SSH client availability in the base image.
- Pi assistant option.
- Version display in the MOTD and image metadata.
- Durable Install identity for safe rebuild and uninstall behavior.
- Assertion-backed release Evidence, SBOM/provenance, vulnerability scanning,
  a digest-bound published Evidence manifest, release-asset hashes, and
  image/asset signing.
- Cross-platform lifecycle and UAT tracking through durable GitHub issue briefs.

### Changed

- Published Releases bind one source revision to one immutable
  multi-architecture image digest in `release.json`.
- Stable installation discovers published Releases instead of raw Git tags.
- Release promotion reuses the tested Candidate digest rather than rebuilding.
- Saved tool Selections are reconciled with actual Box state after replacement.
- Direct artifact installation now fails closed and preserves the original
  error through cleanup; Managed-home releases use exact GitHub asset digests
  and serialized, rollback-capable destination transactions.
- Bulk `sqrbx-update --apply` updates installed tools only; an explicitly named
  absent tool is treated as an install request.
- Git identity is isolated in Squarebox-managed configuration instead of
  mounting and changing the host's real Git config.
- Dev Containers use `/workspace`, matching setup and Selection state.
- The selected default editor persists independently and survives Box
  reconciliation; LazyVim and Zsh sources resolve immutable commits.
- Rootless Podman maps the invoking host user to the Box's `dev` identity
  without relabeling host files.
- Release publication is serialized across tags, scans both architectures,
  and prevents historical reruns from rewinding `latest`.
- GitHub Copilot uses the supported `@github/copilot` package and `copilot`
  command.

### Fixed

- Runtime APT under a read-only timezone mount.
- Box-tier tmux/Zsh/Fish loss after container replacement.
- Updater parsing, false-success, deleted-log, duplicate-request, and absent-tool behavior.
- Custom install rebuild/purge state and fixed-name resource deletion.
- Non-1000 UID/GID defaults and rootless Podman ownership/SELinux options.
- Compose Managed-home volume identity.
- Dev Container state disappearing outside the cloned Workspace.
- Dotfile refresh following user-controlled symlinks as root.
- Setup cancellation erasing prior Selections and aliases targeting failed installs.
- First-install and purge authority races, unsafe shell-profile rewrites, and
  drift between the adapter-native Git Bash and PowerShell lifecycle validators.
- Multi-output updater races, destination-type confusion, incomplete observed
  state, and image-tier updates advertised without Candidate-authorized bytes.
- Fish derived aliases becoming stale after section-only setup reruns.
- CI reports claiming behavior that was not executed.
- Release-candidate failures caused by a Compose UID-remap startup race,
  cross-UID Evidence file permissions, LazyGit's lowercase Linux asset name,
  Gum release binaries built with a vulnerable Go standard library, and raw
  lifecycle assertions racing synchronous Box-tier reconciliation; release
  preparation now isolates multi-platform pulls in Docker's local image store.

### Removed

- Paseo assistant installation and Selection support before stable publication.
- Disabled learn-mode commands and command-logging hook from the default image.

### Migration notes

See [`docs/releases/v1.1.0.md`](docs/releases/v1.1.0.md).

## v1.0.0

Initial stable Squarebox release with Docker/Podman installation, a persistent
Managed home, Compose support, modern CLI tools, first-run setup, and host
Workspace mounting.
