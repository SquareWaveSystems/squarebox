# ADR 0012: Install Rex from a private, signed APT source and opt in to Tailscale

Status: Accepted

## Context

Rex (Superlogical) is a terminal session server. The Rex Mac and iOS apps
attach to a `rex` server that owns shells, tabs, and layouts, so a container running
one becomes reachable from those apps. Rex is proprietary, free, and is not
published as GitHub release assets. Linux builds ship only through the vendor's
signed APT repository (`pkgs.superlogical.com/rex/apt`, suites `stable` and
`preview`, `amd64` and `arm64`) and through tarballs whose SHA-256 values are
listed in a JSON document on the same vendor host.

ADR 0001 requires Setup-tier GitHub artifacts to verify against GitHub's
release-asset digest. Rex has no such digest. A checksum served by the same host
as the artifact adds no independent authority. APT, by contrast, authenticates
the repository index with an OpenPGP signature and binds each `.deb` to a hash
in that signed index.

Squarebox also has neither systemd, which `rex server install` relies on, nor
sshd or tailscaled in the Compose path. Rex clients reach a remote server over
SSH, over plain TCP with anonymous access, or over Tailscale. Rex embeds a
Tailscale node (tsnet) that admits only the node owner by default.

## Decision

Rex is a fourth `multiplexers` choice (`rex`), stored in the existing
`multiplexer` Selection. It is container tier: `dpkg` installs it under `/usr/bin`,
and the entrypoint reconciles it after container replacement.

Setup installs Rex from the vendor's `stable` APT suite through a private,
unprivileged APT configuration:

- The signing key is downloaded over HTTPS and trusted only if its primary-key
  fingerprint set exactly matches `SB_REX_KEY_FINGERPRINTS` in `setup.sh`.
  The check is `sb_verify_apt_key` in `tool-lib.sh`, the same function the
  Dockerfile uses for the image-tier APT keys.
- APT uses a private source list, keyring, lists directory, and cache under the
  setup run's temporary directory. Insecure and unauthenticated repositories
  are explicitly refused. It refreshes the signed index and downloads exactly
  one `rex` package.
- The authenticated `.deb` is installed through `apt_install`, as the verified
  PowerShell `.deb` is, so its Ubuntu dependencies resolve normally.
- The package name `rex` is also used by an unrelated archive package (Debian's
  Perl Rex; 1.16.1 in Ubuntu 26.04 universe), which outranks the vendor's 1.0.x. Because system APT does
  not know the vendor source, `apt upgrade` would replace the server with it.
  Setup therefore installs with `--allow-downgrades` and `apt-mark hold rex`.
  Setup and the entrypoint observe Rex only as the held package, so an unheld
  `rex` is reconciled back to the vendor build and never started as the server.
- The vendor repository is never added to squarebox's system APT sources. An
  outage there therefore cannot break other container-tier installs, matching the
  build-only treatment of image-tier vendor repositories.

`tests/test-rex-apt-policy.sh` asserts this ordering and configuration
statically. `tests/test-provision-install-failures.sh` covers fingerprint
mismatch, index authentication failure, success, the held-package rule, and a
vendor outage during container reconciliation.

Container start must not depend on the vendor repository. When `--reconcile-box`
cannot reinstall Rex, it warns, keeps the Selection, and does not fail, so the
container starts without Rex and retries at the next start or `sqrbx-setup`. For the
same reason, the e2e suite installs Rex in an advisory pass after the required
`setup.box-tier` Evidence, so a vendor outage cannot block Candidate promotion.

When Rex is selected and observed, the entrypoint runs `rex server start` as the
container user. By default the server listens only on its owner-only Unix socket in
the Managed home, so nothing is exposed outside squarebox. Tailscale is an
explicit opt-in: setup asks for it interactively and records the answer as the
Managed-home marker `~/.squarebox-rex-tailscale`. Cancelling that prompt leaves
the marker unchanged and still commits the multiplexer Selection. When that marker is present,
the entrypoint adds `--tailscale`. Rex requires this flag at every start,
because a restarted server reverts to its start flags. The same applies to the
tailnet device name, so the marker's optional first line names the device: when
it is a single DNS label, the entrypoint adds `--tailscale-hostname` with it;
otherwise it warns and keeps Rex's default `rex`. Setup creates the marker
only when it is absent, so re-confirming the opt-in keeps the name. The enrolled node
identity persists in `~/.local/state/rex` in the Managed home.

Rex keeps that state per machine, keyed from `/etc/machine-id`. The image
ships that file empty, and Rex's `systemd` dependency writes a random ID each
time reconciliation reinstalls Rex, so every replaced container looked like a new
machine: Rex started fresh state under `~/.local/state/rex/machines/<id>/` with
a signed-out node. The entrypoint therefore keeps one machine ID per Managed
home in `~/.squarebox-machine-id`. Before reconciliation it writes the saved
ID to `/etc/machine-id`. On the first start it adopts a valid existing ID (for
example a host bind mount) or generates one, then saves it. Root reads the
saved file only after refusing a symlink, and writes it only through the
privilege drop. A read-only `/etc/machine-id` is left as it is. The
unprivileged entrypoint path (rootless Podman, `--user`) cannot write
`/etc/machine-id`, so it does not keep the ID; there a replaced container still needs
a new Tailscale sign-in. Squarebox never
passes `--allow-anonymous`, `--tailscale-allow-tailnet-members`, or a TCP
listener. A symlinked marker is refused, and a start failure is reported but
never blocks squarebox.

The opt-in lives in the Managed home rather than in the Install identity. It is
a per-user, in-container preference tied to a tailnet identity that is already stored
there, and it adds no Install identity field (ADR 0007 and ADR 0010 therefore
do not apply).

## Consequences

Trust in Rex rests on the vendor's signing key. The pinned fingerprint was
cross-checked only against the vendor's own published key files and install
script. Rotating it requires the same out-of-band confirmation as the other
pinned APT keys (see `docs/maintaining.md`).

Rex is not in the tool registry, so `sqrbx-update` does not upgrade it. Each container
replacement reinstalls the current `stable` release through reconciliation.

A container that opts in to Tailscale becomes a tailnet device that its owner's other
devices can reach. Every container process, including unattended agents, can create
or remove the marker and use the Rex server, as it can any other Managed-home
state. That matches the existing security posture: squarebox is not a
hostile-code sandbox.

Where the image entrypoint does not run (for example, a Dev Containers
configuration that overrides it), the server is not started with the container.
The first `rex` command starts it, because Rex starts a missing local server by
default. That automatically started server does not use Tailscale.
