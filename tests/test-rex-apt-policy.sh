#!/usr/bin/env bash
# Static policy (ADR 0012): Rex is fetched from the vendor's signed APT
# repository through a private APT configuration. The signing key is pinned by
# full primary-key fingerprint and verified before APT may trust it, the
# repository is never added to squarebox's system sources, and nothing may
# weaken APT's signature or hash checks.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SETUP="$ROOT/setup.sh"

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

value_of() {
	sed -n "s/^$1=\"\\([^\"]*\\)\"\$/\\1/p" "$SETUP"
}

[ "$(grep -c '^SB_REX_KEY_FINGERPRINTS=' "$SETUP")" -eq 1 ] \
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

# Extract the installer body and check ordering inside it.
body=$(awk '/^_install_rex_inner\(\) \{/{on=1} on{print} on && /^}/{exit}' "$SETUP")
[ -n "$body" ] || fail "setup.sh does not define _install_rex_inner"
line() { printf '%s\n' "$body" | grep -nF -- "$1" | head -n1 | cut -d: -f1 || true; }
verify=$(line 'sb_verify_apt_key Rex "$work/rex.asc" "$SB_REX_KEY_FINGERPRINTS"')
dearmor=$(line '--dearmor')
source_list=$(line 'signed-by=')
update=$(line '-qq update')
download=$(line '-qq download rex')
install=$(line 'apt_install --allow-downgrades "$deb"')
hold=$(line 'apt-mark hold rex')
for name in verify dearmor source_list update download install hold; do
	[ -n "${!name}" ] || fail "_install_rex_inner is missing its $name step"
done
[ "$verify" -lt "$dearmor" ] && [ "$dearmor" -lt "$source_list" ] \
	|| fail "the Rex key must be fingerprint-verified before it becomes an APT signer"
[ "$source_list" -lt "$update" ] && [ "$update" -lt "$download" ] && [ "$download" -lt "$install" ] \
	|| fail "Rex must authenticate its index and download before installing"
[ "$install" -lt "$hold" ] || fail "Rex must be held against same-named archive packages after install"
# The fingerprint rule itself is shared with the image build and checked by
# test-apt-key-policy.sh; setup must not carry a private copy.
grep -Fq 'awk -F: '"'"'$1 == "pub"' "$SETUP" \
	&& fail "setup.sh duplicates the APT key fingerprint rule instead of using sb_verify_apt_key"

# APT must stay confined to private state and secure defaults.
for opt in 'Dir::Etc::SourceList=$work/' 'Dir::Etc::SourceParts=$work/' 'Dir::State::Lists=$work/' \
	'Dir::Cache=$work/' 'Acquire::AllowInsecureRepositories=false' \
	'Acquire::AllowDowngradeToInsecureRepositories=false' 'APT::Get::AllowUnauthenticated=false'; do
	printf '%s\n' "$body" | grep -Fq -- "$opt" || fail "Rex APT configuration lacks $opt"
done
if grep -Eq 'trusted=yes|allow-unauthenticated|AllowUnauthenticated=(true|1)|AllowInsecureRepositories=(true|1)' "$SETUP"; then
	fail "setup.sh weakens APT authentication"
fi
if grep -Eq '/etc/apt/(sources\.list|keyrings|trusted\.gpg)' "$SETUP"; then
	fail "setup.sh must not add third-party sources or keys to squarebox's system APT configuration"
fi
if grep -Eq 'curl[^|]*(\.gpg|\.asc|keyring)[^|]*\|' "$SETUP"; then
	fail "an APT key is piped from curl without fingerprint verification"
fi

echo "PASS: Rex is fetched through a private, fingerprint-pinned, signature-verified APT configuration"
