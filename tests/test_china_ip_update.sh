#!/bin/sh

set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SCRIPT="$ROOT_DIR/mihomox/files/scripts/update_china_ip.sh"
INIT_SCRIPT="$ROOT_DIR/mihomox/files/mihomox.init"
MAKEFILE="$ROOT_DIR/mihomox/Makefile"

sh -n "$SCRIPT"
grep -q 'CHINA_IP_URL_DEFAULT="https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geoip/cn.list"' "$SCRIPT"
grep -q 'CHINA_IP_PROXY_URL="https://v4.gh-proxy.org/https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geoip/cn.list"' "$SCRIPT"
grep -q 'CHINA_IP_JSDELIVR_URL="https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geoip/cn.list"' "$SCRIPT"
if grep -q 'CHINA_IP6_' "$SCRIPT"; then
	echo "IPv6 list must come from the shared cn.list, not a separate URL" >&2
	exit 1
fi
if grep -q 'gaoyifan/china-operator-ip' "$SCRIPT"; then
	echo "old china-operator-ip source must not remain" >&2
	exit 1
fi
grep -q "extra_command 'update_china_ip'" "$INIT_SCRIPT"
grep -q 'update_china_ip #mihomox china ip update' "$INIT_SCRIPT"
grep -q 'config_get china_ip_update_cron "proxy" "china_ip_update_cron" "0 4 \* \* 1"' "$INIT_SCRIPT"
grep -q 'update_china_ip.sh' "$MAKEFILE"
grep -q 'kill -0 "$lock_pid"' "$SCRIPT"
grep -q '\[ -s "\$LOCK_DIR/pid" \] || sleep 1' "$SCRIPT"
grep -q 'china-ip-"\*-error' "$SCRIPT"
grep -q -- "--proto '=http,https' --proto-redir '=http,https'" "$SCRIPT"
grep -q 'Remove stale update lock.' "$SCRIPT"
grep -q 'cmp -s "$candidate" "$target"' "$SCRIPT"
if grep -q 'restart.*mihomo' "$SCRIPT"; then
	echo "China IP updater must not restart Mihomo" >&2
	exit 1
fi

echo "China IP update tests passed"
