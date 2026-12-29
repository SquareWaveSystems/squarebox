# Security

Squarebox is a development environment, not a sandbox. Anything you run in it, including
an AI agent, can use everything squarebox can reach.

## Report a vulnerability

Use [GitHub private vulnerability reporting](https://github.com/SquareWaveSystems/squarebox/security/advisories/new),
not a public issue. Include your squarebox version, image digest, host, runtime, and
architecture, the steps to reproduce, and the impact.

Fixes go into the latest stable Release and any release candidate under test, so check
that the problem still happens there first.

## What squarebox can reach

| | Default | Change it with |
|---|---|---|
| Workspace | Read and write | `SQUAREBOX_WORKSPACE` |
| Logins saved in squarebox, such as `gh` and assistants | Readable by every process | Narrower tokens, or an [agent profile](docs/usage.md#agent-profile) |
| Your SSH keys and SSH agent | None | [SSH access](#ssh-access) |
| Your host's Git settings | Your name and email only | |
| Network | All outbound; no published ports | An [agent profile](docs/usage.md#agent-profile) |
| Memory and CPU | Limited, except in Dev Containers | [`SQUAREBOX_MEMORY_LIMIT`, `SQUAREBOX_CPU_LIMIT`](docs/usage.md#advanced-installation) |

Also know that:

- **Container processes can become root inside the container.** Passwordless `apt-get`,
  `dpkg`, and `install` allow it, and there is no mode without them.
- **The container shares your host's kernel.** Squarebox reduces its Linux capabilities, but
  that is not a boundary against hostile code. Under Podman, SELinux separation is also off.
- **Mounting the Docker or Podman socket gives squarebox root on your host.** Never do it.
- **Rex over Tailscale opens squarebox to your own tailnet devices.** It is off by default,
  but any container process can turn it on.

## SSH access

Squarebox gets no SSH access unless you opt in. Your choice is remembered for rebuilds; set
the variable to `0` (or pass `-MountSsh:$false`) to turn it off.

- **Forward your SSH agent (preferred):** `SQUAREBOX_FORWARD_SSH_AGENT=1`. Your keys stay
  on the host, but any container process can sign with them while the agent is available.
  Add keys with `ssh-add -c` to confirm each use, or use a key limited to one repository.
  Not available from PowerShell.
- **Mount `~/.ssh` read-only:** `SQUAREBOX_MOUNT_SSH=1`, or `-MountSsh` in PowerShell. Every
  container process can read your private keys. It has no effect while an agent is
  forwarded.

## Running unattended AI agents

Pi never asks for approval, and the `*-yolo` aliases turn approval off for other assistants.
A web page, issue, or dependency can then mislead the agent into using anything it can
reach.

| Your concern | Use |
|---|---|
| Untrusted code, or keys the agent must never see | [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/), which adds a separate kernel and can keep keys on the host |
| A misled agent leaking code or misusing your logins | Squarebox's [agent profile](docs/usage.md#agent-profile) |

The [comparison](docs/comparison.md) covers other sandboxes. An
[experimental kit](contrib/sbx/) aims to run squarebox inside Docker Sandboxes, but it has
not been tested there yet.

### What the agent profile does

It runs a second container with an empty home, so your everyday logins aren't there, and a
proxy that lets it reach only listed hosts. The proxy runs in its own container, so the
agent can't change the list or go around it. Loopback and cloud metadata addresses are
always refused, and private addresses are refused unless you list the exact host.

It does not stop an agent from:

- sending data to a listed host, such as GitHub or a package registry;
- reaching an unlisted site through a listed host that shares its CDN;
- reading the tokens you give it;
- changing files in its Workspace.

So give it only what the task needs:

- **GitHub:** a [fine-grained token](https://github.com/settings/personal-access-tokens/new)
  for the repositories it works on, with a short expiry. Contents and pull request access
  is usually enough. Protect the default branch so the token can't push to it.
- **Assistants:** an API key made for this container, with a spending limit.
- **Packages and cloud:** nothing, or read-only access.

### The Workspace can change what the host runs

An agent can write files that your host runs later: Git hooks and `.git/config`, editor
tasks, `.envrc`, `Makefile`, `package.json` scripts. Do Git and build work inside
squarebox. Before using host tools in a Workspace an agent has changed, review the diff,
`.git/config`, and `.git/hooks/`, or run Git with hooks off:

```bash
git -c core.hooksPath=/dev/null -c core.fsmonitor=false status
```

The installers refuse a Workspace that is or contains your home or install directory, or
that sits in a hidden directory in your home, such as `~/.ssh`. They don't check for other
risky places, such as system directories, so use a dedicated project directory.

## Installs and updates

The installers pull Releases by image digest, and squarebox checks the tools it downloads
against published checksums or signatures. npm packages, SDKs, and Claude Code rely on
their own installers. You can
[verify a Release yourself](docs/usage.md#verify-a-release).

[Artifact trust and container internals](docs/maintaining.md) has the details.
