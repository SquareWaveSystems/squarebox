#!/usr/bin/env bash
# Prove that egress filtering is enforced on a real runtime (ADR 0013).
#   scripts/egress-test.sh IMAGE [docker|podman]
# Builds the same topology and uses the same flags as the lifecycle adapters.
set -euo pipefail

IMAGE="${1:?usage: egress-test.sh IMAGE [docker|podman]}"
RUNTIME="${2:-docker}"
PREFIX="sqrbx-egress-test-$$"
BINARY=/usr/local/lib/squarebox/egress/egress-proxy
TMP=$(mktemp -d)
cleanup() {
	"$RUNTIME" rm -f "$PREFIX" "$PREFIX-proxy" >/dev/null 2>&1 || true
	"$RUNTIME" network rm "$PREFIX-inner" "$PREFIX-outer" >/dev/null 2>&1 || true
	rm -rf "$TMP"
}
trap cleanup EXIT
fail() {
	echo "not ok - $*" >&2
	"$RUNTIME" logs "$PREFIX-proxy" >&2 || true
	exit 1
}
pass() { echo "ok - $*"; }

box=(); proxy=(); inner=(--internal)
if [ "$RUNTIME" = podman ]; then
	box=(--security-opt label=disable "--userns=keep-id:uid=1000,gid=1000")
	proxy=(--security-opt label=disable)
else
	box=(--dns 127.0.0.1)
	inner+=(--opt com.docker.network.bridge.gateway_mode_ipv4=isolated)
fi

start_proxy() {
	"$RUNTIME" rm -f "$PREFIX-proxy" >/dev/null 2>&1 || true
	"$RUNTIME" create --name "$PREFIX-proxy" --network "$PREFIX-inner" --network-alias squarebox-egress \
		--user 65534:65534 --cap-drop=ALL --security-opt no-new-privileges --read-only --pids-limit=512 \
		${proxy[@]+"${proxy[@]}"} -v "$TMP/allowlist:/etc/squarebox-egress-allowlist:ro" \
		--entrypoint "$BINARY" "$IMAGE" -mode "$1" -operator-list /etc/squarebox-egress-allowlist >/dev/null
	"$RUNTIME" network connect "$PREFIX-outer" "$PREFIX-proxy"
	"$RUNTIME" start "$PREFIX-proxy" >/dev/null
	for _ in {1..20}; do
		"$RUNTIME" exec "$PREFIX-proxy" "$BINARY" -check >/dev/null 2>&1 && return 0
		sleep 0.5
	done
	return 1
}
in_box() { "$RUNTIME" exec -u dev "$PREFIX" "$@"; }
# The proxy's own answer to CONNECT: 200 means allowed, 403 means refused.
connect_status() {
	in_box curl -sS -o /dev/null --max-time 20 -w '%{http_connect}' "https://$1/" 2>/dev/null || true
}
http_status() {
	in_box curl -sS -o /dev/null --max-time 20 -w '%{http_code}' "$1" 2>/dev/null || true
}

chmod 755 "$TMP"; : >"$TMP/allowlist"; chmod 644 "$TMP/allowlist"
"$RUNTIME" network create "${inner[@]}" "$PREFIX-inner" >/dev/null
"$RUNTIME" network create "$PREFIX-outer" >/dev/null
start_proxy allowlist || fail "proxy did not start"
"$RUNTIME" run -d --name "$PREFIX" --network "$PREFIX-inner" "${box[@]}" \
	-e HTTP_PROXY=http://squarebox-egress:3128 -e HTTPS_PROXY=http://squarebox-egress:3128 \
	-e http_proxy=http://squarebox-egress:3128 -e https_proxy=http://squarebox-egress:3128 \
	--entrypoint sleep "$IMAGE" infinity >/dev/null

[ "$(connect_status github.com)" = 200 ] || fail "a default host was not reachable through the proxy"
pass "a default host is reachable through the proxy"
[ "$(connect_status example.com)" = 403 ] || fail "an unlisted host was not refused"
pass "an unlisted host is refused"
[ "$(http_status http://169.254.169.254/)" = 403 ] || fail "the metadata address was not refused"
pass "the cloud metadata address is refused"

# Bypassing the proxy must fail for each kind of traffic.
if in_box curl -sS --noproxy '*' --max-time 5 -o /dev/null https://github.com/ 2>/dev/null; then fail "direct HTTPS by name worked"; fi
if in_box curl -sSk --noproxy '*' --max-time 5 -o /dev/null https://1.1.1.1/ 2>/dev/null; then fail "direct HTTPS by address worked"; fi
if in_box timeout 5 bash -c 'exec 3<>/dev/tcp/1.1.1.1/53' 2>/dev/null; then fail "direct TCP worked"; fi
if in_box timeout 5 getent ahostsv4 github.com >/dev/null 2>&1; then fail "an external DNS lookup worked"; fi
pass "direct HTTPS, direct TCP, and external DNS all fail"

"$RUNTIME" logs "$PREFIX-proxy" 2>&1 | grep -q ' DENY CONNECT example.com port=443' || fail "the refusal was not logged"
pass "refusals are logged outside the container"

printf 'example.com\n' >"$TMP/allowlist"
"$RUNTIME" restart "$PREFIX-proxy" >/dev/null
for _ in {1..20}; do [ "$(connect_status example.com)" = 403 ] || break; sleep 0.5; done
[ "$(connect_status example.com)" != 403 ] || fail "an operator entry had no effect after a restart"
pass "an operator entry takes effect after a restart"

printf 'https://example.com\n' >"$TMP/allowlist"
if start_proxy allowlist; then fail "a malformed allowlist was accepted"; fi
[ "$(connect_status github.com)" != 200 ] || fail "squarebox reached the network without a proxy"
pass "a malformed allowlist stops the proxy and leaves squarebox offline"

: >"$TMP/allowlist"
start_proxy audit || fail "the audit proxy did not start"
[ "$(connect_status example.com)" != 403 ] || fail "audit mode refused an unlisted host"
[ "$(http_status http://169.254.169.254/)" = 403 ] || fail "audit mode allowed the metadata address"
"$RUNTIME" logs "$PREFIX-proxy" 2>&1 | grep -Eq '(WOULD-DENY|ERROR) CONNECT example.com' || fail "audit mode did not log the would-be refusal"
pass "audit mode allows and logs unlisted hosts, and still refuses the metadata address"
