# Squarebox compared with other environments and sandboxes

> **Draft.** Last reviewed 2026-12-26 (Squarebox and Docker Sandboxes rows); other
> rows 2026-12-14. Several of these tools are pre-1.0 and
> change quickly. Check each project's own docs before relying on a cell.

People reach for Squarebox, dev containers, and AI-agent sandboxes for
different jobs. Some give you a consistent, tool-rich environment. Others limit
what an agent can touch. A few do both. This page compares them on the
properties that matter when you let AI assistants run code.

Squarebox is a portable development container. It is not a hostile-code sandbox (see
[SECURITY.md](../SECURITY.md#container-authority-and-isolation)).

## At a glance

| Tool | Primary job | Isolation boundary | Outbound network | Credentials the agent can see | Workspace access | Runs on |
| --- | --- | --- | --- | --- | --- | --- |
| **Squarebox** | Portable dev environment with curated CLI/TUI tools and assistants | Container, with reduced capabilities and a PID limit | Unrestricted by default; opt-in hostname allowlist enforced by a proxy outside the container ([details](../SECURITY.md#filtering-egress)) | Everything persisted in the Managed home; SSH agent socket if forwarded. An opt-in [agent profile](usage.md#agent-profile) starts with an empty home | Read-write bind mount | Docker or Podman on Linux, macOS, Windows; Compose; Dev Containers; Codespaces |
| **Dev Containers** (spec, VS Code) | Reproducible per-project dev environment | Container, configured per project | Unrestricted unless you configure it | Whatever the config and editor forward (Git credentials, SSH agent, env vars) | Read-write bind mount | Any Docker-compatible runtime |
| **GitHub Codespaces** | Hosted Dev Containers | Container on a dedicated cloud VM | No built-in allowlist | Codespaces secrets, exposed as environment variables; GitHub token | Repo clone on the VM | GitHub-hosted |
| **Docker Sandboxes** (`sbx`) | Run coding agents unattended | microVM with its own kernel | Outbound TCP blocked unless a policy rule allows it (`sbx policy allow`; the Balanced preset pre-allows common development services); UDP off by default; ICMP blocked | A host-side proxy injects AI-service credentials, so the agent doesn't hold those values. Variables passed with `-e` and the forwarded SSH agent are visible inside | Read-write mount by default; `--clone` gives a private Git clone, but the host repo stays readable | macOS 14+ (Apple silicon), Windows 11 (x86-64), Ubuntu 24.04+ with KVM (x86-64 or Arm64); Docker-hosted cloud sandboxes |
| **Anthropic sandbox-runtime** (`srt`, used by Claude Code's sandbox) | Confine one process, with no container | OS sandbox: bubblewrap on Linux, Seatbelt on macOS, a dedicated user account plus a Windows Filtering Platform fence on Windows | Default deny; domain allowlist through host-side HTTP and SOCKS5 proxies | Whatever the filesystem rules allow it to read; optional credential masking injects real values only into requests to allowed hosts | Filesystem allow/deny rules | Linux, macOS, Windows (research preview) |
| **Container Use** (Dagger; archived, no longer maintained) | Parallel agents, each in its own branch | Container per agent, via Dagger | Not a focus | Whatever the container gets | Its own Git branch or worktree, reviewed through Git | Anywhere Dagger runs; MCP server for agents |
| **OpenShell** (NVIDIA, now a CNCF project) | Policy-governed runtime for fleets of agents | Container or VM, plus Landlock, seccomp, and a network namespace | Default deny; per-binary host rules with optional HTTP method/path rules | Provider credentials injected by a TLS-terminating proxy | Policy-defined filesystem access | Linux, macOS (Apple silicon), Windows through WSL 2 (experimental); Kubernetes gateway |
| **Hosted agent sandboxes** (E2B, Daytona, and others) | Code-execution API for agent products | Firecracker microVM (E2B); container or full VM by sandbox class (Daytona) | Provider-specific | What your application passes in | Files uploaded through the API | Vendor cloud. E2B's open-source runtime self-hosts on one KVM machine; Daytona's open-source repo is archived, and it offers runners on your own compute with its own control plane |
| **Distrobox / Toolbx** | Run another distro's userland on the host | Container, deliberately well integrated with the host | Host network | Your host home directory, by default | Your whole host home directory | Linux |
| **Nix devshells / mise alone** | Pin toolchains per project | None | Host network | Everything your user can read | The host filesystem | Host OS |

## Choosing

- **You want the same terminal tools and assistants everywhere, and you trust
  what runs in them:** use Squarebox, or Dev Containers if you prefer to build
  your own image per project.
- **You want an agent to run unattended with a hard network and credential
  boundary:** use Docker Sandboxes or OpenShell, or confine individual commands
  with `srt`. Squarebox's egress allowlist and agent profile reduce what a misled agent
  can reach, but the agent still shares the host kernel and can read its own tokens.
- **You want squarebox's tools inside that boundary:** try the experimental
  [Docker Sandboxes kit](../contrib/sbx/).
- **You want several agents working in parallel without conflicts:** use Git
  worktrees inside one container, or Docker Sandboxes' `--clone` mode. Container Use
  did this but is archived.
- **You are building a product that runs model-generated code:** use a hosted
  sandbox API.
- **You just want host-integrated tools from another distro:** use Distrobox or
  Toolbx. They are not isolation.

## What Squarebox borrows, and where it differs

- Like Dev Containers, Squarebox is a container you reuse. It adds a
  persistent Managed home and runs on Docker, Podman, Compose, Dev Containers,
  and Codespaces.
- Unlike Docker Sandboxes and OpenShell, it leaves egress open unless you opt in, and
  it doesn't keep credentials out of squarebox. Its filter works on hostnames and
  deliberately does not intercept TLS or inject credentials
  ([ADR 0013](adr/0013-opt-in-egress-allowlist.md)).
- Unlike `srt`, it doesn't confine individual processes. Everything in squarebox
  shares the same access.
- Unlike hosted sandboxes, it runs on your own machine or server, and your
  state stays in your own volume.

## Sources

- [Docker Sandboxes docs](https://docs.docker.com/ai/sandboxes/),
  [security defaults](https://docs.docker.com/ai/sandboxes/security/defaults/),
  [get started](https://docs.docker.com/ai/sandboxes/get-started/)
- [Docker Sandboxes isolation](https://docs.docker.com/ai/sandboxes/security/isolation/),
  [install](https://docs.docker.com/ai/sandboxes/install/),
  [usage](https://docs.docker.com/ai/sandboxes/usage/)
- [anthropic-experimental/sandbox-runtime](https://github.com/anthropic-experimental/sandbox-runtime)
- [dagger/container-use](https://github.com/dagger/container-use) (archived)
- [ai-openshell/openshell](https://github.com/ai-openshell/openshell) and its
  [security best practices](https://docs.nvidia.com/openshell/latest/security/best-practices)
- [E2B security](https://docs.e2b.dev/faq/security-and-compliance.md) and
  [BYOC and self-hosting](https://docs.e2b.dev/byoc.md)
- [Daytona isolation](https://www.daytona.io/docs/en/isolation),
  [bring your own compute](https://www.daytona.io/docs/en/bring-your-own-compute),
  and the archived [daytonaio/daytona](https://github.com/daytonaio/daytona)
- [Dev Containers specification](https://containers.dev/)
- [Security in GitHub Codespaces](https://docs.github.com/en/codespaces/reference/security-in-github-codespaces)
- [Distrobox](https://distrobox.it/) and [Toolbx](https://containertoolbx.org/)
