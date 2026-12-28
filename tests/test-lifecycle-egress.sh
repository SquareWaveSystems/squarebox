#!/usr/bin/env bash
# Lifecycle of the egress proxy and its networks, against a mock runtime.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/home" "$TMP/rt"/{c,n,v}
export SOURCE_ROOT="$ROOT" RT="$TMP/rt"

cat >"$TMP/bin/git" <<'MOCK'
#!/usr/bin/env bash
set -e
case "$1" in
  clone) target="${@: -1}"; mkdir -p "$target/.git" "$target/dotfiles"
    cp -r "$SOURCE_ROOT/install.sh" "$SOURCE_ROOT/uninstall.sh" "$SOURCE_ROOT/egress" "$target/"
    : >"$target/dotfiles/bashrc"; : >"$target/starship.toml" ;;
  hash-object) exec /usr/bin/git "$@" ;;
  config) if [ "$2" = --file ] && [ $# -lt 5 ]; then sed -n "s/^$4=//p" "$3" 2>/dev/null | tail -1
    elif [ "$2" = --file ]; then printf '%s=%s\n' "$4" "$5" >>"$3"; else echo Test; fi ;;
  -C) case "$3" in
      remote) echo https://github.com/SquareWaveSystems/squarebox.git ;;
      rev-parse) echo aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ;;
      describe) echo v1.1.0 ;;
      hash-object) shift 2; exec /usr/bin/git "$@" ;;
    esac ;;
esac
MOCK
# Objects are files named after the resource and holding its owner label.
cat >"$TMP/bin/docker" <<'MOCK'
#!/usr/bin/env bash
set -e
printf '%s\n' "$*" >>"$RT/calls"
last="${@: -1}"
label() { local owner=''; while [ $# -gt 0 ]; do case "$1" in io.squarebox.install-id=*) owner="${1#*=}" ;; esac; shift; done; printf '%s' "$owner"; }
case "$1 ${2:-}" in
  info*) echo ok ;;
  build*|tag*) touch "$RT/image" ;;
  rmi*) rm "$RT/image" ;;
  "image inspect") [ -f "$RT/image" ]; echo sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc ;;
  "volume inspect") [ -f "$RT/v/$last" ]; cat "$RT/v/$last" ;;
  "volume create") label "$@" >"$RT/v/$last" ;;
  "volume rm") rm "$RT/v/$last" ;;
  "network inspect") [ -f "$RT/n/$last" ]; if [[ "$*" == *Internal* ]]; then echo true; else cat "$RT/n/$last"; fi ;;
  "network create") if [ "${MOCK_OLD_DOCKER:-0}" = 1 ] && [[ "$*" == *gateway_mode* ]]; then exit 1; fi; label "$@" >"$RT/n/$last" ;;
  "network rm") rm "$RT/n/$last" ;;
  "network connect") [ -f "$RT/n/$3" ] && [ -f "$RT/c/$4" ] ;;
  "container inspect") [ -f "$RT/c/$last" ]; echo '{}' ;;
  inspect*) [ -f "$RT/c/$last" ]; if [[ "$*" == *Labels* ]]; then cat "$RT/c/$last"; else echo true; fi ;;
  create*) name=''; args=("$@"); for ((i=0; i<$#; i++)); do [ "${args[i]}" != --name ] || name="${args[i+1]}"; done; label "$@" >"$RT/c/$name" ;;
  rename*) mv "$RT/c/$2" "$RT/c/$3" ;;
  rm*) rm "$RT/c/$last" ;;
  start*|stop*|logs*) [ -f "$RT/c/$last" ] ;;
  exec*) [[ "$*" != *-check* ]] || [ "${FAIL_PROXY:-0}" != 1 ] ;;
  *) echo "unexpected docker command: $*" >&2; exit 2 ;;
esac
MOCK
printf '#!/bin/sh\nexit 0\n' >"$TMP/bin/sleep"
chmod +x "$TMP/bin/"*

export PATH="$TMP/bin:$PATH" HOME="$TMP/home" SHELL=/bin/bash SQUAREBOX_RUNTIME=docker SQUAREBOX_DIR="$TMP/home/sb"
unset SQUAREBOX_EGRESS SSH_AUTH_SOCK
STATE="$SQUAREBOX_DIR/.squarebox/install-state"; LIST="$SQUAREBOX_DIR/.squarebox/egress-allowlist"
install() { : >"$RT/calls"; env "$@" "$ROOT/install.sh" --edge </dev/null >"$TMP/out" 2>&1; }
fail() { echo "not ok - $*" >&2; cat "$TMP/out" >&2; exit 1; }
objects() { (cd "$RT" && ls c n | tr '\n' ' '); }
ON='c: squarebox squarebox-egress  n: squarebox-egress-inner squarebox-egress-outer '
OFF='c: squarebox  n: '
box_create() { grep '^create -it' "$RT/calls"; }

rc=0; install SQUAREBOX_EGRESS=closed || rc=$?
[ "$rc" = 64 ] && [ ! -e "$SQUAREBOX_DIR" ] || fail "an invalid mode must fail before any change"
echo "ok - an invalid mode fails before any change"

install A=1 || fail "default install"
[ "$(objects)" = "$OFF" ] && grep -qx EGRESS=open "$STATE" || fail "default install must not filter: $(objects)"
! box_create | grep -qE -- '--network|_PROXY|--dns' || fail "open mode changed the container"
echo "ok - the default install is unfiltered and creates no egress resources"

install SQUAREBOX_EGRESS=allowlist || fail "switch to allowlist"
[ "$(objects)" = "$ON" ] && grep -qx EGRESS=allowlist "$STATE" || fail "allowlist resources: $(objects)"
box_create | grep -qF -- '--network squarebox-egress-inner' || fail "container is not on the inner network"
! box_create | grep -qE -- 'egress-outer|egress-allowlist' || fail "container can reach the outer network or the policy"
grep '^network create' "$RT/calls" | grep -F squarebox-egress-inner | grep -qF -- --internal || fail "inner network is not internal"
[ -f "$LIST" ] || fail "no operator allowlist was seeded"
echo "ok - allowlist mode puts the container behind the proxy only"

echo keep.example.com >>"$LIST"
install A=1 || fail "rebuild"
[ "$(objects)" = "$ON" ] && grep -qx EGRESS=allowlist "$STATE" && grep -qx keep.example.com "$LIST" || fail "rebuild lost the mode or list"
grep -q -- '-mode allowlist' "$RT/calls" || fail "rebuild changed the proxy mode"
echo "ok - a rebuild keeps the recorded mode and the operator list"

cp "$STATE" "$TMP/before"
for point in egress-start candidate-create candidate-promoted; do
	! install SQUAREBOX_EGRESS=audit SQUAREBOX_FAIL_AT=$point || fail "$point did not fail"
	[ "$(objects)" = "$ON" ] && cmp -s "$STATE" "$TMP/before" || fail "$point left $(objects)"
	grep -qx 'start squarebox-egress' "$RT/calls" || fail "$point did not restart the prior proxy"
done
! install FAIL_PROXY=1 || fail "an unhealthy proxy was promoted"
[ "$(objects)" = "$ON" ] || fail "an unhealthy proxy left $(objects)"
echo "ok - failures restore the prior container, proxy, and state"

printf foreign-install >"$RT/n/squarebox-egress-inner"
! install A=1 || fail "a foreign network was used"
[ "$(cat "$RT/n/squarebox-egress-inner")" = foreign-install ] || fail "a foreign network was changed"
sed -n 's/^INSTALL_ID=//p' "$STATE" | tr -d '\n' >"$RT/n/squarebox-egress-inner"
echo "ok - a network owned by another install is refused"

install SQUAREBOX_EGRESS=open || fail "switch to open"
[ "$(objects)" = "$OFF" ] && [ -f "$LIST" ] || fail "open mode left $(objects)"
echo "ok - returning to open removes the proxy and networks and keeps the operator list"

! install SQUAREBOX_EGRESS=allowlist SQUAREBOX_FAIL_AT=candidate-promoted || fail "injected failure"
[ "$(objects)" = "$OFF" ] || fail "a failed first switch left $(objects)"
echo "ok - a failed first switch removes the new proxy and networks"

install SQUAREBOX_EGRESS=allowlist MOCK_OLD_DOCKER=1 || fail "older Docker"
grep -q 'cannot isolate the network gateway' "$TMP/out" || fail "no gateway warning"
echo "ok - a runtime without isolated gateways warns"

"$SQUAREBOX_DIR/uninstall.sh" --yes >"$TMP/out" 2>&1 || fail uninstall
[ "$(objects)" = 'c:  n: ' ] || fail "uninstall left $(objects)"
echo "ok - uninstall removes the proxy and networks"
