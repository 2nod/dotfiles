#!/usr/bin/env bash
set -euo pipefail

mode=${1:---check}
if [[ $# -gt 1 || ($mode != --check && $mode != --apply) ]]; then
	echo "Usage: $0 [--check|--apply]" >&2
	exit 2
fi

# Home Manager links this script into ~/.local/bin from the same store path as etc/.
base=$(dirname "$(readlink -f "$0")")
status=0
for file in \
	/etc/systemd/logind.conf.d/40-agent-host-no-suspend.conf \
	/etc/systemd/sleep.conf.d/10-agent-host-no-suspend.conf \
	/etc/NetworkManager/conf.d/40-wifi-powersave-off.conf; do
	if [[ -f $file && ! -L $file && $(stat -c '%u:%g:%a' "$file") == 0:0:644 ]] && cmp -s "$base$file" "$file"; then
		continue
	fi
	echo "$file"
	if [[ $mode == --check ]]; then
		status=1
		continue
	fi

	sudo install -D -T -o root -g root -m 0644 "$base$file" "$file"
	case "$file" in
	/etc/systemd/logind.conf.d/*) sudo systemctl reload systemd-logind ;;
	/etc/NetworkManager/*) sudo nmcli general reload conf ;;
	esac
done
exit "$status"
