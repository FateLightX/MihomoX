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
grep -q 'ip -4 rule del pref "$tproxy_rpf_rule_pref" iif lo fwmark "$tproxy_fw_mark/$tproxy_fw_mask" table main' "$INIT_SCRIPT"
grep -q 'remove_tproxy_rpf_rules "$tproxy_fw_mark/$tproxy_fw_mask"' "$INIT_SCRIPT"
grep -q 'ip -4 rule del pref "$tproxy_rule_pref" fwmark "$tproxy_fw_mark/$tproxy_fw_mask" table "$tproxy_route_table"' "$INIT_SCRIPT"
grep -q 'ip -6 route del "$fake_ip6_range" dev "$dummy_device"' "$INIT_SCRIPT"
if grep -q 'route flush table' "$INIT_SCRIPT"; then
	echo "routing cleanup must not flush whole route tables" >&2
	exit 1
fi

# The core recreates the TUN device on restart/respawn; the hotplug script must
# restore the default route that the kernel dropped with the old device.
grep -q 'ip_must -4 route replace unicast default dev "$tun_device" table "$tun_route_table"' "$ROOT_DIR/mihomox/files/hotplug/net"
grep -q 'ip_must -6 route replace unicast default dev "$tun_device" table "$tun_route_table"' "$ROOT_DIR/mihomox/files/hotplug/net"

# Routing scripts must call ip-full directly so a BusyBox upgrade that repoints
# /sbin/ip cannot break -j, tuntap or "rule pref".
grep -q 'if \[ -x /usr/libexec/ip-full \]; then' "$INCLUDE_SCRIPT"
grep -q '/usr/libexec/ip-full "$@"' "$INCLUDE_SCRIPT"
grep -q 'command ip "$@"' "$INCLUDE_SCRIPT"
for file in "$INIT_SCRIPT" "$ROOT_DIR/mihomox/files/hotplug/net" "$ROOT_DIR/mihomox/files/scripts/debug.sh"; do
	if grep -Eq '^[[:space:]]*[^#]*command ip ' "$file"; then
		echo "$file must not bypass the ip-full wrapper" >&2
		exit 1
	fi
done

# Exercise get_tproxy_rpf_rule_pref and ip/ip_must with mocked device tools.
(
	TEST_TMP=$(mktemp -d "${TMPDIR:-/tmp}/mihomox-ip-wrapper.XXXXXX")
	trap 'rm -rf "$TEST_TMP"' EXIT HUP INT TERM
	sed -n '/^ip() {/,/^generate_secret() {/p' "$INCLUDE_SCRIPT" | sed '$d' > "$TEST_TMP/ip-fns"
	sed -n '/^is_uint() {/,/^}/p' "$INCLUDE_SCRIPT" > "$TEST_TMP/is-uint"
	. "$TEST_TMP/is-uint"
	log() { printf '%s\n' "$*" >> "$TEST_TMP/log"; }
	uci() { printf '%s\n' "${MOCK_STORED_RPF:-}"; }
	. "$TEST_TMP/ip-fns"
	[ "$(MOCK_STORED_RPF='' get_tproxy_rpf_rule_pref 1024)" = "1023" ]
	[ "$(MOCK_STORED_RPF=996 get_tproxy_rpf_rule_pref 1024)" = "996" ]
	[ "$(MOCK_STORED_RPF=2048 get_tproxy_rpf_rule_pref 1024)" = "1023" ]
	[ "$(MOCK_STORED_RPF=bad get_tproxy_rpf_rule_pref 1024)" = "1023" ]
	[ "$(MOCK_STORED_RPF='' get_tproxy_rpf_rule_pref 1)" = "0" ]
	[ "$(MOCK_STORED_RPF='' get_tproxy_rpf_rule_pref bad)" = "1023" ]

	# /usr/libexec/ip-full is absent on macOS, so ip() must fall back to PATH ip.
	mkdir -p "$TEST_TMP/bin"
	cat > "$TEST_TMP/bin/ip" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$TEST_TMP/ip-calls"
exit 0
EOF
	chmod 0755 "$TEST_TMP/bin/ip"
	PATH="$TEST_TMP/bin:$PATH" ip -4 rule show
	grep -q '^-4 rule show$' "$TEST_TMP/ip-calls"

	# ip_must tolerates "File exists" but logs other failures and returns 1.
	cat > "$TEST_TMP/bin/ip" <<'EOF'
#!/bin/sh
echo "Error: File exists." >&2
exit 2
EOF
	PATH="$TEST_TMP/bin:$PATH" ip_must -4 rule add pref 1024 fwmark 0x80 table 80
	[ ! -s "$TEST_TMP/log" ]
	cat > "$TEST_TMP/bin/ip" <<'EOF'
#!/bin/sh
echo "RTNETLINK answers: Operation not permitted" >&2
exit 2
EOF
	if PATH="$TEST_TMP/bin:$PATH" ip_must -4 rule add pref 1024 fwmark 0x80 table 80; then
		echo "ip_must unexpectedly succeeded on permission failure" >&2
		exit 1
	fi
	grep -q 'ip -4 rule add pref 1024 fwmark 0x80 table 80 failed: RTNETLINK answers: Operation not permitted' "$TEST_TMP/log"

	# remove_tproxy_rpf_rules removes only matching iif lo lookup main entries.
	cat > "$TEST_TMP/bin/ip" <<EOF
#!/bin/sh
if [ "\$*" = "-4 rule show" ]; then
	cat <<'OUT'
1023:	from all fwmark 0x80/0xff iif lo lookup main
1024:	from all fwmark 0x80/0xff lookup 80
5210:	from all fwmark 0x80000/0xff0000 iif lo lookup main
OUT
	exit 0
fi
printf '%s\n' "\$*" >> "$TEST_TMP/ip-del-calls"
EOF
	chmod 0755 "$TEST_TMP/bin/ip"
	PATH="$TEST_TMP/bin:$PATH" remove_tproxy_rpf_rules '0x80/0xff'
	grep -q -- '^-4 rule del pref 1023 iif lo fwmark 0x80/0xff table main$' "$TEST_TMP/ip-del-calls"
	[ "$(wc -l < "$TEST_TMP/ip-del-calls" | tr -d ' ')" = "1" ]
)
grep -q '/etc/hotplug.d/net/99-mihomox' "$ROOT_DIR/mihomox/Makefile"
grep -q 'TUN device is recreated, routes restored.' "$ROOT_DIR/mihomox/files/hotplug/net"
grep -q 'while IFS='\''='\'' read -r state_key state_value; do' "$ROOT_DIR/mihomox/files/hotplug/net"
grep -q 'is_safe_identifier "$tun_device"' "$ROOT_DIR/mihomox/files/hotplug/net"
grep -q 'is_uint "$tun_route_table"' "$ROOT_DIR/mihomox/files/hotplug/net"
if grep -qE '^\.[[:space:]]+"\$ROUTING_STATE_PATH"' "$ROOT_DIR/mihomox/files/hotplug/net"; then
	echo "hotplug must parse routing.state safely without sourcing it" >&2
	exit 1
fi
if grep -q 'STARTED_FLAG_PATH' "$ROOT_DIR/mihomox/files/hotplug/net"; then
	echo "hotplug must key off routing.state, not the early started flag" >&2
	exit 1
fi

# Redirect catch-all must not emit duplicate counter statements, and tun_device
# must be sanitized and quoted in hijack.ut.
if grep -q 'counter {% if (access_control\[.proxy.\]): %} redirect to :{{ redir_port }} {% else %} counter return' "$ROOT_DIR/mihomox/files/ucode/hijack.ut"; then
	echo "hijack.ut must not emit duplicate counter on redirect return" >&2
	exit 1
fi
grep -q "safe_identifier(profile\['tun'\]\['device'\], null)" "$ROOT_DIR/mihomox/files/ucode/hijack.ut"
grep -q 'iifname {{ fw4.quote(tun_device, true) }}' "$ROOT_DIR/mihomox/files/ucode/hijack.ut"

# Firewall include must skip cleanly when stopped/unprepared and avoid duplicate rules.
grep -q '\[ -f "\$STARTED_FLAG_PATH" \] && \[ -r "\$RUN_PROFILE_PATH" \] || exit 0' "$ROOT_DIR/mihomox/files/scripts/firewall_include.sh"
grep -q 'is_safe_identifier "\$tun_device" || exit 0' "$ROOT_DIR/mihomox/files/scripts/firewall_include.sh"
grep -q 'nft delete rule inet fw4 input handle "\$handle"' "$ROOT_DIR/mihomox/files/scripts/firewall_include.sh"
grep -q 'nft delete rule inet fw4 forward handle "\$handle"' "$ROOT_DIR/mihomox/files/scripts/firewall_include.sh"

# Subscription userinfo parsing must tolerate missing space after colon and redirects.
grep -q 'subscription_userinfo_line=\$(grep -i "subscription-userinfo:" "\$subscription_info_file" | tail -n 1)' "$INIT_SCRIPT"

# Runtime profile values persisted into routing.state must be validated first.
grep -q 'is_valid_cidr6 "\$fake_ip6_range"' "$INIT_SCRIPT"
grep -q 'is_safe_identifier "\$tun_device"' "$INIT_SCRIPT"

# Clearing runtime logs via RPC must truncate in place to keep the core's log inode.
grep -q '(path == APP_LOG_FILE || path == CORE_LOG_FILE) && !append && commit && data == '\'''\''' "$RPC_SCRIPT"
grep -q "open(path, 'w', mode)" "$RPC_SCRIPT"
grep -Fq '(int(existing.mode) & 511) == 384' "$RPC_SCRIPT"

# Debug output must redact subscription headers and TLS private keys.
grep -q 'if (exists(result, "subscription_header"))' "$ROOT_DIR/mihomox/files/scripts/debug.sh"
grep -q 'api_tls_key|api_tls_ech_key' "$ROOT_DIR/mihomox/files/scripts/debug.sh"
grep -q 'profile\["tls"\]\["private-key"\] = "\*"' "$ROOT_DIR/mihomox/files/scripts/debug.sh"
if grep -q "process.read('all')" "$ROOT_DIR/mihomox/files/scripts/debug.sh"; then
	echo "debug.sh must use double quotes inside single-quoted ucode -e" >&2
	exit 1
fi

# Standalone uci-defaults script must not use top-level return.
if grep -q '&& return$' "$ROOT_DIR/mihomox/files/uci-defaults/init.sh"; then
	echo "uci-defaults/init.sh must exit 0 instead of top-level return" >&2
	exit 1
fi

# apk installer must tolerate languages that MihomoX does not package.
grep -q 'apk add -X "\$feed_url/packages.adb" "luci-i18n-mihomox-\${lang}" ||' "$ROOT_DIR/install.sh"

# Subscription updates must validate the section and honour per-subscription headers.
grep -q "Subscription section '\$subscription_section' does not exist." "$INIT_SCRIPT"
grep -q 'subscription_request_header_tmpfile' "$INIT_SCRIPT"
grep -q -- '-H "@\$subscription_request_header_tmpfile"' "$INIT_SCRIPT"
grep -q -- '-H "@\$subscription_info_request_header_tmpfile"' "$INIT_SCRIPT"
grep -q "subscription_header" "$ROOT_DIR/luci-app-mihomox/htdocs/luci-static/resources/view/mihomox/profile.js"

# yq is a declared runtime dependency. Fake-IP pruning must fail closed when it
# is unavailable instead of silently accepting an unchecked profile.
grep -q 'command -v yq.*|| return 1' "$INCLUDE_SCRIPT"
grep -q 'cp -fpR .*|| abort_import' "$ROOT_DIR/mihomox/files/uci-defaults/import_nikki.sh"

# nft sets only accept interval/auto-merge for ip/port ranges; nf_proto, ifname
# and dscp sets reject them on newer nftables.
for set_name in dns_hijack_nfproto proxy_nfproto lan_inbound_device bypass_dscp; do
	if awk -v set="$set_name" 'index($0, "set " set " {") > 0 { inblock = 1 } inblock { print } inblock && /^\t}/ { exit }' \
		"$ROOT_DIR/mihomox/files/ucode/hijack.ut" | grep -qE 'flags interval|auto-merge'; then
		echo "set $set_name must not declare flags interval/auto-merge" >&2
		exit 1
	fi
done
if ! awk 'index($0, "set reserved_ip {") > 0 { inblock = 1 } inblock { print } inblock && /^\t}/ { exit }' \
	"$ROOT_DIR/mihomox/files/ucode/hijack.ut" | grep -q 'flags interval'; then
	echo "ip sets must keep flags interval" >&2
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
	grep -Eq "json\(process\.read\(['\"]all['\"]\)\)" "$stream_file"
done

echo "backend regression tests passed"
