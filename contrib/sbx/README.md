# squarebox in Docker Sandboxes (experimental)

This kit runs the squarebox image as a [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/)
(`sbx`) workload. You keep the squarebox tools; `sbx` supplies the boundary
that squarebox does not: a microVM with its own kernel, network rules enforced
on the host, and API keys that stay on the host.

> **Status: spike.** The kit builds with Docker's v3 kit frontend and meets the
> documented base-image requirements, but nobody has yet started it under
> `sbx`. It is not part of a squarebox Release and is not covered by CI.

## Try it

You need `sbx` and Docker with Buildx. From this repository:

```bash
sbx secret set anthropic                          # optional; the key stays on the host
sbx run --name squarebox ./contrib/sbx ~/my-project
sqrbx-setup                                       # inside: choose assistants, SDKs, editors
```

Pin the image for anything beyond a trial: set `SQUAREBOX_IMAGE` in
`squarebox.dockerfile` to the `image_ref` from a Release's `release.json`.

## What differs from a normal squarebox

| | Installer or Compose | This kit |
|---|---|---|
| User and home | `dev`, `/home/dev` | `agent`, `/home/agent` (`/home/dev` is a link) |
| Project path | `/workspace` | The project's own host path |
| Tool Selection | In the Workspace | `/workspace/.squarebox` on the sandbox's disk |
| State | Managed-home volume; survives replacement | Sandbox disk; removed with the sandbox |
| Entrypoint | UID remap, dotfile refresh, reconciliation | Not run |
| Updates | `sqrbx-rebuild` | Create a new sandbox from a new image |

`sbx` still mounts the project read-write by default, so the advice in
[SECURITY.md](../../SECURITY.md#the-workspace-can-change-what-the-host-runs)
about host-side Git applies. Its `--clone` mode avoids that.

## Open questions

- Does it boot, and does first-run setup complete behind the `sbx` proxy?
- Do the `*.githubcopilot.com` rule and the other listed hosts cover each assistant?
- Which sign-ins work with host-held credentials? Only an Anthropic API key is declared.
- Is a `volume@1` for `/home/agent` worthwhile, to match the Managed home?
