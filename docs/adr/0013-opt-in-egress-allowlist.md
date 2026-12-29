# ADR 0013: Limit unattended agents with a Compose profile, not the installers

Status: Accepted

## Context

Squarebox has unrestricted outbound network access by default. AI assistants can run
unattended inside it (the `*-yolo` aliases), and they can read the Workspace and the
credentials persisted in the Managed home. Any reachable host is therefore a path for
exfiltrating source, tokens, or conversation history, and on cloud hosts
`169.254.169.254` can hand out instance credentials.

Setting `HTTP_PROXY`/`HTTPS_PROXY` inside squarebox is not a control: any process can
ignore those variables. Enforcement only holds if the proxy is the sole network path out,
and the allowlist lives where container processes cannot edit it.

Even then, squarebox is not a sandbox. It shares the host kernel, `dev` can become
container root, and an agent can read the tokens it uses. Docker Sandboxes gives an agent
its own kernel, enforces network policy on the host, and can keep keys there.

## Decision

Recommend Docker Sandboxes when an agent needs real isolation. Offer an agent profile for
limiting the damage a misled agent can do, and offer it only through Compose:

- `agent.env.example` runs a second container with its own empty Managed home, so it holds
  only the credentials created for it.
- `docker-compose.egress.yml` puts that container on an `internal` network, whose only way
  out is a proxy container that is also attached to an ordinary network.
- `SQUAREBOX_EGRESS=allowlist` refuses unlisted hosts. `audit` allows and logs them.

The installers have no egress setting. An earlier version of this decision added one to
all four lifecycle adapters, with a new Install identity format and a `sqrbx-egress` host
command. It was removed before any Release: it duplicated the Compose path in two
languages, and it filtered the everyday squarebox, where the user's own logins are present
and a filter helps least.

The proxy (`egress/`) is a small Go program that uses only the standard library. It ships
in the squarebox image and runs with a different entrypoint, so the Candidate digest that
is tested, scanned, and promoted covers it. We preferred it to Squid, whose Ubuntu package
brings in 43 packages and whose container image would be a second artifact to maintain. The
filter also needs to connect to exactly the addresses it checked, so that a changed DNS
answer cannot redirect an allowed name.

The proxy filters CONNECT and plain HTTP by destination hostname and port, and resolves
names itself. It does not terminate TLS and never sees request bodies or credentials. It
always refuses loopback, link-local, and unspecified addresses, in both modes. Private
destinations are refused unless the operator list names the exact hostname. A malformed
list stops the proxy, which leaves the container offline.

The effective allowlist is the union of a default list shipped in the image, covering the
hosts that setup, updates, and supported assistants contact, and an operator list mounted
read-only into the proxy alone.

## Consequences

Allowed hosts are still exfiltration paths: most code hosts and package registries accept
uploads. Restricting methods or paths, or hiding credentials, would need TLS termination
with a per-container CA, which is too invasive for a development environment.

Every new tool, SDK backend, or assistant can need a default-list update.

The profile needs Docker 28 for the isolated gateway mode, which stops the container from
reaching host services through the network's gateway address. Podman, Dev Containers, and
Codespaces have no equivalent.

Users who want filtering on their everyday squarebox do not get it. They can use the
profile, or a sandbox.
