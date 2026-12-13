#!/bin/sh

set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/mihomox-import-nikki.XXXXXX")
trap 'rm -rf "$TEST_DIR"' EXIT HUP INT TERM

mkdir -p "$TEST_DIR/etc/config" "$TEST_DIR/etc/nikki/profiles" \
	"$TEST_DIR/etc/mihomox" "$TEST_DIR/bin"
printf 'config nikki\n' > "$TEST_DIR/etc/config/nikki"
printf 'profile\n' > "$TEST_DIR/etc/nikki/profiles/profile.yaml"

# Point the installed script at an isolated filesystem tree.
sed \
	-e "s|/etc/config|$TEST_DIR/etc/config|g" \
	-e "s|/etc/nikki|$TEST_DIR/etc/nikki|g" \
	-e "s|/etc/mihomox|$TEST_DIR/etc/mihomox|g" \
	"$ROOT_DIR/mihomox/files/uci-defaults/import_nikki.sh" > "$TEST_DIR/import_nikki.sh"

cat > "$TEST_DIR/bin/uci" <<'EOF'
#!/bin/sh
case "$*" in
	'-q get mihomox.config.init') echo 1 ;;
	*) exit 0 ;;
esac
EOF
cat > "$TEST_DIR/bin/cp" <<'EOF'
#!/bin/sh
case "$*" in
	*'/etc/nikki/profiles/'*) exit 1 ;;
esac
exec /bin/cp "$@"
EOF
chmod +x "$TEST_DIR/bin/uci" "$TEST_DIR/bin/cp"

if PATH="$TEST_DIR/bin:/usr/bin:/bin" /bin/sh "$TEST_DIR/import_nikki.sh" 2>/dev/null; then
	echo "Nikki import unexpectedly succeeded after a profile-copy failure" >&2
	exit 1
fi

[ ! -e "$TEST_DIR/etc/config/mihomox.new" ]
echo 'Nikki import failure handling tests passed'
