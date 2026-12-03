#!/usr/bin/env bash
# Face authentication for sudo via Howdy, with password fallback.
#
# Usage (as root):
#   ./setup.sh config    apply our overrides to /etc/howdy/config.ini
#   ./setup.sh enable    add pam_howdy.so to /etc/pam.d/sudo
#   ./setup.sh disable   remove pam_howdy.so from /etc/pam.d/sudo
#   ./setup.sh status    show current PAM and config state
set -euo pipefail

HOWDY_CONF=/etc/howdy/config.ini
PAM_SUDO=/etc/pam.d/sudo
PAM_LINE=$'auth\t\tsufficient\tpam_howdy.so'
CAMERA=/dev/v4l/by-id/usb-Generic_NYK_NEMESIS_202001010001-video-index0

# key=value pairs written into config.ini (each key is unique in the file)
OVERRIDES=(
	"device_path=$CAMERA"
	"frame_width=640"
	"frame_height=480"
	"timeout=4"
	"certainty=3.5"
	"dark_threshold=60"
	"detection_notice=true"
	"timeout_notice=true"
	"abort_if_ssh=true"
	"abort_if_lid_closed=true"
	"workaround=off"
)

die() { echo "error: $*" >&2; exit 1; }
need_root() { [[ $EUID -eq 0 ]] || die "run as root (sudo $0 $1)"; }

cmd_config() {
	need_root config
	[[ -f $HOWDY_CONF ]] || die "$HOWDY_CONF not found, install howdy first (pkg/howdy)"
	[[ -e $CAMERA ]] || echo "warning: $CAMERA not present right now" >&2
	cp -a "$HOWDY_CONF" "$HOWDY_CONF.bak.$(date +%Y%m%d%H%M%S)"
	local kv key val
	for kv in "${OVERRIDES[@]}"; do
		key=${kv%%=*}
		val=${kv#*=}
		grep -qE "^${key}[[:space:]]*=" "$HOWDY_CONF" || die "key '$key' not found in $HOWDY_CONF"
		sed -i -E "s|^${key}[[:space:]]*=.*|${key} = ${val}|" "$HOWDY_CONF"
		echo "set $key = $val"
	done
}

cmd_enable() {
	need_root enable
	[[ -e /usr/lib/security/pam_howdy.so ]] || die "pam_howdy.so not installed"
	if grep -qE '^[^#]*pam_howdy\.so' "$PAM_SUDO"; then
		echo "already enabled in $PAM_SUDO"
		return
	fi
	cp -a "$PAM_SUDO" "$PAM_SUDO.bak.$(date +%Y%m%d%H%M%S)"
	# insert before the first auth line so a face match short-circuits the password
	awk -v line="$PAM_LINE" '
		!done && /^[[:space:]]*auth[[:space:]]/ { print line; done=1 }
		{ print }
	' "$PAM_SUDO" > "$PAM_SUDO.new"
	grep -q 'pam_howdy\.so' "$PAM_SUDO.new" || { rm -f "$PAM_SUDO.new"; die "no auth line found in $PAM_SUDO"; }
	chmod --reference="$PAM_SUDO" "$PAM_SUDO.new"
	mv "$PAM_SUDO.new" "$PAM_SUDO"
	echo "enabled. $PAM_SUDO is now:"
	cat "$PAM_SUDO"
}

cmd_disable() {
	need_root disable
	if ! grep -q 'pam_howdy\.so' "$PAM_SUDO"; then
		echo "not enabled in $PAM_SUDO"
		return
	fi
	cp -a "$PAM_SUDO" "$PAM_SUDO.bak.$(date +%Y%m%d%H%M%S)"
	sed -i '/pam_howdy\.so/d' "$PAM_SUDO"
	echo "disabled. $PAM_SUDO is now:"
	cat "$PAM_SUDO"
}

cmd_status() {
	echo "== $PAM_SUDO"
	cat "$PAM_SUDO"
	echo
	if [[ -r $HOWDY_CONF ]]; then
		echo "== $HOWDY_CONF (managed keys)"
		local kv
		for kv in "${OVERRIDES[@]}"; do
			grep -E "^${kv%%=*}[[:space:]]*=" "$HOWDY_CONF" || true
		done
	else
		echo "== $HOWDY_CONF not readable (howdy not installed, or run as root)"
	fi
}

case "${1:-}" in
	config) cmd_config ;;
	enable) cmd_enable ;;
	disable) cmd_disable ;;
	status) cmd_status ;;
	*) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
