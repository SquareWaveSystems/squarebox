#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

if grep -E '(@githubnext/github-copilot-cli|github-copilot-cli)' \
	setup.sh README.md docs/usage.md CLAUDE.md Dockerfile >/dev/null; then
	fail "production surfaces still reference deprecated Copilot CLI"
fi

if grep -Eqi 'paseo' setup.sh README.md docs/usage.md CLAUDE.md uat-checklist.md \
	demo/setup-demo.sh scripts/squarebox-setup.sh scripts/e2e-test.sh; then
	fail "current product surfaces still reference removed Paseo support"
fi

if grep -F 'COPY scripts/sqrbx-learn' Dockerfile >/dev/null \
	|| grep -F 'COPY scripts/sqrbx-agent-tool-log' Dockerfile >/dev/null; then
	fail "removed learn implementation is referenced by the image"
fi

test "$(jq -r .workspaceFolder .devcontainer/devcontainer.json)" = /workspace \
	|| fail "Dev Container Workspace differs from setup state"
jq -r .workspaceMount .devcontainer/devcontainer.json | grep -Fq 'target=/workspace' \
	|| fail "Dev Container mount does not target /workspace"

SSHD_FEATURE=ghcr.io/devcontainers/features/sshd:1.1.0
SSHD_DIGEST=sha256:f5251b8e4325f68f7280973c6cd65daff414449c66f240621502d4e8e74eb7ee
DEVCONTAINER_LOCK=.devcontainer/devcontainer-lock.json

test "$(jq -r --arg id "$SSHD_FEATURE" \
	'.features[$id].gatewayPorts // empty' \
	.devcontainer/devcontainer.json)" = no \
	|| fail "Dev Container SSH server feature is absent or permits non-loopback gateway forwarding"
test "$(jq -r --arg id "$SSHD_FEATURE" \
	'.features[$id].version // empty' "$DEVCONTAINER_LOCK")" = 1.1.0 \
	|| fail "Dev Container SSH server feature version is not locked"
test "$(jq -r --arg id "$SSHD_FEATURE" \
	'.features[$id].resolved // empty' "$DEVCONTAINER_LOCK")" \
	= "ghcr.io/devcontainers/features/sshd@$SSHD_DIGEST" \
	|| fail "Dev Container SSH server feature resolution is not digest-pinned"
test "$(jq -r --arg id "$SSHD_FEATURE" \
	'.features[$id].integrity // empty' "$DEVCONTAINER_LOCK")" \
	= "$SSHD_DIGEST" \
	|| fail "Dev Container SSH server feature integrity does not match the reviewed digest"
test "$(jq '[.mounts[]? | select(
	.source == "squarebox-home-${devcontainerId}" and
	.target == "/home/dev" and
	.type == "volume"
)] | length' .devcontainer/devcontainer.json)" = 1 \
	|| fail "Dev Container Managed home is not a rebuild-stable, per-container volume"

# The Dev Container must keep the installers' capability reduction and PID
# bound. Its only documented extra is SYS_CHROOT, which the SSH server Feature
# needs for OpenSSH privilege separation (see docs/maintaining.md).
DEVCONTAINER_SSHD_EXTRA_CAPS=SYS_CHROOT
installer_caps=$(grep -oE -- '--cap-add=[A-Z_]+' install.sh | sed 's/^--cap-add=//' | sort -u)
test -n "$installer_caps" || fail "install.sh capability set could not be read"
ps_caps=$(grep -oE -- "--cap-add=[A-Z_]+" install.ps1 | sed 's/^--cap-add=//' | sort -u)
test "$ps_caps" = "$installer_caps" \
	|| fail "install.ps1 and install.sh capability sets differ"
grep -Fq -- '--cap-drop=ALL' install.sh || fail "install.sh no longer drops all capabilities"
test "$(jq -r '[.runArgs[]? | select(. == "--cap-drop=ALL")] | length' \
	.devcontainer/devcontainer.json)" = 1 \
	|| fail "Dev Container does not drop all capabilities"
test "$(jq -r '[.runArgs[]? | select(. == "--pids-limit=4096")] | length' \
	.devcontainer/devcontainer.json)" = 1 \
	|| fail "Dev Container is not bounded to 4096 PIDs"
test "$(jq -r '[.runArgs[]? | select(test("^--(privileged|cap-add=ALL|security-opt|pids-limit=(-1|0)$)"))] | length' \
	.devcontainer/devcontainer.json)" = 0 \
	|| fail "Dev Container runArgs weaken the hardened container"
test "$(jq -r '[.capAdd[]?, .privileged // empty, .securityOpt[]?] | length' \
	.devcontainer/devcontainer.json)" = 0 \
	|| fail "Dev Container must not widen authority through capAdd/privileged/securityOpt"
devcontainer_caps=$(jq -r '.runArgs[]? | select(startswith("--cap-add=")) | ltrimstr("--cap-add=")' \
	.devcontainer/devcontainer.json | sort -u)
expected_devcontainer_caps=$(printf '%s\n' $installer_caps $DEVCONTAINER_SSHD_EXTRA_CAPS | sort -u)
test "$devcontainer_caps" = "$expected_devcontainer_caps" \
	|| fail "Dev Container capability set must equal the installers' set plus SYS_CHROOT"
grep -Fq 'SYS_CHROOT' docs/maintaining.md \
	|| fail "docs/maintaining.md does not justify the Dev Container SYS_CHROOT capability"

if grep -E '(USER_HOME|\$HOME|USERPROFILE).*[.]config/git' \
	install.sh install.ps1 docker-compose.yml >/dev/null; then
	fail "host real Git config is still referenced"
fi

for ignored in '.squarebox/' 'workspace/' '.config/' '.env.*' 'credentials.json'; do
	grep -Fqx "$ignored" .dockerignore || fail ".dockerignore misses $ignored"
done

grep -Fq 'uninstall.ps1' .github/workflows/e2e.yml \
	|| fail "PowerShell uninstaller is missing from release assets"
grep -Fq 'release.json' .github/workflows/e2e.yml \
	|| fail "release identity is missing from publication"
grep -Fq 'env SQUAREBOX_AI=' docs/usage.md \
	|| fail "noninteractive installer example does not pass variables to Bash"
if grep -Eq '~370 MB|docker build.+reproducible' README.md docs/usage.md docs/maintaining.md SECURITY.md; then
	fail "stale image-size/reproducibility claim remains"
fi

grep -Fq 'cross-adapter state consumption is rejected' docs/usage.md \
	|| fail "usage reference promises no Windows lifecycle-adapter boundary"
grep -Fq 'adapter may consume that state' CLAUDE.md \
	|| fail "agent guidance does not enforce adapter-native lifecycle state"
grep -Fq 'are not cross-consumed' docs/releases/v1.1.0.md \
	|| fail "migration guide implies PowerShell/Git Bash state interchange"
grep -Fq 'does not claim `SSH_AUTH_SOCK` forwarding' uat-checklist.md \
	|| fail "PowerShell UAT still overclaims SSH-agent forwarding"
if grep -Fq 'Bash and PowerShell lifecycle state must remain compatible' \
	README.md docs/usage.md CLAUDE.md docs/releases/v1.1.0.md uat-checklist.md; then
	fail "docs still promise unsupported cross-adapter lifecycle state"
fi

grep -Fq 'Keyboard shortcuts (Bash)' scripts/squarebox-help.sh \
	|| fail "fzf keybinding help is not scoped to Bash"
grep -Fq 'Bash-only contract' CLAUDE.md \
	|| fail "shell contract overclaims Bash-specific fzf bindings"
if grep -Fq "source ~/.bashrc" scripts/squarebox-setup.sh; then
	fail "setup wrapper gives Bash-only reload advice to every shell"
fi

while IFS=$'\t' read -r id _description; do
	[ -z "$id" ] && continue
	[[ "$id" == \#* ]] && continue
	grep -Fq "$id" .github/workflows/e2e.yml scripts/e2e-test.sh \
		|| fail "required Evidence id has no exact producer: $id"
done < scripts/e2e-required.tsv

echo "PASS: repository docs, release assets, and required Evidence stay aligned"
