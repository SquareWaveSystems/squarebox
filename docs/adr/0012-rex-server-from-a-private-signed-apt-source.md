# ADR 0012: Install Rex from a private, signed APT source and opt in to Tailscale

Status: Accepted

## Context

Rex (Superlogical) is a terminal session server. The Rex Mac and iOS apps attach to a
`rex` server that owns shells, tabs, and layouts, so a container running one becomes
reachable from those apps. Rex is proprietary and free. For Linux it ships through:

- the vendor's signed APT repository (`pkgs.superlogical.com/rex/apt`, which redirects to
  `dl.superlogical.com`), where APT checks an OpenPGP signature on the index and each
  `.deb`'s hash against that index;
- an install script whose `--user` option copies the programs to `~/.local/bin`. It checks
  a SHA-256 from the vendor's own server, which adds no independent authority.

The container has no systemd, sshd, or tailscaled. Rex can serve clients over Tailscale by
itself, and admits only the device's owner by default.

## Decision

**Source.** Setup uses the signed APT repository through a private, unprivileged APT
configuration in a temporary directory. The signing key is trusted only if its primary-key
fingerprints exactly match `SB_REX_KEY_FINGERPRINTS` in `scripts/lib/tool-lib.sh`. The
repository is never added to squarebox's system sources, so an outage there can't break
other installs.

**Location.** Rex's programs are copied out of the authenticated `.deb` into `~/.local/bin`,
where the vendor's `--user` option also puts them. The new `rex` must run before it replaces
the old one. Nothing is installed with `dpkg`, so:

- Rex is Managed-home tier: it survives container replacement, and isn't downloaded again.
- Rex's own APT dependencies don't matter. Version 1.1 needs a vendor keyring package that
  squarebox's system APT can't find.
- The unrelated `rex` in the Ubuntu archive (Debian's Perl Rex) can't replace it.
- systemd, which the package recommends, stays out. Installing it writes a random
  `/etc/machine-id`, and Rex starts fresh, signed-out state when that ID changes. With the
  image's empty file, Rex keeps using the same state.

**Updates.** Rex isn't in the tool registry, which describes GitHub releases.
`sqrbx-update` handles it separately and reads the newest version from the signed index.

**Starting.** If Rex is selected and present in the Managed home, the entrypoint runs
`rex server start` as the container user. If it is missing, as in a new Managed home, the
entrypoint installs it first. A failed install or start prints a warning and never stops the
container. For the same reason, the e2e suite installs Rex in an advisory pass after the
required `setup.box-tier` Evidence.

**Reachability.** By default, the server listens only on its owner-only Unix socket in the
Managed home. Tailscale is an explicit opt-in, recorded as `~/.squarebox-rex-tailscale`. Rex
forgets its start flags when it restarts, so the entrypoint passes `--tailscale` each time,
plus `--tailscale-hostname` if the marker's first line is a single DNS label. A symlinked
marker is refused. Squarebox never passes `--allow-anonymous`,
`--tailscale-allow-tailnet-members`, or a TCP listener.

The opt-in is a per-user preference, tied to a tailnet identity already stored in the
Managed home, so it isn't part of the Install identity.

## Consequences

- Trust in Rex rests on the vendor's signing key. The pinned fingerprint was checked only
  against the vendor's own published copies. See `docs/maintaining.md` to rotate it.
- Rebuilding no longer updates Rex; `sqrbx-update` does.
- Installing something in the container that brings in systemd, such as Podman, gives it a
  machine ID. Doing that again after a rebuild can sign Rex out until the next rebuild.
- With Tailscale on, the container is a tailnet device that its owner's other devices can
  reach. Any container process, including an unattended agent, can create or remove the
  marker and use the Rex server.
- Where the entrypoint doesn't run, such as a Dev Container that overrides it, the first
  `rex` command starts the server, without Tailscale.
