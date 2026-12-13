#!/usr/bin/env bash
set -euo pipefail

mode=${1:---check}
if [[ $# -gt 1 || ($mode != --check && $mode != --apply) ]]; then
	echo "Usage: $0 [--check|--apply]" >&2
	exit 2
fi

# Home Manager links this script into ~/.local/bin from the same store path as etc/.
base=$(dirname "$(readlink -f "$0")")
root=${OMARCHY_ALWAYS_ON_ROOT:-}
target_user=${OMARCHY_ALWAYS_ON_USER:-${SUDO_USER:-$(id -un)}}
status=0
battery_unit_changed=0

file_matches() {
	local src=$1 dest=$2
	[[ -f $dest && ! -L $dest ]] || return 1
	if [[ -z $root ]]; then
		[[ $(stat -c '%u:%g:%a' "$dest") == 0:0:644 ]] || return 1
	else
		[[ $(stat -c '%a' "$dest") == 644 ]] || return 1
	fi
	cmp -s "$src" "$dest"
}

for file in \
	/etc/systemd/logind.conf.d/40-agent-host-no-suspend.conf \
	/etc/systemd/sleep.conf.d/10-agent-host-no-suspend.conf \
	/etc/NetworkManager/conf.d/40-wifi-powersave-off.conf \
	/etc/ssh/sshd_config.d/10-omarchy-hardening.conf \
	/etc/systemd/system/battery-charge-limit.service; do
	dest="$root$file"
	if file_matches "$base$file" "$dest"; then
		continue
	fi
	echo "$file"
	if [[ $mode == --check ]]; then
		status=1
		continue
	fi

	if [[ -z $root ]]; then
		sudo install -D -T -o root -g root -m 0644 "$base$file" "$dest"
	else
		sudo install -D -T -m 0644 "$base$file" "$dest"
	fi
	case "$file" in
	/etc/systemd/logind.conf.d/*) sudo systemctl reload systemd-logind ;;
	/etc/NetworkManager/*) sudo nmcli general reload conf ;;
	/etc/ssh/sshd_config.d/*)
		sudo sshd -t
		if sudo systemctl is-active --quiet sshd; then
			sudo systemctl reload sshd
		fi
		;;
	/etc/systemd/system/battery-charge-limit.service)
		sudo systemctl daemon-reload
		battery_unit_changed=1
		;;
	esac
done

if ! systemctl is-enabled --quiet battery-charge-limit.service 2>/dev/null; then
	echo "battery-charge-limit.service (enable)"
	if [[ $mode == --check ]]; then
		status=1
	else
		sudo systemctl enable --now battery-charge-limit.service
	fi
elif [[ $battery_unit_changed -eq 1 && $mode == --apply ]]; then
	sudo systemctl restart battery-charge-limit.service
fi

if [[ $target_user != root && $(loginctl show-user "$target_user" -p Linger --value 2>/dev/null || true) != yes ]]; then
	echo "linger:$target_user"
	if [[ $mode == --check ]]; then
		status=1
	else
		sudo loginctl enable-linger "$target_user"
	fi
fi

exit "$status"
