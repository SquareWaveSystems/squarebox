# Artifact trust and container internals

Reference for maintainers and auditors. Users should start with
[SECURITY.md](../SECURITY.md). For the release process, see
[CONTRIBUTING.md](../CONTRIBUTING.md#release-changes) and
[ADR 0002](adr/0002-publish-immutable-release-identities.md).

## Where tools come from

| Tool tier | Source | How it is verified | Version |
| --- | --- | --- | --- |
| Image: binaries | Official GitHub Releases | Pinned SHA-256, checked against GitHub's asset digest when pins are refreshed | Pinned in the Candidate |
| Image: APT packages | Ubuntu archive; GitHub CLI and Eza repositories during the build only | APT signatures; vendor signing keys pinned by full fingerprint | Repository version |
| Container: packages | Ubuntu archive | APT signatures | Reconciled when selected |
| Managed home: GitHub tools | Official GitHub Releases | Exact tag and asset name; GitHub's SHA-256 asset digest | Latest or a named release |
| Managed home: Rex | Superlogical's APT repository, through a private APT configuration ([ADR 0012](adr/0012-rex-server-from-a-private-signed-apt-source.md)) | APT signature and package hash; signing key pinned by full fingerprint | Current `stable` on setup or update |
| Managed home: Git sources (LazyVim, Oh My Zsh, Zsh plugins) | Official GitHub repositories | Default branch resolved to a commit SHA, then that exact commit fetched and checked | Resolved only during setup or reconcile |
| Managed home: npm assistants | npm registry | npm integrity metadata | On setup or update |
| Managed home: Claude Code | Anthropic's HTTPS installer | HTTPS and the installer's exit status | On setup or update |
| Managed home: SDKs and Oh My Pi | mise backends | mise's policy | Latest unless configured |

Verification fails closed: a missing, duplicate, malformed, or mismatched digest stops
the install before anything is replaced. See
[ADR 0001](adr/0001-fail-closed-artifact-installation.md).

Squarebox does not control the integrity or rollback of npm, Anthropic's installer, mise,
APT, or `dpkg`. A failed `dpkg` run may already have changed the package database.

## Installing and updating artifacts

`scripts/lib/tools.yaml` records each artifact's verification policy, and
`scripts/lib/tool-lib.sh` applies it.

- **Archives** with escaping links, special files, or ambiguous executables are rejected.
- **Tools with several outputs** (Yazi, Helix, Neovim) are staged in full before the
  first is replaced, and a failure restores all of them. Installs take turns on one lock.
  This is rollback, not crash safety: a kill or power loss can leave a partial result.
- **`sqrbx-update`** keeps backups until it has checked the reported version and every
  companion file. A broken version check is reported as a repair, not as up to date.
- **Image binaries** update in place only when GitHub's digest for the new release equals
  the Candidate's own checksum. Otherwise `sqrbx-update` asks for a rebuild.
- **GitHub API requests** use a token if there is one (`GH_TOKEN`, `GITHUB_TOKEN`, then
  `gh auth token`), only to raise the rate limit. It goes only to the configured API
  host, never to downloads or redirects, and is not logged, cached, or put on a command
  line. If GitHub rejects it, the run continues without one.

## Rotating a pinned signing key

The pins are `GH_CLI_KEY_FINGERPRINTS` and `EZA_KEY_FINGERPRINTS` in the `Dockerfile`, and
`SB_REX_KEY_FINGERPRINTS` in `scripts/lib/tool-lib.sh`. Each downloaded keyring must hold exactly the
pinned set of primary keys; subkeys are not compared.

1. Get the new key and run `gpg --show-keys --with-colons` on it.
2. Confirm the fingerprint from a second source: the publisher's documentation (GitHub CLI
   lists its own in `docs/install_linux.md`) and the issuer on the repository's live
   `InRelease` or `Release.gpg` signature.
3. Update the pin. `tests/test-apt-key-policy.sh` and `tests/test-rex-apt-policy.sh` check
   the policy.

Never copy the "actual" value from a failed build: a mismatch is the warning this check
exists to give. Every published copy of the Rex key comes from the vendor, so confirm that
one outside the vendor's own sites if you can.

## Refreshing pinned versions

`scripts/update-versions.sh` resolves one asset per architecture, checks the download
against GitHub's digest, and writes the checksums and Dockerfile pins together. It stops
if either file changes while it runs. Review the diff and release notes: GitHub's digest
shows that a file is unchanged, not who published it.

Published images are fixed by digest, but rebuilding the Dockerfile later will not give
the same bytes, because the Ubuntu base and APT packages change.

## Container settings

Every surface drops all Linux capabilities and adds back `CHOWN`, `DAC_OVERRIDE`,
`FOWNER`, `SETUID`, `SETGID`, and `KILL`, with a 4,096-process limit.
`tests/test-repository-consistency.sh` keeps them aligned.

- **Dev Containers** also add `SYS_CHROOT`. The SSH server Feature needs it: OpenSSH's
  pre-login process calls `chroot`, and every connection is reset without it. The Feature
  enables root login, but squarebox publishes no SSH port or password, and forwarded ports
  listen on loopback only. It is pinned by digest and is not in the published image.
- **Podman** runs with `label=disable`. A private `:Z` label would relabel the Workspace
  and other host files for one container's use. The cost is that SELinux no longer
  separates this container from others.
- **Rootless Podman** maps your host user to `dev` with
  `--userns=keep-id:uid=1000,gid=1000`, so it can't accept a different `PUID`/`PGID`.
- **PUID/PGID** must match the invoking user on unprivileged Linux installs. Only
  installs run as root, such as on Unraid, may remap them. macOS and Windows use 1000.

## Deleting safely

Containers and volumes are labeled with the Install identity, and uninstall removes only
what carries that label. A familiar name is never enough. If the runtime is unreachable,
uninstall reports incomplete cleanup and returns nonzero. See
[ADR 0004](adr/0004-record-and-verify-install-identity.md).
