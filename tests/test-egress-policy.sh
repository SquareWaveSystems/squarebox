#!/usr/bin/env bash
# Static contracts for egress filtering (ADR 0013). scripts/egress-test.sh
# proves enforcement on a real runtime.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
fail() { echo "not ok - $*" >&2; exit 1; }

hosts=$(sed 's/#.*//; s/[[:space:]]//g; /^$/d' egress/default-allowlist)
[ -z "$(sort <<<"$hosts" | uniq -d)" ] || fail "the default allowlist repeats a host"
listed() { grep -qxF -- "$1" <<<"$hosts"; }

while IFS= read -r host; do
	listed "$host" || fail "$host is contacted by setup or update but is not on the default allowlist"
done < <(grep -hoE 'https://[A-Za-z0-9.-]+' setup.sh scripts/squarebox-update.sh scripts/lib/tool-lib.sh \
	scripts/lib/tools.yaml | sed 's#https://##' | sort -u)
echo "ok - the default allowlist covers every host named by setup and update"

kit=$(sed -n '/^        allow:$/,/^  - type:/s/^          - "\(.*\)"$/\1/p' contrib/sbx/squarebox.yaml)
[ "$kit" = "$hosts" ] || fail "contrib/sbx/squarebox.yaml differs from egress/default-allowlist"
echo "ok - the sbx kit allows the same hosts"

[ -z "$(sed 's/#.*//; /^[[:space:]]*$/d' egress/allowlist.example)" ] || fail "the example operator list allows a host"
grep -Eq '^FROM golang:[^ ]+@sha256:[0-9a-f]{64} AS egress-source$' Dockerfile || fail "the proxy build stage is not digest-pinned"
echo "ok - the example list is empty and the proxy build stage is pinned"

# Each surface must keep the proxy as the only route out and out of reach.
for file in install.sh install.ps1 docker-compose.egress.yml; do
	for contract in gateway_mode_ipv4 squarebox-egress:3128 NODE_USE_ENV_PROXY 65534:65534 /etc/squarebox-egress-allowlist; do
		grep -qF -- "$contract" "$file" || fail "$file does not declare $contract"
	done
done
grep -qx '    internal: true' docker-compose.egress.yml || fail "the Compose inner network is not internal"
echo "ok - every surface declares the same proxy contract"

if command -v go >/dev/null 2>&1; then
	(cd egress && GOTOOLCHAIN=local go test ./... >/dev/null) || fail "egress proxy tests failed"
	echo "ok - egress proxy tests pass"
else
	echo "ok - egress proxy tests (SKIP: go unavailable; the image build runs them)"
fi
