#!/usr/bin/env bash
# squarebox-entrypoint — optional PUID/PGID remap for bind-mount ownership parity.
#
# Why: when squarebox runs as a long-lived server container (docker-compose,
# Unraid, a NAS), files it writes to bind-mounted host paths inherit the
# container user's uid/gid. Hosts rarely use 1000:1000 — Unraid shares are
# 99:100, other setups vary — so without a remap the host sees files owned by a
# phantom uid and other services can't touch them. linuxserver.io solved this
# with PUID/PGID; we mirror that convention.
#
# How: when started as root, remap the image's `dev` user to the requested
# PUID/PGID, fix ownership of the paths dev must write, then drop privileges to
# it via setpriv (util-linux — always present on Ubuntu, no gosu dependency).
# When already unprivileged — rootless Podman maps the container user to the
# host user, or the operator passed `--user` — there is nothing to remap, so we
# just exec the command as-is.
#
# Defaults are 1000:1000, i.e. exactly the image's baked `dev` user, so the
# common desktop install path is a no-op: the remap and chown are skipped
# entirely and behaviour is identical to a plain `USER dev` image.
set -euo pipefail

PUID="${PUID:-1000}"
PGID="${PGID:-1000}"

validate_id() {
	local name="$1" value="$2"
	if [[ ! "$value" =~ ^[0-9]+$ ]] || [ "${#value}" -gt 10 ] \
		|| [ "$((10#$value))" -lt 1 ] || [ "$((10#$value))" -gt 2147483647 ]; then
		echo "squarebox: $name must be an integer between 1 and 2147483647 (got '$value')" >&2
		exit 64
	fi
}

ensure_dev_home() {
	local passwd_entry current_home canonical_home=/home/dev
	if ! passwd_entry="$(getent passwd dev)"; then
		echo "squarebox: dev account is missing" >&2
		return 1
	fi
	IFS=: read -r _ _ _ _ _ current_home _ <<< "$passwd_entry"
	[ "$current_home" = "$canonical_home" ] && return 0

	if ! usermod -d "$canonical_home" dev; then
		echo "squarebox: failed to restore dev home to $canonical_home" >&2
		return 1
	fi
	case "$current_home" in
		/run/squarebox-usermod.*) rmdir "$current_home" 2>/dev/null || true ;;
	esac
}

remap_dev_uid() {
	local target_uid="$1" remap_home remap_status=0
	ensure_dev_home || return 1

	# GNU usermod automatically re-owns the account's current home when its UID
	# changes. Lifecycle adapters intentionally place read-only managed-file
	# binds below /home/dev, so that implicit traversal fails before our later
	# best-effort chown can run. Point passwd metadata at an ephemeral root-owned
	# directory only for the UID mutation, then restore the real Managed home.
	remap_home="$(mktemp -d /run/squarebox-usermod.XXXXXX)"
	if ! usermod -d "$remap_home" dev; then
		rmdir "$remap_home" 2>/dev/null || true
		return 1
	fi
	if usermod -o -u "$target_uid" dev; then
		remap_status=0
	else
		remap_status=$?
	fi
	if ! ensure_dev_home; then
		echo "squarebox: UID remap changed dev but its canonical home could not be restored" >&2
		return 1
	fi
	return "$remap_status"
}

selection_contains() {
	local file="$1" item="$2" value=""
	[ -f "$file" ] || return 1
	IFS= read -r value < "$file" || true
	[[ ",$value," == *",$item,"* ]]
}

validate_selection_state_dir() {
	local state="${SQUAREBOX_STATE_DIR:-/workspace/.squarebox}"
	local name path
	while [[ "$state" == */ && "$state" != / ]]; do state="${state%/}"; done
	if [ -L "$state" ]; then
		echo "squarebox: Selection state directory must not be a symlink: $state" >&2
		return 1
	fi
	if [ -e "$state" ] && [ ! -d "$state" ]; then
		echo "squarebox: Selection state path is not a directory: $state" >&2
		return 1
	fi
	for name in ai-tool editors editor-default nvim-lazyvim nvim-lazyvim-sha tuis multiplexer sdks shell; do
		path="$state/$name"
		if [ -L "$path" ]; then
			echo "squarebox: Selection state file must not be a symlink: $path" >&2
			return 1
		fi
		if [ -e "$path" ] && [ ! -f "$path" ]; then
			echo "squarebox: Selection state path is not a regular file: $path" >&2
			return 1
		fi
	done
}

# Container-tier packages live in the writable layer and disappear when a container is
# replaced, while their Selection lives in the Workspace. Ask setup to
# reconcile only when Observed state is missing or needs a managed migration.
# Mirrors setup.sh: Rex is observed only as the held vendor package, so an
# archive package of the same name (Debian's Perl Rex) is reconciled away.
rex_observed() {
	command -v rex >/dev/null 2>&1 \
		&& [ "$(dpkg-query -W -f='${Status}' rex 2>/dev/null || true)" = "hold ok installed" ]
}

box_reconcile_needed() {
	local state="${SQUAREBOX_STATE_DIR:-/workspace/.squarebox}"
	local managed_home="${SQUAREBOX_MANAGED_HOME:-/home/dev}"
	if selection_contains "$state/editors" nvim \
		&& [ "$(cat "$state/nvim-lazyvim" 2>/dev/null || true)" = true ]; then
		command -v cc >/dev/null 2>&1 || command -v gcc >/dev/null 2>&1 || return 0
	fi
	if selection_contains "$state/multiplexer" tmux; then
		command -v tmux >/dev/null 2>&1 || return 0
		[ -f "$managed_home/.config/tmux/tmux.conf" ] || return 0
		grep -Eq '^[[:space:]]*set(-option)?[[:space:]]+-g[[:space:]]+mouse[[:space:]]+(on|off)([[:space:]]|$)' \
			"$managed_home/.config/tmux/tmux.conf" || return 0
	fi
	if selection_contains "$state/multiplexer" rex; then
		rex_observed || return 0
	fi
	if selection_contains "$state/shell" zsh; then
		command -v zsh >/dev/null 2>&1 || return 0
		[ -f "$managed_home/.zshrc" ] || return 0
	fi
	if selection_contains "$state/shell" fish; then
		command -v fish >/dev/null 2>&1 || return 0
		[ -f "$managed_home/.config/fish/config.fish" ] || return 0
	fi
	if selection_contains "$state/shell" pwsh; then
		command -v pwsh >/dev/null 2>&1 || return 0
		[ -f "$managed_home/.config/powershell/profile.ps1" ] || return 0
	fi
	return 1
}

reconcile_box_as_current_user() {
	if box_reconcile_needed; then
		echo "squarebox: reconciling saved container-tier selections..."
		/usr/local/lib/squarebox/setup.sh --reconcile-box || {
			echo "squarebox: container-tier reconciliation failed; see diagnostics above" >&2
			return 1
		}
	fi
}

# /etc/machine-id lives in the disposable container filesystem and the image ships it
# empty, so packages that need one (systemd, pulled in by Rex) generate a random
# ID at every container-tier reconcile. Rex keeps its state, including the enrolled
# Tailscale node, per machine, so each replaced container looked like a new machine
# with a signed-out node (ADR 0012). Keep one ID per Managed home instead: write
# the saved ID to /etc/machine-id before reconciliation, or on first start
# adopt a valid existing ID (for example a host bind mount) or generate one,
# and save it. The saved file is read with -L first so root never follows a
# Managed-home symlink, and it is written through the privilege-drop prefix
# ("$@") so root never writes into the Managed home. An unwritable
# /etc/machine-id (a read-only bind mount) is kept as is. Never fails the container start.
machine_id_valid() {
	[[ "$1" =~ ^[0-9a-f]{32}$ ]] && [ "$1" != 00000000000000000000000000000000 ]
}

ensure_machine_id() {
	local managed_home="${SQUAREBOX_MANAGED_HOME:-/home/dev}"
	local saved_file="$managed_home/.squarebox-machine-id"
	local etc_file="${SQUAREBOX_MACHINE_ID_FILE:-/etc/machine-id}"
	local saved="" current="" id="" uuid="" save=true
	if [ -L "$saved_file" ]; then
		echo "squarebox: ignoring saved machine ID because it is a symlink: $saved_file" >&2
		save=false
	elif [ -f "$saved_file" ]; then
		IFS= read -r -n 64 saved < "$saved_file" || true
		if machine_id_valid "$saved"; then save=false; else saved=""; fi
	fi
	if [ -f "$etc_file" ]; then
		IFS= read -r -n 64 current < "$etc_file" || true
	fi
	if [ -n "$saved" ]; then
		id="$saved"
	elif machine_id_valid "$current"; then
		id="$current"
	else
		IFS= read -r uuid < /proc/sys/kernel/random/uuid || true
		id="${uuid//-/}"
		if ! machine_id_valid "$id"; then
			echo "squarebox: could not generate a machine ID; leaving $etc_file unchanged" >&2
			return 0
		fi
	fi
	if [ "$id" != "$current" ] && ! { printf '%s\n' "$id" > "$etc_file"; } 2>/dev/null; then
		echo "squarebox: $etc_file is not writable; keeping its machine ID" >&2
		save=false
	fi
	if $save && ! "$@" /bin/sh -c 'umask 022 && printf "%s\n" "$1" > "$2"' sh "$id" "$saved_file" 2>/dev/null; then
		echo "squarebox: could not save the machine ID to $saved_file" >&2
	fi
	return 0
}

# Rex is a session server for the Rex Mac/iOS apps (ADR 0012). When it is
# selected and observed, start the current user's personal server so clients
# can attach as soon as squarebox is up. Without the opt-in marker it listens only
# on its owner-only Unix socket below the Managed home. The marker adds
# --tailscale, which Rex must receive at every start (a restarted server reverts
# to its start flags); the enrolled tsnet identity persists in the Managed home.
# The marker is tested with -L first so root never follows a Managed-home
# symlink. An optional first line names the tailnet device; Rex has no other
# persistent hostname setting, so without it every start re-registers the node
# as Rex's default `rex`. Only one bounded line is read, and a name that is not
# a single DNS label is ignored with a warning (Tailscale stays on). A start
# failure is reported but never blocks squarebox.
rex_tailscale_hostname_valid() {
	[[ "$1" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$ ]]
}

rex_server_args() {
	local managed_home="${SQUAREBOX_MANAGED_HOME:-/home/dev}"
	local marker="$managed_home/.squarebox-rex-tailscale"
	local name=""
	REX_SERVER_ARGS=(server start --log-format text)
	if [ -L "$marker" ]; then
		echo "squarebox: ignoring Rex Tailscale marker because it is a symlink: $marker" >&2
	elif [ -f "$marker" ]; then
		REX_SERVER_ARGS+=(--tailscale)
		IFS= read -r -n 128 name < "$marker" || true
		name="${name#"${name%%[![:space:]]*}"}"
		name="${name%"${name##*[![:space:]]}"}"
		if [ -z "$name" ]; then
			:
		elif rex_tailscale_hostname_valid "$name"; then
			REX_SERVER_ARGS+=(--tailscale-hostname "$name")
		else
			echo "squarebox: ignoring Rex Tailscale device name in $marker: not a single DNS label (letters, digits, hyphens; at most 63)" >&2
		fi
	fi
}

rex_server_wanted() {
	local state="${SQUAREBOX_STATE_DIR:-/workspace/.squarebox}"
	selection_contains "$state/multiplexer" rex && rex_observed
}

start_rex_server() {
	rex_server_wanted || return 0
	rex_server_args
	if ! "$@" rex "${REX_SERVER_ARGS[@]}" >/dev/null 2>&1; then
		echo "squarebox: Rex server failed to start; run 'rex server start' to see why" >&2
	fi
	return 0
}

# Tests source the pure selection/validation helpers without performing user
# remapping or exec. Production never sets this variable.
if [ "${SQUAREBOX_ENTRYPOINT_FUNCTIONS_ONLY:-}" = "1" ]; then
	return 0 2>/dev/null || exit 0
fi

validate_selection_state_dir || exit 1
validate_id PUID "$PUID"
validate_id PGID "$PGID"
# Strip leading zeroes after validation so usermod/groupmod receive canonical
# decimal values rather than values that other tools may interpret as octal.
PUID="$((10#$PUID))"
PGID="$((10#$PGID))"

if [ "$(id -u)" = "0" ]; then
	# Repair an interrupted prior remap before checking whether the numeric UID
	# already matches. This makes a failed home-restoration attempt self-healing
	# on the next container start instead of preserving an ephemeral passwd home.
	ensure_dev_home
	cur_uid="$(id -u dev)"
	cur_gid="$(id -g dev)"

	# -o permits a non-unique id (e.g. a PUID that collides with an existing
	# account). groupmod before usermod so the gid exists when usermod runs.
	if [ "$PGID" != "$cur_gid" ]; then
		groupmod -o -g "$PGID" dev
	fi
	if [ "$PUID" != "$cur_uid" ]; then
		remap_dev_uid "$PUID"
	fi

	# Re-own the paths dev owns only when the ids actually changed. /etc/passwd
	# is in the container's writable layer, so on a create-once-start-many
	# container (squarebox's model) this fires only on the first start after a
	# change — subsequent starts see cur == requested and skip the costly chown.
	if [ "$PUID" != "$cur_uid" ] || [ "$PGID" != "$cur_gid" ]; then
		# Best-effort: /home/dev may be a large named volume; never fail boot on it.
		chown -R "$PUID:$PGID" /home/dev 2>/dev/null || true
		chown "$PUID:$PGID" /workspace 2>/dev/null || true
	fi

	# Re-seed image-managed dotfiles over the (volume-shadowed) home so image
	# updates reach upgraded containers — issue #89. Done as root, before the
	# privilege drop, so refreshed files can be chowned to the resolved dev user.
	/usr/local/lib/squarebox/refresh-dotfiles.sh "$PUID:$PGID"

	# Before reconciliation, so packages installed there keep this ID.
	ensure_machine_id setpriv --reuid "$PUID" --regid "$PGID" --init-groups --

	if box_reconcile_needed; then
		echo "squarebox: reconciling saved container-tier selections..."
		setpriv --reuid "$PUID" --regid "$PGID" --init-groups -- \
			/usr/bin/env HOME=/home/dev USER=dev \
			/usr/local/lib/squarebox/setup.sh --reconcile-box || {
				echo "squarebox: container-tier reconciliation failed; see diagnostics above" >&2
				exit 1
			}
	fi

	start_rex_server setpriv --reuid "$PUID" --regid "$PGID" --init-groups -- \
		/usr/bin/env HOME=/home/dev USER=dev

	# Drop to dev. --init-groups picks up dev's supplementary groups; numeric
	# ids resolve back to the (now-remapped) dev passwd entry.
	exec setpriv --reuid "$PUID" --regid "$PGID" --init-groups -- "$@"
fi

# Already unprivileged (rootless Podman, or --user override): run as-is, but
# still refresh managed dotfiles (owned by the running user; no chown needed).
/usr/local/lib/squarebox/refresh-dotfiles.sh
reconcile_box_as_current_user
start_rex_server
exec "$@"
