# Squarebox release checks

Automated release assertions are defined in `scripts/e2e-required.tsv` and
reported from exact Evidence by `.github/workflows/e2e.yml`. That automated
Candidate workflow is the release gate. A per-platform manual qualification
matrix is not required.

Native PowerShell remains a separate adapter and does not claim `SSH_AUTH_SOCK` forwarding;
adapter boundaries are covered by automated/static checks.

- [ ] On rootless Podman (Fedora, enforcing SELinux), install with
  `SQUAREBOX_EGRESS=allowlist`; confirm `scripts/egress-test.sh <image> podman`
  passes and `sqrbx-egress status` reports a running proxy.
- [ ] On Windows, rebuild with `-Egress allowlist` and confirm an unlisted host is
  refused and `sqrbx-egress denied` lists it.
- [ ] On rootless Podman (Fedora, enforcing SELinux), confirm `auto` memory and
  CPU limits are applied when the cgroup controllers are delegated, and that
  install prints a note instead of failing when they are not.
- [ ] On Docker Desktop (macOS or Windows), confirm `auto` limits match the VM's
  resources and that `docker inspect` shows them on squarebox.

## Windows adapter migration

- [ ] Install with Git Bash under a custom path containing spaces and non-ASCII
  characters; migrate to PowerShell, rebuild, start, and uninstall natively.
- [ ] Install with PowerShell; migrate to Git Bash, rebuild, start, and uninstall
  there. Repeat both directions with Docker Desktop and Podman.
- [ ] Malformed, duplicate-field, foreign-owner, and unexpected-profile state
  fails without changing state or either profile.
- [ ] Migration changes no container/image identity or Workspace, Managed-home, or SSH
  content.

Record the Candidate version, source SHA, image digest, and result for any
optional follow-up run.

## Optional primary-Linux follow-up

- [ ] Fresh Bash installer: launch, interactive setup, exit, resume, rebuild, uninstall
- [ ] Existing v1.1 Managed home upgrade: no repeated prompts; Selections reconcile
- [ ] No SSH agent: rebuild mounts no `~/.ssh` and prints the opt-in note; `SQUAREBOX_MOUNT_SSH=1` mounts it read-only and persists through a plain rebuild
- [ ] Genuine host UID/GID other than 1000: default identity, Workspace, and managed files remain host-owned through rebuild and purge
- [ ] Unprivileged Linux PUID/PGID mismatch fails before checkout, config, Install-state, or runtime mutation; a stale recorded identity can be adopted to the current account
- [ ] Root-run rootful Docker/Podman PUID/PGID override starts with lifecycle-managed read-only files mounted beneath `/home/dev`
- [ ] Custom install path, Workspace, and Managed-home volume survive rebuild and purge correctly
- [ ] Purge refuses an unrelated directory/container/image/volume with a colliding name
- [ ] Docker daemon unavailable during uninstall produces a clear nonzero partial-cleanup result
- [ ] Rex: select `rex`, answer yes to Tailscale, complete the sign-in from `rex server status`, attach from the Rex Mac app over the tailnet, rebuild, and confirm it reattaches without signing in again; delete `~/.squarebox-rex-tailscale`, restart squarebox, and confirm the device is unreachable
- [ ] Rex device name: write a name to the first line of `~/.squarebox-rex-tailscale`, restart squarebox, and confirm the tailnet device takes that name and keeps it across a second restart
- [ ] Rex machine identity: with Rex serving over Tailscale, replace the container (image update or `--force-recreate`) and confirm `rex server status` shows Tailscale running without a new sign-in and `~/.local/state/rex/machines/` gained no new directory

## Candidate promotion

- [ ] Verify the version file, MOTD, Git source ref, and `release.json` agree
- [ ] Confirm the active release-tag ruleset rejects update/deletion of the `v*` tag and that its peeled remote commit still equals the Candidate source SHA
- [ ] Download the non-discoverable draft assets with authenticated `gh release download` and verify their hashes and Cosign identity signature
- [ ] Run the automated Candidate suite and confirm all required Evidence passes
- [ ] Confirm stable installers cannot discover the Release until all gates pass
- [ ] Record the qualification evidence and explicit promote/no-promote decision in the release tracker
- [ ] Approve the waiting `stable-release` environment deployment to publish the tested Candidate without rebuilding different image bytes
- [ ] After publication, run `gh release verify <tag>` and confirm GitHub reports a valid immutable-Release attestation
- [ ] Confirm GitHub Release and GHCR `latest` identify the greatest published stable version
- [ ] Rerun an older stable workflow (or its equivalent dry-run check) and confirm neither `latest` pointer can rewind
