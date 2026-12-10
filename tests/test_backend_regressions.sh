#!/bin/sh

set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
INIT_SCRIPT="$ROOT_DIR/mihomox/files/mihomox.init"
INCLUDE_SCRIPT="$ROOT_DIR/mihomox/files/scripts/include.sh"
UPGRADE_SCRIPT="$ROOT_DIR/mihomox/files/mihomox.upgrade"
RPC_SCRIPT="$ROOT_DIR/luci-app-mihomox/root/usr/share/rpcd/ucode/luci.mihomox"

# Subscription failures must preserve the last known metadata and return non-zero.
awk '
/^update_subscription\(\)/ { in_fn = 1 }
in_fn { block = block $0 "\n" }
in_fn && /^}/ { exit }
END {
	if (block ~ /# reset subscription info/)
		exit 1
	if (block !~ /Replace metadata only after the new subscription has been validated/)
		exit 1
	if (block !~ /\[ "\$success" = 1 \]/)
		exit 1
}
' "$INIT_SCRIPT"

# Runtime routing cleanup must use saved parameters and avoid flushing shared tables.
grep -q 'ROUTING_STATE_PATH="$TEMP_DIR/routing.state"' "$INCLUDE_SCRIPT"
grep -q 'mv -f "$routing_state_tmp" "$ROUTING_STATE_PATH"' "$INIT_SCRIPT"
grep -q 'ip -4 rule del pref "$tproxy_rule_pref" fwmark "$tproxy_fw_mark/$tproxy_fw_mask" table "$tproxy_route_table"' "$INIT_SCRIPT"
grep -q 'ip -6 route del "$fake_ip6_range" dev "$dummy_device"' "$INIT_SCRIPT"
if grep -q 'route flush table' "$INIT_SCRIPT"; then
	echo "routing cleanup must not flush whole route tables" >&2
	exit 1
fi

grep -q '^validate_final_profile() {' "$INIT_SCRIPT"
# A kernel without CONFIG_MPTCP would fail the listener, so the generator drops the
# option; the drop must be visible in app.log instead of silently changing behaviour.
grep -q 'Inbound MPTCP requested but kernel MPTCP is unavailable; option ignored.' "$INIT_SCRIPT"
grep -q '^warn_legacy_profile() {' "$INIT_SCRIPT"
grep -q 'RUN_PROFILE_PATH="$TEMP_DIR/config.yaml"' "$INCLUDE_SCRIPT"
grep -q 'CACHE_DB_PATH="$TEMP_DIR/cache.db"' "$INCLUDE_SCRIPT"
grep -q 'prepare_cache' "$INIT_SCRIPT"
grep -q 'subscription_profile_valid' "$INIT_SCRIPT"
grep -q 'SUBSCRIPTION_REFRESH_PENDING_PATH' "$INIT_SCRIPT"
grep -q 'subscription_refresh_section="$subscription_section"' "$INIT_SCRIPT"
grep -Fq 'SUBSCRIPTIONS_DIR/.$subscription_section.yaml.tmp.$$' "$INIT_SCRIPT"
grep -q 'nohup /etc/init.d/mihomox refresh_subscription' "$INIT_SCRIPT"
grep -q 'SUBSCRIPTION_REFRESH_STATUS_PATH' "$INIT_SCRIPT"
grep -q 'persist_cache_snapshot' "$INIT_SCRIPT"
grep -q 'local applied_section' "$INIT_SCRIPT"
grep -q '^/etc/mihomox/run/cache\.db$' "$UPGRADE_SCRIPT"
grep -q '^/etc/mihomox/cache\.snapshot$' "$UPGRADE_SCRIPT"
grep -q '\[ -s "\$subscription_lock_dir/pid" \] || sleep 1' "$INIT_SCRIPT"
grep -Fq 'applied_profile=$(uci -q get mihomox.config.profile)' "$INIT_SCRIPT"
grep -q '2) : ;; # Another updater owns the status transition\.' "$INIT_SCRIPT"
awk '
/^service_started\(\)/ { in_fn = 1 }
in_fn && /local applied_section/ { found = 1 }
in_fn && /^}/ { exit }
END { exit found ? 0 : 1 }
' "$INIT_SCRIPT"
grep -q '\."external-controller-tls" // ""' "$INIT_SCRIPT"
grep -q 'API TLS requires listen address, certificate and private key together.' "$INIT_SCRIPT"
grep -q 'DNS policy requires at least one proxy-server-nameserver.' "$INIT_SCRIPT"
grep -q 'Fake-IP rule mode requires complete domain rules ending with fake-ip or real-ip.' "$INIT_SCRIPT"
awk '
/^[[:space:]]*log: \{/ { in_fn = 1 }
in_fn { block = block $0 "\n" }
in_fn && /^[[:space:]]*write_file: \{/ { exit }
END {
	if (block !~ /stat\(path\)/)
		exit 1
	if (block !~ /open\(path, '\''r'\''\)/)
		exit 1
	if (block !~ /fp\.seek\(start, 0\)/)
		exit 1
	if (block ~ /readfile\(path\)/)
		exit 1
}
' "$RPC_SCRIPT"

# An unbalanced yq expression exits non-zero, which silently disables the check it
# guards instead of reporting a failure.
awk '
/yq -M/ {
	opened = gsub(/\(/, "(")
	closed = gsub(/\)/, ")")
	if (opened != closed) {
		printf "unbalanced parentheses in yq expression at line %d (%d open, %d close)\n", FNR, opened, closed > "/dev/stderr"
		bad = 1
	}
}
END { exit bad }
' "$INIT_SCRIPT"

# ucode's json() parses a handle in 1024-byte chunks and raises "Trailing garbage
# after JSON data" whenever the document ends exactly on a chunk boundary; the
# whole popen() output must be read before parsing (Nikki #905).
for stream_file in \
	"$ROOT_DIR/mihomox/files/ucode/include.uc" \
	"$ROOT_DIR/mihomox/files/scripts/debug.sh" \
	"$ROOT_DIR/luci-app-mihomox/root/usr/share/rpcd/ucode/luci.mihomox"
do
	if grep -n 'json(process)' "$stream_file"; then
		echo "json() must not parse a process handle directly: $stream_file" >&2
		exit 1
	fi
	grep -q "json(process.read('all'))" "$stream_file"
done

echo "backend regression tests passed"
