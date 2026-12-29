# ADR 0013: Give unattended agents a separate container, and leave isolation to sandboxes

Status: Accepted

## Context

AI assistants can run unattended inside squarebox. They can read the Workspace and every
credential persisted in the Managed home, and squarebox has unrestricted outbound network
access, so a misled agent can use or leak all of it.

Squarebox can't contain an agent by itself. It shares the host kernel, `dev` can become
container root, and an agent can read the tokens it uses. Docker Sandboxes gives an agent
its own kernel, enforces network policy on the host, and can keep keys there.

## Decision

Recommend Docker Sandboxes when an agent needs real isolation. For everything else, offer an
agent profile that does one thing: keep the user's everyday logins away from the agent.

`agent.env.example` starts a second Compose container with its own empty Managed home. It
uses the ordinary `docker-compose.yml` and the ordinary image. The installers have no agent
or network setting.

## Alternatives

- **An egress allowlist enforced by a proxy sidecar.** Built, then removed before any
  Release. It took about 1,000 lines, a second container, two networks, Docker 28, and a host
  list to maintain. GitHub and package registries had to stay on the list, and they accept
  uploads, so it stopped careless leaks but not deliberate ones.
- **One container with an unattended mode.** Logins and installed tools share the Managed
  home, so hiding the logins needs a second home anyway.
- **Firewall rules applied from outside the container.** They disappear when the container
  restarts.
- **A microVM started inside squarebox.** It needs `/dev/kvm` from the host, which many cloud
  servers don't have, and a second copy of the image.
- **A per-command sandbox inside squarebox**, such as Anthropic's `srt`. In a trial it hid
  logins, enforced a host list, and blocked Git hook writes, without a second container. It
  needs unprivileged user namespaces, which means relaxing the runtime's default seccomp
  profile for the whole container. Worth revisiting.

## Consequences

An agent in the profile can reach the whole internet and the local network, including a
cloud server's metadata service. The user documentation says so.

The profile has no code of its own, and works wherever `docker-compose.yml` does.
