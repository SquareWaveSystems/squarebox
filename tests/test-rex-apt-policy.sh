#!/usr/bin/env bash
# Static policy (ADR 0012): Rex is fetched from the vendor's signed APT
# repository through a private APT configuration. The signing key is pinned by
# full primary-key fingerprint and verified before APT may trust it, the
# repository is never added to squarebox's system sources, and nothing may
# weaken APT's signature or hash checks.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SETUP="$ROOT/setup.sh"
LIB="$ROOT/scripts/lib/tool-lib.sh"

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

value_of() {
	sed -n "s/^$1=\"\\([^\"]*\\)\".*/\\1/p" "$LIB"
}

[ "$(grep -c '^SB_REX_KEY_FINGERPRINTS=' "$LIB")" -eq 1 ] \
	|| fail "SB_REX_KEY_FINGERPRINTS must be declared exactly once"
read -r -a fingerprints <<<"$(value_of SB_REX_KEY_FINGERPRINTS)"
[ "${#fingerprints[@]}" -ge 1 ] || fail "SB_REX_KEY_FINGERPRINTS is empty"
for fpr in "${fingerprints[@]}"; do
	[[ "$fpr" =~ ^[0-9A-F]{40}$ ]] || fail "Rex fingerprint '$fpr' is not a 40-hex upper-case fingerprint"
done
[ "$(printf '%s\n' "${fingerprints[@]}" | sort -u | wc -l)" -eq "${#fingerprints[@]}" ] \
	|| fail "SB_REX_KEY_FINGERPRINTS contains duplicates"

for var in SB_REX_APT_URL SB_REX_KEY_URL; do
	[[ "$(value_of "$var")" == https://* ]] || fail "$var must be an https URL"
done
[ "$(value_of SB_REX_APT_SUITE)" = stable ] || fail "Rex must install from the stable suite"

# Extract each function body and check ordering inside it.
body_of() { awk -v start="$1" 'index($0, start) == 1 {on=1} on{print} on && /^[})]/{exit}' "$LIB"; }
index=$(body_of '_sb_rex_index() {')
installer=$(body_of 'sb_rex_install() (')
[ -n "$index" ] && [ -n "$installer" ] || fail "tool-lib.sh does not define the Rex index and install functions"
line() { printf '%s\n' "$1" | grep -nF -- "$2" | head -n1 | cut -d: -f1 || true; }
verify=$(line "$index" 'sb_verify_apt_key Rex "$work/rex.asc" "$SB_REX_KEY_FINGERPRINTS"')
dearmor=$(line "$index" '--dearmor')
source_list=$(line "$index" 'signed-by=')
update=$(line "$index" '-qq update')
refresh=$(line "$installer" '_sb_rex_index "$work" || exit 1')
download=$(line "$installer" '-qq download rex')
extract=$(line "$installer" 'dpkg-deb -x')
runs=$(line "$installer" '"$staged" version')
promote=$(line "$installer" 'mv -fT -- "$staged" "$bin/rex"')
for name in verify dearmor source_list update refresh download extract runs promote; do
	[ -n "${!name}" ] || fail "the Rex installer is missing its $name step"
done
[ "$verify" -lt "$dearmor" ] && [ "$dearmor" -lt "$source_list" ] && [ "$source_list" -lt "$update" ] \
	|| fail "the Rex key must be fingerprint-verified before it becomes an APT signer"
[ "$refresh" -lt "$download" ] && [ "$download" -lt "$extract" ] \
	|| fail "Rex must authenticate its index and download before extracting"
[ "$extract" -lt "$runs" ] && [ "$runs" -lt "$promote" ] \
	|| fail "a new Rex must run before it replaces the installed one"
printf '%s\n' "$installer" | grep -Eq 'sudo|apt_install|dpkg (-i|--install)|apt-get [^|]*install' \
	&& fail "Rex must be installed in the Managed home, not as a system package"
# The fingerprint rule itself is shared with the image build and checked by
# test-apt-key-policy.sh; there must be no second copy.
[ "$(cat "$SETUP" "$LIB" | grep -Fc 'awk -F: '"'"'$1 == "pub"')" -eq 1 ] \
	|| fail "the APT key fingerprint rule must exist once, in sb_verify_apt_key"

# APT must stay confined to private state and secure defaults.
for opt in 'Dir::Etc::SourceList=$work/' 'Dir::Etc::SourceParts=$work/' 'Dir::State::Lists=$work/' \
	'Dir::State::status=$work/' 'Dir::Cache=$work/' 'Acquire::AllowInsecureRepositories=false' \
	'Acquire::AllowDowngradeToInsecureRepositories=false' 'APT::Get::AllowUnauthenticated=false'; do
	printf '%s\n' "$index" | grep -Fq -- "$opt" || fail "Rex APT configuration lacks $opt"
done
if grep -Eq 'trusted=yes|allow-unauthenticated|AllowUnauthenticated=(true|1)|AllowInsecureRepositories=(true|1)' "$SETUP" "$LIB"; then
	fail "the Rex installer weakens APT authentication"
fi
if grep -Eq '/etc/apt/(sources\.list|keyrings|trusted\.gpg)' "$SETUP" "$LIB"; then
	fail "setup must not add third-party sources or keys to squarebox's system APT configuration"
fi
if grep -Eq 'curl[^|]*(\.gpg|\.asc|keyring)[^|]*\|' "$SETUP" "$LIB"; then
	fail "an APT key is piped from curl without fingerprint verification"
fi

echo "PASS: Rex is fetched through a private, fingerprint-pinned, signature-verified APT configuration"
