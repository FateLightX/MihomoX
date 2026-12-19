#!/bin/sh

set -eu

# Functional test for the China IP updater:
#   * one mixed IPv4/IPv6 list is downloaded and split into both nft sets;
#   * a rejected CIDR is reported with its line number instead of being swallowed;
#   * an nft rejection reports nft's own first error line;
#   * the offending list survives the trap that wipes the temp directory.

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/mihomox-china-ip-fail.XXXXXX")
trap 'rm -rf "$TEST_DIR"' EXIT HUP INT TERM

mkdir -p "$TEST_DIR/scripts" "$TEST_DIR/bin" "$TEST_DIR/home/nftables" \
	"$TEST_DIR/run" "$TEST_DIR/log" "$TEST_DIR/keep"

# Redirect the packaged paths into the sandbox.
sed \
	-e 's|^HOME_DIR="/etc/mihomox"|HOME_DIR="'"$TEST_DIR"'/home"|' \
	-e 's|^LOG_DIR="/var/log/mihomox"|LOG_DIR="'"$TEST_DIR"'/log"|' \
	-e 's|^TEMP_DIR="/var/run/mihomox"|TEMP_DIR="'"$TEST_DIR"'/run"|' \
	"$ROOT_DIR/mihomox/files/scripts/include.sh" > "$TEST_DIR/scripts/include.sh"
cp "$ROOT_DIR/mihomox/files/scripts/update_china_ip.sh" "$TEST_DIR/scripts/update_china_ip.sh"

cat > "$TEST_DIR/bin/uci" <<'UCI'
#!/bin/sh
exit 1
UCI

cat > "$TEST_DIR/bin/curl" <<'CURL'
#!/bin/sh
out=""
url=""
while [ "$#" -gt 0 ]; do
	case "$1" in
		-o) out="$2"; shift 2 ;;
		--proto|--proto-redir|--connect-timeout|--max-time) shift 2 ;;
		-*) shift ;;
		*) url="$1"; shift ;;
	esac
done
[ -z "${CURL_COUNT_FILE:-}" ] || printf '%s\n' "$url" >> "$CURL_COUNT_FILE"
if [ -z "${CURL_SRC:-}" ] || [ ! -f "$CURL_SRC" ]; then
	echo "curl: (22) The requested URL returned error: 404" >&2
	exit 22
fi
cp "$CURL_SRC" "$out"
CURL

cat > "$TEST_DIR/bin/nft" <<'NFT'
#!/bin/sh
# NFT_SET=1 simulates a live mihomox set; NFT_FAIL=1 makes validation fail.
case "$*" in
	--version) echo "nftables v1.0.9 (Old Doc Yak #3)" ;;
	"list set "*)
		[ "${NFT_SET:-0}" = "1" ] || exit 1
		;;
	*-c*-f*)
		if [ "${NFT_FAIL:-0}" = "1" ]; then
			echo "Error: Could not process rule: File exists" >&2
			exit 1
		fi
		;;
esac
exit 0
NFT

chmod 0755 "$TEST_DIR/bin/uci" "$TEST_DIR/bin/curl" "$TEST_DIR/bin/nft"

# 60 IPv4 + 60 IPv6 entries so the >100 entry guard passes.
make_mixed_list() {
	path="$1"
	i=1
	: > "$path"
	while [ "$i" -le 60 ]; do
		printf '10.%s.0.0/16\n' "$i" >> "$path"
		printf '2001:db8:%x::/48\n' "$i" >> "$path"
		i=$((i + 1))
	done
}

run_update() {
	PATH="$TEST_DIR/bin:$PATH" \
	MIHOMOX_KEEP_FAILED_DIR="$TEST_DIR/keep" \
	CURL_SRC="$CURL_SRC" \
	CURL_COUNT_FILE="${CURL_COUNT_FILE:-}" \
	NFT_FAIL="${NFT_FAIL:-0}" \
	NFT_SET="${NFT_SET:-0}" \
	sh "$TEST_DIR/scripts/update_china_ip.sh"
}

LOG="$TEST_DIR/log/app.log"
CN4="$TEST_DIR/home/nftables/geoip_cn.nft"
CN6="$TEST_DIR/home/nftables/geoip6_cn.nft"
CURL_COUNT="$TEST_DIR/curl-count"

# --- baseline: one download fills both families -----------------------------
make_mixed_list "$TEST_DIR/good.txt"
CURL_SRC="$TEST_DIR/good.txt"
CURL_COUNT_FILE="$CURL_COUNT"
run_update
[ -s "$CN4" ]
[ -s "$CN6" ]
[ "$(wc -l < "$CURL_COUNT")" -eq 1 ]
[ "$(grep -c 'elements = {' "$CN4")" = "1" ]
[ "$(grep -c 'elements = {' "$CN6")" = "1" ]
grep -q '10\.1\.0\.0/16,' "$CN4"
grep -q '2001:db8:1::/48,' "$CN6"
[ ! -e "$TEST_DIR/keep/mihomox_china_ip_failed_ipv4.txt" ]

before4=$(cat "$CN4")
before6=$(cat "$CN6")

# --- leading-zero octet is rejected with its line number -------------------
make_mixed_list "$TEST_DIR/bad4.txt"
printf '010.1.2.0/24\n' >> "$TEST_DIR/bad4.txt"
CURL_SRC="$TEST_DIR/bad4.txt"
CURL_COUNT_FILE=""

status=0
run_update || status=$?
[ "$status" -ne 0 ]
[ "$(cat "$CN4")" = "$before4" ]
[ "$(cat "$CN6")" = "$before6" ]
[ -f "$TEST_DIR/keep/mihomox_china_ip_failed_ipv4.txt" ]
grep -qx '010\.1\.2\.0/24' "$TEST_DIR/keep/mihomox_china_ip_failed_ipv4.txt"
grep -q 'format check rejected line 121: 010.1.2.0/24' "$LOG"
grep -q 'failed validation; try the next source' "$LOG"
grep -q 'every source failed' "$LOG"

# --- out-of-range prefix is rejected too -----------------------------------
make_mixed_list "$TEST_DIR/badprefix4.txt"
printf '192.0.2.0/33\n' >> "$TEST_DIR/badprefix4.txt"
CURL_SRC="$TEST_DIR/badprefix4.txt"

status=0
run_update || status=$?
[ "$status" -ne 0 ]
grep -q 'line 121: 192.0.2.0/33' "$LOG"

# --- IPv6 prefix above 128 is rejected -------------------------------
make_mixed_list "$TEST_DIR/bad6.txt"
printf '2001:db8:ffff::/129\n' >> "$TEST_DIR/bad6.txt"
CURL_SRC="$TEST_DIR/bad6.txt"

status=0
run_update || status=$?
[ "$status" -ne 0 ]
grep -q 'line 121: 2001:db8:ffff::/129' "$LOG"

# --- nft rejection reports nft's first error and keeps the list ------------
make_mixed_list "$TEST_DIR/new4.txt"
printf '198.51.100.0/24\n' >> "$TEST_DIR/new4.txt"
CURL_SRC="$TEST_DIR/new4.txt"
NFT_FAIL=1

status=0
run_update || status=$?
[ "$status" -ne 0 ]
[ "$(cat "$CN4")" = "$before4" ]
grep -q 'nft rejected the candidate file' "$LOG"
grep -q 'Error: Could not process rule: File exists' "$LOG"
grep -q 'nftables v1.0.9' "$LOG"
grep -q 'source kept at .*mihomox_china_ip_failed_ipv4.txt' "$LOG"

# --- same, but the live set path (flush + add element) fails ---------------
rm -f "$TEST_DIR/keep/mihomox_china_ip_failed_ipv4.txt"
: > "$LOG"
make_mixed_list "$TEST_DIR/new4b.txt"
printf '203.0.113.0/24\n' >> "$TEST_DIR/new4b.txt"
CURL_SRC="$TEST_DIR/new4b.txt"
NFT_SET=1
NFT_FAIL=1

status=0
run_update || status=$?
[ "$status" -ne 0 ]
[ "$(cat "$CN4")" = "$before4" ]
grep -q 'nft set update failed (nft rejected the update)' "$LOG"
grep -q 'Error: Could not process rule: File exists' "$LOG"
[ -f "$TEST_DIR/keep/mihomox_china_ip_failed_ipv4.txt" ]
grep -qx '203\.0\.113\.0/24' "$TEST_DIR/keep/mihomox_china_ip_failed_ipv4.txt"

# --- a later successful run still installs a changed list ------------------
make_mixed_list "$TEST_DIR/final.txt"
printf '203.0.113.0/24\n' >> "$TEST_DIR/final.txt"
CURL_SRC="$TEST_DIR/final.txt"
NFT_SET=0
NFT_FAIL=0
status=0
run_update || status=$?
[ "$status" -eq 0 ]
grep -q 'list updated from' "$LOG"
grep -q '203\.0\.113\.0/24' "$CN4"
for leftover in "$TEST_DIR/run"/china-ip-*-error; do
	[ ! -e "$leftover" ]
done

# --- IPv6-only list still refreshes china_ip6 and leaves china_ip untouched -
: > "$LOG"
rm -f "$TEST_DIR/keep/mihomox_china_ip_failed_ipv4.txt"
before4=$(cat "$CN4")
{
	i=1
	while [ "$i" -le 120 ]; do
		printf '2001:db8:%x::/48\n' "$i"
		i=$((i + 1))
	done
} > "$TEST_DIR/v6only.txt"
CURL_SRC="$TEST_DIR/v6only.txt"
status=0
run_update || status=$?
[ "$status" -eq 0 ]
[ "$(cat "$CN4")" = "$before4" ]
grep -q 'ipv4 list has no entries' "$LOG"
grep -q '2001:db8:1::/48,' "$CN6"

echo "China IP failure diagnostics tests passed"
