#!/bin/sh

set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
CONFIG="$ROOT_DIR/mihomox/files/mihomox.conf"
INIT_DEFAULTS="$ROOT_DIR/mihomox/files/uci-defaults/init.sh"
INIT_SCRIPT="$ROOT_DIR/mihomox/files/mihomox.init"
INCLUDE_SCRIPT="$ROOT_DIR/mihomox/files/scripts/include.sh"
MIGRATE="$ROOT_DIR/mihomox/files/uci-defaults/migrate.sh"
PROXY_VIEW="$ROOT_DIR/luci-app-mihomox/htdocs/luci-static/resources/view/mihomox/proxy.js"

grep -q "option 'fast_reload' '1'" "$CONFIG"
grep -q "option 'env_disable_quic_go_ecn' '1'" "$CONFIG"
grep -q "option 'unify_delay' '1'" "$CONFIG"
grep -q "option 'tcp_concurrent' '1'" "$CONFIG"
grep -q "option 'authentication' '1'" "$CONFIG"
grep -q "option 'bind_address' '\*'" "$CONFIG"
grep -q "option 'tproxy_rpf_rule_pref' '1023'" "$CONFIG"
grep -Fq "uci set mihomox.mixin.bind_address='*'" "$MIGRATE"
grep -Fq "uci set mihomox.routing.tproxy_rpf_rule_pref=1023" "$MIGRATE"
grep -q "option 'tun_enabled' '1'" "$CONFIG"
# Upstream changed the default TUN stack to mips (Alpha 63bd52ec/88dcbf7f).
grep -q "option 'tun_stack' 'mips'" "$CONFIG"
grep -q "option 'tcp_mode' 'tproxy'" "$CONFIG"
grep -q "option 'udp_mode' 'tun'" "$CONFIG"
grep -q "option 'password' '2333'" "$CONFIG"
grep -q "option 'api_secret' '2333'" "$CONFIG"
grep -q "option 'start_delay' '10'" "$CONFIG"
grep -q "option 'dns_cache_algorithm' 'arc'" "$CONFIG"
grep -q "option 'fake_ip_filter' 'auto'" "$CONFIG"
grep -q "option 'fake_ip_filter_mode' 'blacklist'" "$CONFIG"
grep -q "option 'fake_ip_cache' '0'" "$CONFIG"
grep -q "option 'fake_ip6_range' 'fc00::/18'" "$CONFIG"
grep -q "list 'fake_ip_filters' '+.gstatic.com'" "$CONFIG"
grep -q "list 'fake_ip_filters' '+.miwifi.com'" "$CONFIG"
grep -q "list 'fake_ip_filters' '+.market.xiaomi.com'" "$CONFIG"
grep -q "list 'fake_ip_filters' '+.push.apple.com'" "$CONFIG"
grep -q "list 'fake_ip_filters' 'dns.msftncsi.com'" "$CONFIG"
grep -q "list 'fake_ip_filters' 'www.msftncsi.com'" "$CONFIG"
grep -q "list 'fake_ip_filters' 'www.msftconnecttest.com'" "$CONFIG"
grep -q "list 'fake_ip_filters' 'localhost.ptlogin2.qq.com'" "$CONFIG"
grep -q "list 'fake_ip_filters' 'localhost.sec.qq.com'" "$CONFIG"
grep -q "list 'fake_ip_filters' 'localhost.ptlogin2.weixin.qq.com'" "$CONFIG"
grep -q "option 'fake_ip_disable_mapping' '0'" "$CONFIG"
grep -q "option 'hosts' '0'" "$CONFIG"
grep -q "option 'dns_direct_nameserver_follow_policy' '0'" "$CONFIG"
grep -q "option 'sniffer' '1'" "$CONFIG"
grep -q "option 'sniffer_sniff_dns_mapping' '1'" "$CONFIG"
grep -q "option 'sniffer_ignore_domain_name' '1'" "$CONFIG"
grep -q "list 'sniffer_ignore_domain_names' '+.lan'" "$CONFIG"
grep -q "list 'sniffer_ignore_domain_names' '+.local'" "$CONFIG"
grep -q "list 'sniffer_ignore_domain_names' '+.push.apple.com'" "$CONFIG"
if grep -q "list 'sniffer_ignore_domain_names' 'Mijia Cloud'" "$CONFIG"; then
	echo "Mijia Cloud must not remain in default sniffer ignore domains" >&2
	exit 1
fi
grep -q "option 'sniffer_sniff' '1'" "$CONFIG"
grep -q "option 'geoip_format' 'mmdb'" "$CONFIG"
grep -q "option 'geodata_loader' 'standard'" "$CONFIG"
grep -Fq "option 'geosite_url' 'https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geosite.dat'" "$CONFIG"
grep -Fq "option 'geoip_mmdb_url' 'https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geoip.metadb'" "$CONFIG"
grep -Fq "option 'geoip_dat_url' 'https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geoip.dat'" "$CONFIG"
grep -Fq "option 'geoip_asn_url' 'https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/GeoLite2-ASN.mmdb'" "$CONFIG"
grep -q "option 'geox_auto_update' '1'" "$CONFIG"
grep -q "option 'geox_update_interval' '72'" "$CONFIG"
grep -q "option 'bypass_china_mainland_ip' '1'" "$CONFIG"
if grep -q "option 'bypass_china_mainland_ip6'" "$CONFIG"; then
	echo "IPv6 China bypass must be merged into bypass_china_mainland_ip" >&2
	exit 1
fi
grep -q "option 'china_ip_update' '1'" "$CONFIG"
grep -q "option 'china_ip_update_cron' '0 4 \* \* 1'" "$CONFIG"
grep -q "option 'china_ip_url' 'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geoip/cn.list'" "$CONFIG"
if grep -q "option 'china_ip6_url'" "$CONFIG"; then
	echo "china_ip6_url must not remain: cn.list carries IPv4 and IPv6" >&2
	exit 1
fi
grep -q 'uci -q delete mihomox.proxy.bypass_china_mainland_ip6' "$MIGRATE"
grep -q 'uci -q delete mihomox.proxy.china_ip6_url' "$MIGRATE"
grep -q 'https://raw.githubusercontent.com/gaoyifan/china-operator-ip/refs/heads/ip-lists/china.txt' "$MIGRATE"
grep -q 'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geoip/cn.list' "$MIGRATE"
grep -Fq 'mihomox.mixin.geosite_url' "$MIGRATE"
grep -Fq 'mihomox.mixin.geoip_mmdb_url' "$MIGRATE"
grep -Fq 'mihomox.mixin.geoip_dat_url' "$MIGRATE"
grep -Fq 'mihomox.mixin.geoip_asn_url' "$MIGRATE"
if grep -q "bypass_china_mainland_ip6" "$PROXY_VIEW"; then
	echo "LuCI must expose only the merged China mainland bypass switch" >&2
	exit 1
fi
grep -q "Applies to IPv4 and IPv6 mainland China ranges." "$PROXY_VIEW"
if grep -q "network_test_fw_mark" "$CONFIG"; then
	echo "network test fwmark must not remain in default config" >&2
	exit 1
fi
grep -q 'uci -q delete mihomox.routing.network_test_fw_mark' "$MIGRATE"
grep -q "option 'ui_url' 'https://github.com/Starfie1d1272/zashboard/releases/latest/download/dist.zip'" "$CONFIG"
grep -q 'mihomox.mixin.ui_url' "$MIGRATE"
grep -q 'config_get_bool fast_reload "procd" "fast_reload" 1' "$INIT_SCRIPT"
grep -q 'RUN_PROFILE_PATH="$TEMP_DIR/config.yaml"' "$INCLUDE_SCRIPT"
grep -q 'CACHE_DB_PATH="$TEMP_DIR/cache.db"' "$INCLUDE_SCRIPT"
grep -q -- '-f "$RUN_PROFILE_PATH"' "$INIT_SCRIPT"
grep -q 'CACHE_SNAPSHOT_PATH="$HOME_DIR/cache.snapshot"' "$INCLUDE_SCRIPT"
grep -q 'RUNTIME_LOG_HARD_MAX_BYTES=16777216' "$INCLUDE_SCRIPT"
grep -q 'trim_runtime_logs' "$INIT_SCRIPT"
grep -q '#mihomox runtime log cap' "$INIT_SCRIPT"

cron_guard_count=$(grep -c 'if grep -q "#mihomox" "/etc/crontabs/root"; then' "$INIT_SCRIPT")
[ "$cron_guard_count" -eq 2 ]
# crond rescans /etc/crontabs on its own, so MihomoX must not restart the shared
# cron service; reload_service() re-runs this block on every reload.
if grep -q '/etc/init.d/cron' "$INIT_SCRIPT"; then
	echo "cron must not be restarted: crond rescans /etc/crontabs itself" >&2
	exit 1
fi

# The pre-flight test must run with the same environment procd uses, otherwise a
# profile can pass the test and still fail on the real start.
awk '
/if \[ "\$test_profile" = 1 \]; then/ { in_test = 1; next }
in_test && /^\t\tif env \\$/ { has_env = 1; next }
in_test && /-t >> "\$CORE_LOG_PATH"/ {
	if (!has_env) {
		print "test profile must run with the procd environment" > "/dev/stderr"
		exit 1
	}
	found = 1
	in_test = 0
}
END {
	if (!found) {
		print "test profile block not found" > "/dev/stderr"
		exit 1
	}
}
' "$INIT_SCRIPT"

awk '
function finish_block() {
	if (block ~ /option '\''protocol'\'' '\''HTTP'\''/ && block ~ /option '\''enabled'\'' '\''1'\''/) http = 1
	if (block ~ /option '\''protocol'\'' '\''TLS'\''/ && block ~ /option '\''enabled'\'' '\''1'\''/) tls = 1
	if (block ~ /option '\''protocol'\'' '\''QUIC'\''/ && block ~ /option '\''enabled'\'' '\''1'\''/) quic = 1
}
/^config sniff$/ { if (in_sniff) finish_block(); in_sniff = 1; block = ""; next }
in_sniff { block = block $0 "\n" }
END { if (in_sniff) finish_block(); exit !(http && tls && quic) }
' "$CONFIG"

grep -q 'mihomox.mixin.fake_ip6_range=fc00::/18' "$MIGRATE"
grep -q 'mihomox.mixin.fake_ip_filter=auto' "$MIGRATE"
grep -q 'mihomox.mixin.fake_ip_disable_mapping=0' "$MIGRATE"
grep -q 'mihomox.mixin.dns_direct_nameserver_follow_policy=0' "$MIGRATE"
grep -q 'mihomox.mixin.dns_cache_algorithm=arc' "$MIGRATE"
# Apply the actual ECN migration twice, including an explicit user choice.
ecn_migration=$(sed -n '/^if .*env_disable_quic_go_ecn/,/^fi/p' "$MIGRATE")
uci() {
	case "$*" in
		'-q get mihomox.procd.env_disable_quic_go_ecn') printf '%s\n' "$ecn" ;;
		'set mihomox.procd.env_disable_quic_go_ecn=1') ecn=1 ;;
		*) return 1 ;;
	esac
}
ecn=
eval "$ecn_migration"
[ "$ecn" = 1 ]
ecn=0
eval "$ecn_migration"
[ "$ecn" = 0 ]

# Apply the Fake-IP filter override migration: absent or 0 becomes auto.
fake_ip_filter_migration=$(sed -n '/^# The Fake-IP filter override/,/^esac$/p' "$MIGRATE")
(
	fake_ip_filter=
	uci() {
		case "$*" in
			'-q get mihomox.mixin.fake_ip_filter') printf '%s\n' "$fake_ip_filter" ;;
			'set mihomox.mixin.fake_ip_filter=auto') fake_ip_filter=auto ;;
			*) return 1 ;;
		esac
	}
	eval "$fake_ip_filter_migration"
	[ "$fake_ip_filter" = auto ]
	fake_ip_filter=0
	eval "$fake_ip_filter_migration"
	[ "$fake_ip_filter" = auto ]
	fake_ip_filter=1
	eval "$fake_ip_filter_migration"
	[ "$fake_ip_filter" = 1 ]
)

# Default Fake-IP mapping only when the stored value is missing.
fake_ip_disable_mapping_migration=$(sed -n '/^# Fake-IP mapping is now/,/^fi$/p' "$MIGRATE")
(
	fake_ip_disable_mapping_setting=
	uci() {
		case "$*" in
			'-q get mihomox.mixin.fake_ip_disable_mapping') printf '%s\n' "$fake_ip_disable_mapping_setting" ;;
			'set mihomox.mixin.fake_ip_disable_mapping=0') fake_ip_disable_mapping_setting=0 ;;
			*) return 1 ;;
		esac
	}
	eval "$fake_ip_disable_mapping_migration"
	[ "$fake_ip_disable_mapping_setting" = 0 ]
	fake_ip_disable_mapping_setting=1
	eval "$fake_ip_disable_mapping_migration"
	[ "$fake_ip_disable_mapping_setting" = 1 ]
)

# Default the direct nameserver follow policy only when the stored value is missing.
dns_direct_nameserver_follow_policy_migration=$(sed -n '/^# Direct nameserver follow policy is now/,/^fi$/p' "$MIGRATE")
(
	dns_direct_nameserver_follow_policy_setting=
	uci() {
		case "$*" in
			'-q get mihomox.mixin.dns_direct_nameserver_follow_policy') printf '%s\n' "$dns_direct_nameserver_follow_policy_setting" ;;
			'set mihomox.mixin.dns_direct_nameserver_follow_policy=0') dns_direct_nameserver_follow_policy_setting=0 ;;
			*) return 1 ;;
		esac
	}
	eval "$dns_direct_nameserver_follow_policy_migration"
	[ "$dns_direct_nameserver_follow_policy_setting" = 0 ]
	dns_direct_nameserver_follow_policy_setting=1
	eval "$dns_direct_nameserver_follow_policy_migration"
	[ "$dns_direct_nameserver_follow_policy_setting" = 1 ]
)

# Default the DNS cache algorithm to ARC only when the option is missing.
dns_cache_algorithm_migration=$(sed -n '/^# Default the DNS cache algorithm/,/^fi$/p' "$MIGRATE")
(
	dns_cache_algorithm_setting=
	uci() {
		case "$*" in
			'-q get mihomox.mixin.dns_cache_algorithm') printf '%s\n' "$dns_cache_algorithm_setting" ;;
			'set mihomox.mixin.dns_cache_algorithm=arc') dns_cache_algorithm_setting=arc ;;
			*) return 1 ;;
		esac
	}
	eval "$dns_cache_algorithm_migration"
	[ "$dns_cache_algorithm_setting" = arc ]
	dns_cache_algorithm_setting=lru
	eval "$dns_cache_algorithm_migration"
	[ "$dns_cache_algorithm_setting" = lru ]
)

grep -q 'prune_missing_fake_ip_rule_sets' "$INIT_SCRIPT"
grep -q 'TRIM_LOGS_SH="$SH_DIR/trim_logs.sh"' "$INCLUDE_SCRIPT"
grep -q 'files/scripts/trim_logs.sh' "$ROOT_DIR/mihomox/Makefile"

for credential_script in "$INIT_DEFAULTS" "$MIGRATE" "$INIT_SCRIPT"; do
	grep -q 'ensure_credentials' "$credential_script"
done
grep -q 'ensure_windows_ncsi_fake_ip_filters' "$MIGRATE"

# bind_address and tproxy_rpf_rule_pref default only when missing (preserve custom values).
(
	bind_address_setting=
	rpf_pref_setting=
	uci() {
		case "$*" in
			'-q get mihomox.mixin.bind_address') printf '%s\n' "$bind_address_setting" ;;
			"set mihomox.mixin.bind_address=*") bind_address_setting='*' ;;
			'-q get mihomox.routing.tproxy_rpf_rule_pref') printf '%s\n' "$rpf_pref_setting" ;;
			'set mihomox.routing.tproxy_rpf_rule_pref=1023') rpf_pref_setting=1023 ;;
			*) return 1 ;;
		esac
	}
	mig_block=$(sed -n '/^# Bind all inbound addresses when bind_address is unset/,/^# commit$/p' "$MIGRATE" | sed '$d')
	eval "$mig_block" || true
	[ "$bind_address_setting" = '*' ]
	[ "$rpf_pref_setting" = 1023 ]
	bind_address_setting=192.168.1.1
	rpf_pref_setting=996
	eval "$mig_block" || true
	[ "$bind_address_setting" = 192.168.1.1 ]
	[ "$rpf_pref_setting" = 996 ]
)

echo "default settings tests passed"
