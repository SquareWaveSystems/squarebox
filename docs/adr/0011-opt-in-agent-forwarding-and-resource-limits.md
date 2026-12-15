# ADR 0011: Make SSH agent forwarding opt-in and bound container resources

Status: Accepted

## Context

ADR 0010 stopped mounting `~/.ssh` by default because unattended AI agents run
inside squarebox. It left agent forwarding on by default: whenever
`SSH_AUTH_SOCK` named a socket, the Bash adapter forwarded it. A forwarded
agent never exposes key files, but any container process can ask it to sign with
every loaded key, so an agent or a prompt injection could push to any
repository or log in to any host those keys reach. Pi has no approval gate at
all, and the other assistants have `*-yolo` aliases, so the container boundary is the
only control.

Squarebox was also bounded only by `--pids-limit=4096`. A runaway build or agent
could consume all host memory or CPU, which matters most when squarebox runs
beside other services on a shared server or NAS.

Both choices must survive rebuilds, so they belong in the Install identity.
ADR 0007 requires a new format for new fields.

## Decision

### SSH agent forwarding

The Bash adapter (Bash/POSIX and Git Bash) forwards the agent socket, with its
read-only `~/.ssh/config` and `~/.ssh/known_hosts` mounts, only when the
operator opts in with `SQUAREBOX_FORWARD_SSH_AGENT=1` and a socket is
available. `SQUAREBOX_FORWARD_SSH_AGENT=0` opts out. Any other value fails
with exit 64 before lifecycle mutation. When an agent is available but not
forwarded, install prints how to opt in and recommends confirmation-required
keys (`ssh-add -c`).

When forwarding is off or no socket is available, the ADR 0010
`SQUAREBOX_MOUNT_SSH` opt-in still applies.

Before `FORMAT=3` a running agent took precedence, so a recorded
`MOUNT_SSH=1` mounted `~/.ssh` only when no agent was available. It now mounts
the directory beside an available but unforwarded agent too. The Bash adapter
therefore does not carry `MOUNT_SSH=1` forward from a `FORMAT=1` or
`FORMAT=2` record: unless `SQUAREBOX_MOUNT_SSH` is set explicitly, it reads as
`0`, install prints how to confirm it, and the republished `FORMAT=3` record
holds `0`. Native PowerShell never forwarded an agent, so its `MOUNT_SSH`
already had the new meaning and is kept.

Native PowerShell never forwards an agent. It records `FORWARD_SSH_AGENT=0`
and rejects an opt-in it cannot honor. `scripts/migrate-windows-adapter.ps1`
clears the flag when converting a Git Bash identity to PowerShell.

### Resource limits

Both adapters pass `--memory` and `--cpus` from `SQUAREBOX_MEMORY_LIMIT`
(`auto`, `0`, or a whole number with an `m` or `g` unit) and
`SQUAREBOX_CPU_LIMIT` (`auto`, `0`, or a CPU count with up to two decimals).

- `auto`, the default, resolves on every rebuild from the runtime's own
  totals: three quarters of `MemTotal` and `NCPU - 1` (no CPU limit on a
  single-CPU runtime). Measuring the runtime, not the host, sizes Docker
  Desktop VMs correctly.
- `0` removes the limit.
- When auto cannot measure the runtime, rootless Podman lacks a delegated
  `memory` or `cpu` cgroup controller, or Docker reports no memory-limit or
  CFS-quota support (for example rootless Docker without a delegated `cpu`
  controller), install prints a note and leaves that limit unset instead of
  failing. An explicit value is passed through unchanged.

The recorded value is the operator's setting, not the resolved number, so a
resized runtime is re-measured on rebuild.

Compose cannot measure the host. It defaults to `mem_limit: 8g` and no CPU
limit, both overridable in `.env`. A CPU count above the host's is rejected
by the runtime, so Compose must not guess one.

### Install identity FORMAT=3

`FORWARD_SSH_AGENT=0|1`, `MEMORY_LIMIT`, and `CPU_LIMIT` are appended after
`MOUNT_SSH` in `FORMAT=3`.

- Writers emit only `FORMAT=3`.
- Readers accept `FORMAT=3`, `FORMAT=2` (which must omit the three new
  fields), and `FORMAT=1` (which must also omit `MOUNT_SSH`). Each absent field
  reads at its default: `MOUNT_SSH=0`, `FORWARD_SSH_AGENT=0`,
  `MEMORY_LIMIT=auto`, `CPU_LIMIT=auto`. Every other format fails closed.
- The next successful rebuild, or a Windows adapter migration, republishes an
  older record as `FORMAT=3`.

`scripts/lib/install-state-schema.json` lists the absent fields for each
readable format. The verifier and shared fixtures cover all three formats in
all four adapters.

## Consequences

An existing Bash or Git Bash install that relied on implicit forwarding loses
the agent inside squarebox on its next rebuild until the operator opts in. The
release notes and install output describe this behavior change.

Existing containers gain memory and CPU limits when they are next recreated. A
workload that needs more than the auto share must set an explicit value or
`0`.

An older adapter cannot read `FORMAT=3` state and fails closed, as ADR 0007
requires.
