#!/usr/bin/env bash
# npm-hosted assistants must survive a Node.js upgrade. When `node = "latest"`
# moved on, a Pi that `npm install -g` had put under the old Node.js vanished
# from the active toolset while its mise shim stayed on PATH, so `pi` failed
# with "No version is set for shim: pi" and setup still counted it as Observed.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); printf 'ok %d - %s\n' "$((PASS + FAIL))" "$1"; }
not_ok() { FAIL=$((FAIL + 1)); printf 'not ok %d - %s\n' "$((PASS + FAIL))" "$1"; }
assert_true() { if eval "$1"; then ok "$2"; else not_ok "$2"; fi; }

PI_PACKAGE=@earendil-works/pi-coding-agent

# One case: a stale `pi` shim in the Managed home, a fake mise that resolves
# `pi` only once the `npm:` tool is installed, and a legacy npm global copy in
# the active Node.js. MISE_USE_RC makes the backend install fail.
run_case() {
	local case_dir="$1" mise_use_rc="$2"
	local home="$case_dir/home" state="$case_dir/state" bin="$case_dir/bin"
	local shims="$home/.local/share/mise/shims"
	mkdir -p "$home" "$state" "$bin" "$shims"
	printf 'pi\n' > "$state/ai-tool"
	printf 'node\n' > "$state/sdks"
	printf ':\n' > "$case_dir/tool-lib.sh"
	printf '#!/usr/bin/env bash\nexit 0\n' > "$shims/pi"
	cat > "$bin/mise" <<-'EOF'
		#!/usr/bin/env bash
		printf '%s\n' "$*" >> "$FAKE_LOG"
		case "$*" in
			"activate bash --shims") printf 'export PATH="%s/.local/share/mise/shims:$PATH"\n' "$HOME" ;;
			"which pi"|"where npm:@earendil-works/pi-coding-agent") [ -e "$FAKE_INSTALLED" ] ;;
			"use -g npm:@earendil-works/pi-coding-agent")
				[ "$MISE_USE_RC" -eq 0 ] && touch "$FAKE_INSTALLED"
				exit "$MISE_USE_RC" ;;
			*) exit 0 ;;
		esac
	EOF
	cat > "$bin/npm" <<-'EOF'
		#!/usr/bin/env bash
		printf 'npm %s\n' "$*" >> "$FAKE_LOG"
		exit 0
	EOF
	printf '#!/usr/bin/env bash\nprintf "v26.15.0\\n"\n' > "$bin/node"
	printf '#!/usr/bin/env bash\nexit 99\n' > "$bin/gum"
	chmod +x "$bin/mise" "$bin/npm" "$bin/node" "$bin/gum" "$shims/pi"
	set +e
	timeout 10s script -qec "env HOME='$home' SQUAREBOX_STATE_DIR='$state' \
		SQUAREBOX_TOOL_LIB='$case_dir/tool-lib.sh' SQUAREBOX_TOOLS_YAML=/dev/null \
		FAKE_LOG='$case_dir/calls' FAKE_INSTALLED='$case_dir/installed' \
		MISE_USE_RC='$mise_use_rc' PATH='$bin:/usr/bin:/bin' \
		bash '$ROOT/setup.sh' --reconcile-selection ai" /dev/null \
		>"$case_dir/setup.out" 2>&1
	printf '%s\n' "$?" > "$case_dir/setup.rc"
	set -e
}

REPAIR="$TMP/repair"
run_case "$REPAIR" 0
assert_true "grep -Fqx 'use -g npm:$PI_PACKAGE' '$REPAIR/calls'" \
	"a stale Pi shim is not Observed; reconciliation reinstalls Pi as a mise npm: tool"
assert_true "! grep -Eq '^npm install( |\$)' '$REPAIR/calls'" \
	"Pi is no longer installed into the active Node.js's global packages"
assert_true "grep -Fqx 'npm uninstall -g --silent $PI_PACKAGE' '$REPAIR/calls'" \
	"the legacy npm global copy is removed after the mise install succeeds"
assert_true "grep -qx pi '$REPAIR/state/ai-tool' && grep -Fqx \"alias c='pi'\" '$REPAIR/home/.squarebox-ai-aliases'" \
	"a repaired Pi stays selected and Observed"

BROKEN="$TMP/broken"
run_case "$BROKEN" 1
assert_true "! grep -Fq 'npm uninstall' '$BROKEN/calls'" \
	"a failed mise install keeps the legacy npm global copy"
assert_true "[ \"\$(cat '$BROKEN/setup.rc')\" -ne 0 ]" \
	"a failed Pi repair is reported as a failure"
assert_true "! grep -Fq \"alias c='pi'\" '$BROKEN/home/.squarebox-ai-aliases'" \
	"a stale Pi shim never publishes an alias for an unusable command"

printf '1..%d\n' "$((PASS + FAIL))"
[ "$FAIL" -eq 0 ]
