#!/bin/sh

# Import an existing Nikki installation once, without changing Nikki's files.

abort_import() {
	echo "Nikki import failed: $1" >&2
	exit 1
}

[ -s /etc/config/nikki ] || exit 0
[ "$(uci -q get mihomox.config.init)" = "1" ] || exit 0

for dir in profiles subscriptions; do
	[ -d "/etc/nikki/$dir" ] || continue
	mkdir -p "/etc/mihomox/$dir"
	cp -fpR "/etc/nikki/$dir/." "/etc/mihomox/$dir/" || abort_import "unable to copy $dir"
done

if [ -f /etc/nikki/mixin.yaml ]; then
	cp -fp /etc/nikki/mixin.yaml /etc/mihomox/mixin.yaml || abort_import "unable to copy mixin.yaml"
fi

cp -fp /etc/config/nikki /etc/config/mihomox.new || abort_import "unable to copy UCI config"
sed -i "s/'nikki'/'mihomox'/g; s/\"nikki\"/\"mihomox\"/g" /etc/config/mihomox.new || abort_import "unable to convert UCI config"
mv -f /etc/config/mihomox.new /etc/config/mihomox || abort_import "unable to install UCI config"

uci -q delete mihomox.config.init
uci set mihomox.config.enabled=0
uci set mihomox.routing.cgroup_name=mihomox
uci set mihomox.routing.dummy_device=mihomox-dummy
uci set mihomox.mixin.tun_device=mihomox
uci set mihomox.core.channel="$(uci -q get mihomox.core.channel || echo Prerelease-Alpha)"
uci set mihomox.core.architecture="$(uci -q get mihomox.core.architecture || echo auto)"
uci set mihomox.core.mirror_prefix="$(uci -q get mihomox.core.mirror_prefix || true)"
uci set mihomox.core.download_url="$(uci -q get mihomox.core.download_url || true)"
uci commit mihomox

exit 0
