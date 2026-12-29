#!/usr/bin/env bash
# Prove that egress filtering is enforced on a real Docker engine (ADR 0013).
#   scripts/egress-test.sh IMAGE
# Builds the same topology and uses the same flags as docker-compose.egress.yml.
set -euo pipefail

IMAGE="${1:?usage: egress-test.sh IMAGE}"
PREFIX="sqrbx-egress-test-$$"
BINARY=/usr/local/lib/squarebox/egress/egress-proxy
TMP=$(mktemp -d)
cleanup() {
	docker rm -f "$PREFIX" "$PREFIX-proxy" >/dev/null 2>&1 || true
	docker network rm "$PREFIX-inner" "$PREFIX-outer" >/dev/null 2>&1 || true
	rm -rf "$TMP"
}
trap cleanup EXIT
fail() {
	echo "not ok - $*" >&2
	docker logs "$PREFIX-proxy" >&2 || true
	exit 1
}
pass() { echo "ok - $*"; }

start_proxy() {
	docker rm -f "$PREFIX-proxy" >/dev/null 2>&1 || true
	docker create --name "$PREFIX-proxy" --network "$PREFIX-inner" --network-alias squarebox-egress \
		--user 65534:65534 --cap-drop=ALL --security-opt no-new-privileges --read-only --pids-limit=512 \
		-v "$TMP/allowlist:/etc/squarebox-egress-allowlist:ro" \
		--entrypoint "$BINARY" "$IMAGE" -mode "$1" -operator-list /etc/squarebox-egress-allowlist >/dev/null
	docker network connect "$PREFIX-outer" "$PREFIX-proxy"
	docker start "$PREFIX-proxy" >/dev/null
	for _ in {1..20}; do
		docker exec "$PREFIX-proxy" "$BINARY" -check >/dev/null 2>&1 && return 0
		sleep 0.5
	done
	return 1
}
in_box() { docker exec -u dev "$PREFIX" "$@"; }
# The proxy's own answer to CONNECT: 200 means allowed, 403 means refused.
connect_status() {
	in_box curl -sS -o /dev/null --max-time 20 -w '%{http_connect}' "https://$1/" 2>/dev/null || true
}
http_status() {
	in_box curl -sS -o /dev/null --max-time 20 -w '%{http_code}' "$1" 2>/dev/null || true
}

chmod 755 "$TMP"; : >"$TMP/allowlist"; chmod 644 "$TMP/allowlist"
docker network create --internal --opt com.docker.network.bridge.gateway_mode_ipv4=isolated "$PREFIX-inner" >/dev/null
docker network create "$PREFIX-outer" >/dev/null
start_proxy allowlist || fail "proxy did not start"
docker run -d --name "$PREFIX" --network "$PREFIX-inner" --dns 127.0.0.1 \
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

docker logs "$PREFIX-proxy" 2>&1 | grep -q ' DENY CONNECT example.com port=443' || fail "the refusal was not logged"
pass "refusals are logged outside the container"

printf 'example.com\n' >"$TMP/allowlist"
docker restart "$PREFIX-proxy" >/dev/null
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
docker logs "$PREFIX-proxy" 2>&1 | grep -Eq '(WOULD-DENY|ERROR) CONNECT example.com' || fail "audit mode did not log the would-be refusal"
pass "audit mode allows and logs unlisted hosts, and still refuses the metadata address"
