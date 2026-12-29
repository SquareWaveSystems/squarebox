#!/usr/bin/env bash
# The Docker Sandboxes kit must allow every host that setup and updates contact.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
fail() { echo "not ok - $*" >&2; exit 1; }

hosts=$(sed -n '/^        allow:$/,/^  - type:/s/^          - "\(.*\)"$/\1/p' contrib/sbx/squarebox.yaml)
[ -n "$hosts" ] || fail "no allowed hosts found in contrib/sbx/squarebox.yaml"
[ -z "$(sort <<<"$hosts" | uniq -d)" ] || fail "the kit repeats a host"

while IFS= read -r host; do
	grep -qxF -- "$host" <<<"$hosts" || fail "$host is contacted by setup or update but the kit does not allow it"
done < <(grep -hoE 'https://[A-Za-z0-9.-]+' setup.sh scripts/squarebox-update.sh scripts/lib/tool-lib.sh \
	scripts/lib/tools.yaml | sed 's#https://##' | sort -u)
echo "ok - the sbx kit allows every host named by setup and update"
