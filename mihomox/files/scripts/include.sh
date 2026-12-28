#!/bin/sh

# paths
HOME_DIR="/etc/mihomox"
BIN_DIR="$HOME_DIR/bin"
CORE_PATH="$BIN_DIR/mihomo"
CORE_VERSION_PATH="$BIN_DIR/mihomo.version"
PROFILES_DIR="$HOME_DIR/profiles"
SUBSCRIPTIONS_DIR="$HOME_DIR/subscriptions"
MIXIN_FILE_PATH="$HOME_DIR/mixin.yaml"
RUN_DIR="$HOME_DIR/run"
PROVIDERS_DIR="$RUN_DIR/providers"
RULE_PROVIDERS_DIR="$PROVIDERS_DIR/rule"
PROXY_PROVIDERS_DIR="$PROVIDERS_DIR/proxy"

# log
LOG_DIR="/var/log/mihomox"
APP_LOG_PATH="$LOG_DIR/app.log"
CORE_LOG_PATH="$LOG_DIR/core.log"
RUNTIME_LOG_HARD_MAX_BYTES=16777216
RUNTIME_LOG_HARD_KEEP_BYTES=1048576

# temp
TEMP_DIR="/var/run/mihomox"
RUN_PROFILE_PATH="$TEMP_DIR/config.yaml"
PID_FILE_PATH="$TEMP_DIR/mihomox.pid"
STARTED_FLAG_PATH="$TEMP_DIR/started.flag"
ROUTING_STATE_PATH="$TEMP_DIR/routing.state"
BRIDGE_NF_CALL_IPTABLES_FLAG_PATH="$TEMP_DIR/bridge_nf_call_iptables.flag"
BRIDGE_NF_CALL_IP6TABLES_FLAG_PATH="$TEMP_DIR/bridge_nf_call_ip6tables.flag"
SUBSCRIPTION_REFRESH_PENDING_PATH="$TEMP_DIR/subscription-refresh.pending"
SUBSCRIPTION_REFRESH_STATUS_PATH="$TEMP_DIR/subscription-refresh.status"
CACHE_DB_PATH="$TEMP_DIR/cache.db"
CACHE_MOUNT_PATH="$RUN_DIR/cache.db"
CACHE_SNAPSHOT_PATH="$HOME_DIR/cache.snapshot"

# ucode
UCODE_DIR="$HOME_DIR/ucode"
INCLUDE_UC="$UCODE_DIR/include.uc"
MIXIN_UC="$UCODE_DIR/mixin.uc"
HIJACK_UT="$UCODE_DIR/hijack.ut"

# scripts
SH_DIR="$HOME_DIR/scripts"
INCLUDE_SH="$SH_DIR/include.sh"
FIREWALL_INCLUDE_SH="$SH_DIR/firewall_include.sh"
CORE_UPDATE_SH="$SH_DIR/update_core.sh"
CHINA_IP_UPDATE_SH="$SH_DIR/update_china_ip.sh"
TRIM_LOGS_SH="$SH_DIR/trim_logs.sh"

# nftables
NFT_DIR="$HOME_DIR/nftables"
GEOIP_CN_NFT="$NFT_DIR/geoip_cn.nft"
GEOIP6_CN_NFT="$NFT_DIR/geoip6_cn.nft"

# functions
format_filesize() {
	local b; b=1
	local kb; kb=$((b * 1024))
	local mb; mb=$((kb * 1024))
	local gb; gb=$((mb * 1024))
	local tb; tb=$((gb * 1024))
	local pb; pb=$((tb * 1024))
	local size; size="$1"
	if [ -n "$size" ]; then
		if [ "$size" -lt "$kb" ]; then
			echo "$(awk "BEGIN {print $size / $b}") B"
		elif [ "$size" -lt "$mb" ]; then
			echo "$(awk "BEGIN {print $size / $kb}") KB"
		elif [ "$size" -lt "$gb" ]; then
			echo "$(awk "BEGIN {print $size / $mb}") MB"
		elif [ "$size" -lt "$tb" ]; then
			echo "$(awk "BEGIN {print $size / $gb}") GB"
		elif [ "$size" -lt "$pb" ]; then
			echo "$(awk "BEGIN {print $size / $tb}") TB"
		else
			echo "$(awk "BEGIN {print $size / $pb}") PB"
		fi
	fi
}

prepare_files() {
	if [ ! -d "$LOG_DIR" ]; then
		mkdir -p "$LOG_DIR"
	fi
	if [ ! -f "$APP_LOG_PATH" ]; then
		touch "$APP_LOG_PATH"
	fi
	if [ ! -f "$CORE_LOG_PATH" ]; then
		touch "$CORE_LOG_PATH"
	fi
	if [ ! -d "$TEMP_DIR" ]; then
		mkdir -p "$TEMP_DIR"
	fi
	if [ ! -d "$RUN_DIR" ]; then
		mkdir -p "$RUN_DIR"
	fi
}

trim_log_file() {
	local path="$1" max_bytes="$2" keep_bytes="$3"
	local size trim_tmp
	[ -f "$path" ] || return 0
	case "$max_bytes:$keep_bytes" in
		''|*[!0-9:]*|*:*[!0-9]*) return 1 ;;
	esac
	[ "$max_bytes" -gt 0 ] && [ "$keep_bytes" -gt 0 ] && [ "$keep_bytes" -lt "$max_bytes" ] || return 1
	size=$(wc -c < "$path" 2>/dev/null | tr -d '[:space:]') || return 1
	case "$size" in ''|*[!0-9]*) return 1 ;; esac
	[ "$size" -gt "$max_bytes" ] || return 0
	trim_tmp="$path.trim.$$"
	tail -c "$keep_bytes" "$path" > "$trim_tmp" 2>/dev/null || {
		rm -f "$trim_tmp"
		return 1
	}
	# The core keeps the original file open with O_APPEND. Rewriting the same
	# inode avoids a stale descriptor writing into an unlinked file.
	cat "$trim_tmp" > "$path" 2>/dev/null || {
		rm -f "$trim_tmp"
		return 1
	}
	rm -f "$trim_tmp"
}

trim_runtime_logs() {
	trim_log_file "$APP_LOG_PATH" "$RUNTIME_LOG_HARD_MAX_BYTES" "$RUNTIME_LOG_HARD_KEEP_BYTES" || \
		log "Log" "Unable to trim app log to the hard size limit."
	trim_log_file "$CORE_LOG_PATH" "$RUNTIME_LOG_HARD_MAX_BYTES" "$RUNTIME_LOG_HARD_KEEP_BYTES" || \
		log "Log" "Unable to trim core log to the hard size limit."
}

# Normalise a downloaded China-IP list (IPv4 and IPv6 CIDRs in one file) into
# "$output4" and "$output6" and record rejected lines in "$bad_log" (first hit
# is enough for the operator log). nft rejects octets with leading zeroes
# (010.1.2.0/24) and prefixes above 32/128, so both are rejected here instead of
# failing later at nft apply time.
normalise_china_ip_list() {
	local input="$1"
	local output4="$2"
	local output6="$3"
	local bad_log="$4"

	: > "$bad_log"
	: > "$output4"
	: > "$output6"
	tr -d '\r' < "$input" | sed -e '/^[[:space:]]*$/d' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' > "$input.raw"
	if ! awk -v bad_log="$bad_log" -v v4="$output4.raw" -v v6="$output6.raw" '
		function reject(line) {
			print NR ": " line > bad_log
			invalid = 1
		}
		function octet(value) {
			return value ~ /^[0-9]+$/ && value !~ /^0[0-9]/ && length(value) <= 3 && value + 0 <= 255
		}
		BEGIN {
			printf "" > v4
			printf "" > v6
		}
		{
			if (index($0, ":") > 0) {
				if ($0 !~ /^[0-9A-Fa-f:][0-9A-Fa-f:]*\/[0-9][0-9]*$/) {
					reject($0)
					next
				}
				split($0, parts, "/")
				if (parts[2] + 0 > 128 || parts[2] ~ /^0[0-9]/) {
					reject($0)
					next
				}
				print $0 >> v6
				count6++
				next
			}
			if (split($0, parts, "/") != 2 || parts[2] !~ /^[0-9]+$/ || parts[2] ~ /^0[0-9]/ || parts[2] + 0 > 32)
				reject($0)
			else if (split(parts[1], octets, ".") != 4)
				reject($0)
			else if (!octet(octets[1]) || !octet(octets[2]) || !octet(octets[3]) || !octet(octets[4]))
				reject($0)
			else {
				print $0 >> v4
				count4++
			}
		}
		END { exit (invalid || count4 + count6 == 0) }
	' "$input.raw"; then
		rm -f "$input.raw" "$output4.raw" "$output6.raw"
		return 1
	fi
	rm -f "$input.raw"
	sort -u "$output4.raw" > "$output4"
	sort -u "$output6.raw" > "$output6"
	rm -f "$output4.raw" "$output6.raw"

	[ "$(( $(wc -l < "$output4") + $(wc -l < "$output6") ))" -gt 100 ]
}

prune_missing_fake_ip_rule_sets() {
	local profile="$1"
	local providers_file entries_file entry name
	[ -s "$profile" ] || return 0
	command -v yq >/dev/null 2>&1 || return 1

	providers_file="$TEMP_DIR/fake-ip-providers.$$"
	entries_file="$TEMP_DIR/fake-ip-entries.$$"
	if ! yq -M e -r '(.rule-providers // {}) | keys | .[]' "$profile" > "$providers_file" 2>/dev/null; then
		rm -f "$providers_file" "$entries_file"
		return 1
	fi
	if ! yq -M e -r '(.dns."fake-ip-filter" // [])[]' "$profile" > "$entries_file" 2>/dev/null; then
		rm -f "$providers_file" "$entries_file"
		return 1
	fi

	while IFS= read -r entry; do
		case "$entry" in
			RULE-SET,*|rule-set:*) ;;
			*) continue ;;
		esac
		name="${entry#RULE-SET,}"
		name="${name#rule-set:}"
		name="${name%%,*}"
		[ -n "$name" ] || continue
		grep -Fxq "$name" "$providers_file" && continue
		MIHOMOX_DROP_ENTRY="$entry" yq -M e -i \
			'.dns."fake-ip-filter" = [.dns."fake-ip-filter"[] | select(. != strenv(MIHOMOX_DROP_ENTRY))]' \
			"$profile" 2>/dev/null || {
				rm -f "$providers_file" "$entries_file"
				return 1
			}
		log "Profile" "Removed fake-ip-filter entry for missing rule-set: $entry"
	done < "$entries_file"

	rm -f "$providers_file" "$entries_file"
	return 0
}

cache_mounted() {
	grep -qs " $CACHE_MOUNT_PATH " /proc/mounts
}

prepare_cache() {
	if [ ! -d "$RUN_DIR" ]; then
		mkdir -p "$RUN_DIR"
	fi
	if [ ! -s "$CACHE_DB_PATH" ] && [ -s "$CACHE_SNAPSHOT_PATH" ]; then
		cp -p "$CACHE_SNAPSHOT_PATH" "$CACHE_DB_PATH" 2>/dev/null || \
			log "Cache" "Unable to restore selection cache snapshot."
	fi
	# Move the old cache out of /etc once, then keep it on tmpfs.
	if [ -f "$CACHE_MOUNT_PATH" ] && [ ! -L "$CACHE_MOUNT_PATH" ] && ! cache_mounted; then
		if [ ! -s "$CACHE_DB_PATH" ]; then
			cp -p "$CACHE_MOUNT_PATH" "$CACHE_DB_PATH" 2>/dev/null || {
				log "Cache" "Unable to migrate cache.db to runtime storage."
				return 1
			}
		fi
		rm -f "$CACHE_MOUNT_PATH"
	fi
	[ -e "$CACHE_DB_PATH" ] || : > "$CACHE_DB_PATH"
	if cache_mounted; then
		return 0
	fi
	# Remove a fallback symlink left by an earlier start before trying bind again.
	if [ -L "$CACHE_MOUNT_PATH" ]; then
		rm -f "$CACHE_MOUNT_PATH"
	fi
	[ -e "$CACHE_MOUNT_PATH" ] || : > "$CACHE_MOUNT_PATH"
	if command -v mount >/dev/null 2>&1 && \
		mount --bind "$CACHE_DB_PATH" "$CACHE_MOUNT_PATH" >/dev/null 2>&1; then
		return 0
	fi
	# Kernel/filesystem without file bind mounts: fall back to a symlink.
	rm -f "$CACHE_MOUNT_PATH"
	ln -s "$CACHE_DB_PATH" "$CACHE_MOUNT_PATH" || return 1
}

persist_cache_snapshot() {
	[ -s "$CACHE_DB_PATH" ] || return 0
	if [ -s "$CACHE_SNAPSHOT_PATH" ] && cmp -s "$CACHE_DB_PATH" "$CACHE_SNAPSHOT_PATH" 2>/dev/null; then
		return 0
	fi
	local snapshot_tmp="$CACHE_SNAPSHOT_PATH.$$"
	cp -p "$CACHE_DB_PATH" "$snapshot_tmp" 2>/dev/null || {
		log "Cache" "Unable to save selection cache snapshot."
		rm -f "$snapshot_tmp"
		return 1
	}
	mv -f "$snapshot_tmp" "$CACHE_SNAPSHOT_PATH" || {
		log "Cache" "Unable to install selection cache snapshot."
		rm -f "$snapshot_tmp"
		return 1
	}
}

cleanup_cache() {
	if cache_mounted; then
		umount "$CACHE_MOUNT_PATH" >/dev/null 2>&1 || log "Cache" "Unable to unmount runtime cache mount."
	fi
}

log() {
	echo "[$(date "+%Y-%m-%d %H:%M:%S")] [$1] $2" >> "$APP_LOG_PATH"
}

# BusyBox upgrades can repoint /sbin/ip back to BusyBox, whose ip applet lacks
# -j, tuntap and "rule pref". ip-full is a runtime dependency; call it directly.
ip() {
	if [ -x /usr/libexec/ip-full ]; then
		/usr/libexec/ip-full "$@"
	else
		command ip "$@"
	fi
}

# Required policy routes fail visibly instead of leaving broken firewall state.
ip_must() {
	local err
	if err=$(ip "$@" 2>&1 >/dev/null); then
		return 0
	fi
	case "$err" in *"File exists"*) return 0 ;; esac
	log "Routing" "ip $* failed: $(printf '%s' "$err" | head -n 1)"
	return 1
}

# Reverse-path source validation uses iif lo when src_valid_mark=1. Keep its
# main-table lookup ahead of the TPROXY mark rule and before mwan3/Tailscale.
get_tproxy_rpf_rule_pref() {
	local stored_pref base_pref
	base_pref="$1"
	is_uint "$base_pref" || base_pref=1024
	stored_pref=$(uci -q get mihomox.routing.tproxy_rpf_rule_pref 2>/dev/null)
	if is_uint "$stored_pref" && [ "$stored_pref" -lt "$base_pref" ] && [ "$stored_pref" -gt 0 ]; then
		printf '%s\n' "$stored_pref"
		return 0
	fi
	printf '%s\n' "$((base_pref > 0 ? base_pref - 1 : 0))"
}

# Remove stale reverse-path rules for this mark (e.g. after changing pref on
# reload) without touching unrelated iif lo policy rules.
remove_tproxy_rpf_rules() {
	local mark_mask line pref
	mark_mask="$1"
	ip -4 rule show 2>/dev/null | while IFS= read -r line; do
		case "$line" in
			*"fwmark $mark_mask iif lo lookup main"*) ;;
			*) continue ;;
		esac
		pref=${line%%:*}
		case "$pref" in ''|*[!0-9]*) continue ;; esac
		ip -4 rule del pref "$pref" iif lo fwmark "$mark_mask" table main >/dev/null 2>&1 || true
	done
}

generate_secret() {
	local secret
	secret=$(hexdump -v -n 32 -e '1/1 "%02x"' /dev/urandom) || return 1
	[ "${#secret}" -eq 64 ] || return 1
	case "$secret" in *[!0123456789abcdef]*) return 1 ;; esac
	printf '%s\n' "$secret"
}

# Fill missing credentials with the fixed default while preserving all existing
# values, including user-selected 2333 credentials. Disabled authentication
# sections may intentionally have no password and stay empty.
ensure_credentials() {
	local api_secret index auth_section auth_enabled auth_password

	MIHOMOX_CREDENTIALS_CHANGED=0
	api_secret=$(uci -q get mihomox.mixin.api_secret)
	if [ -z "$api_secret" ]; then
		uci set mihomox.mixin.api_secret=2333 || return 1
		MIHOMOX_CREDENTIALS_CHANGED=1
	fi

	# UCI's type index addresses both named and anonymous sections.
	index=0
	while uci -q get "mihomox.@authentication[$index]" >/dev/null; do
		auth_section="mihomox.@authentication[$index]"
		auth_enabled=$(uci -q get "$auth_section.enabled")
		auth_password=$(uci -q get "$auth_section.password")
		if [ "$auth_enabled" = "1" ] && [ -z "$auth_password" ]; then
			uci set "$auth_section.password=2333" || return 1
			MIHOMOX_CREDENTIALS_CHANGED=1
		fi
		index=$((index + 1))
	done
}

ensure_windows_ncsi_fake_ip_filters() {
	local domains domain

	case "$(uci -q get mihomox.mixin.fake_ip_filter)" in
		1|auto) ;;
		*) return 0 ;;
	esac
	case "$(uci -q get mihomox.mixin.fake_ip_filter_mode)" in
		''|blacklist) ;;
		*) return 0 ;;
	esac
	domains=$(uci -q get mihomox.mixin.fake_ip_filters)
	for domain in dns.msftncsi.com www.msftncsi.com www.msftconnecttest.com; do
		case " $domains " in
			*" $domain "*) ;;
			*)
				uci add_list mihomox.mixin.fake_ip_filters="$domain" || return 1
				domains="$domains $domain"
				;;
		esac
	done
}

is_valid_cron() {
	[ "$#" -eq 1 ] || return 1
	[ -n "$1" ] || return 1
	printf '%s\n' "$1" | awk '
		BEGIN { valid = 1 }
		NR != 1 || NF != 5 { valid = 0; exit }
		{
			for (i = 1; i <= NF; i++)
				if ($i !~ /^[0-9*\/,\-]+$/)
					valid = 0
		}
		END { exit !valid }
	'
}

is_uint() {
	[ "$#" -eq 1 ] || return 1
	[ -n "$1" ] && [ "${#1}" -le 10 ] || return 1
	case "$1" in *[!0-9]*) return 1 ;; esac
	return 0
}

is_safe_identifier() {
	[ "$#" -eq 1 ] || return 1
	[ -n "$1" ] && [ "${#1}" -le 64 ] || return 1
	case "$1" in *[!A-Za-z0-9_.-]*) return 1 ;; esac
	return 0
}

is_valid_mark() {
	[ "$#" -eq 1 ] || return 1
	printf '%s\n' "$1" | grep -Eq '^(0[xX][0-9A-Fa-f]+|[0-9]+)$'
}

is_valid_cidr6() {
	[ "$#" -eq 1 ] || return 1
	printf '%s\n' "$1" | awk '
		/^[0-9A-Fa-f:]+:[0-9A-Fa-f:]*\/[0-9]{1,3}$/ {
			split($0, parts, "/")
			if (parts[2] !~ /^0[0-9]/ && parts[2] + 0 <= 128)
				exit 0
		}
		{ exit 1 }
	'
}
