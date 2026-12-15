#!/bin/sh

. "$IPKG_INSTROOT/etc/mihomox/scripts/include.sh"

enabled=`uci get mihomox.config.enabled`

restore_enabled=0
cleanup() {
	if [ "$restore_enabled" = 1 ]; then
		restore_enabled=0
		uci set mihomox.config.enabled=0
		uci commit mihomox
		/etc/init.d/mihomox restart >/dev/null 2>&1 || true
	fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

if [ "$enabled" = "0" ]; then
	uci set mihomox.config.enabled=1
	uci commit mihomox
	restore_enabled=1
	/etc/init.d/mihomox restart >/dev/null 2>&1
fi

echo \
"
# MihomoX Debug Info
## system
\`\`\`shell
`
cat /etc/openwrt_release
`
\`\`\`
## kernel
\`\`\`
`
uname -a
`
\`\`\`
## application
\`\`\`
`
if [ -x "/bin/opkg" ]; then
	opkg list-installed "mihomox"
	opkg list-installed "luci-app-mihomox"
elif [ -x "/usr/bin/apk" ]; then
	apk list -I "mihomox"
	apk list -I "luci-app-mihomox"
fi
`
\`\`\`
## config
\`\`\`json
`
ucode -S -e '
import { cursor } from "uci";

const uci = cursor();

const config = uci.get_all("mihomox");
const result = {};

for (let section_id in config) {
	const section = config[section_id];
	const section_type = section[".type"];
	if (result[section_type] == null) {
		result[section_type] = [];
	}
	push(result[section_type], section);
}
for (let section_type in result) {
	for (let section in result[section_type]) {
		delete section[".anonymous"];
		delete section[".type"];
		delete section[".name"];
		delete section[".index"];
	}
}
if (exists(result, "mixin")) {
	for (let x in result["mixin"]) {
		if (exists(x, "api_secret")) {
			x["api_secret"] = "*";
		}
	}
}
if (exists(result, "authentication")) {
	for (let x in result["authentication"]) {
		if (exists(x, "password")) {
			x["password"] = "*";
		}
	}
}
if (exists(result, "subscription")) {
	for (let x in result["subscription"]) {
		if (exists(x, "url")) {
			x["url"] = "*";
		}
		if (exists(x, "info_url")) {
			x["info_url"] = "*";
		}
	}
}
if (exists(result, "subscription_header")) {
	for (let x in result["subscription_header"]) {
		if (exists(x, "value")) {
			x["value"] = "*";
		}
	}
}
for (let section_type in result) {
	for (let x in result[section_type]) {
		for (let key in x) {
			if (match(key, /(^|_)(url|info_url|api_secret|api_tls_key|api_tls_ech_key|private_key|download_url|mirror_prefix|ui_url|geosite_url|geoip_.*_url|password|token)$/))
				x[key] = "*";
		}
	}
}
if (exists(result, "lan_access_control")) {
	for (let x in result["lan_access_control"]) {
		if (exists(x, "ip")) {
			for (let i = 0; i < length(x["ip"]); i++) {
				x["ip"][i] = "*";
			}
		}
		if (exists(x, "ip6")) {
			for (let i = 0; i < length(x["ip6"]); i++) {
				x["ip6"][i] = "*";
			}
		}
		if (exists(x, "mac")) {
			for (let i = 0; i < length(x["mac"]); i++) {
				x["mac"][i] = "*";
			}
		}
	}
}
delete result["status"];
delete result["editor"];
delete result["log"];
print(result);
'
`
\`\`\`
## profile
\`\`\`json
`
ucode -S -e '
import { popen } from "fs";

function desensitize_proxies(proxies) {
	for (let x in proxies) {
		if (exists(x, "server")) {
			x["server"] = "*";
		}
		if (exists(x, "servername")) {
			x["servername"] = "*";
		}
		if (exists(x, "sni")) {
			x["sni"] = "*";
		}
		if (exists(x, "port")) {
			x["port"] = "*";
		}
		if (exists(x, "ports")) {
			x["ports"] = "*";
		}
		if (exists(x, "port-range")) {
			x["port-range"] = "*";
		}
		if (exists(x, "uuid")) {
			x["uuid"] = "*";
		}
		if (exists(x, "private-key")) {
			x["private-key"] = "*";
		}
		if (exists(x, "public-key")) {
			x["public-key"] = "*";
		}
		if (exists(x, "token")) {
			x["token"] = "*";
		}
		if (exists(x, "username")) {
			x["username"] = "*";
		}
		if (exists(x, "password")) {
			x["password"] = "*";
		}
	}
}

function desensitize_profile() {
	let profile = {};
	const process = popen("yq -M -p yaml -o json /var/run/mihomox/config.yaml");
	if (process) {
		// Read fully: json() on a handle fails on 1024-byte chunk boundaries.
		profile = json(process.read("all"));
		if (exists(profile, "secret")) {
			profile["secret"] = "*";
		}
		if (exists(profile, "tls")) {
			if (exists(profile["tls"], "private-key")) {
				profile["tls"]["private-key"] = "*";
			}
			if (exists(profile["tls"], "ech-key")) {
				profile["tls"]["ech-key"] = "*";
			}
		}
		if (exists(profile, "authentication")) {
			profile["authentication"] = [];
		}
		if (exists(profile, "proxy-providers")) {
			for (let x in profile["proxy-providers"]) {
				if (exists(profile["proxy-providers"][x], "url")) {
					profile["proxy-providers"][x]["url"] = "*";
				}
				if (exists(profile["proxy-providers"][x], "payload")) {
					desensitize_proxies(profile["proxy-providers"][x]["payload"]);
				}
			}
		}
		if (exists(profile, "rule-providers")) {
			for (let x in profile["rule-providers"])
				if (exists(profile["rule-providers"][x], "url"))
					profile["rule-providers"][x]["url"] = "*";
		}
		if (exists(profile, "external-ui-url"))
			profile["external-ui-url"] = "*";
		if (exists(profile, "geox-url"))
			profile["geox-url"] = {};
		if (exists(profile, "proxies")) {
			desensitize_proxies(profile["proxies"]);
		}
		process.close();
	}
	return profile;
}

print(desensitize_profile());
'
`
\`\`\`
## ip rule
\`\`\`
`
ip rule list
`
\`\`\`
## ip route
\`\`\`
TPROXY:
`
ip route list table "$(uci get mihomox.routing.tproxy_route_table)"
`

TUN:
`
ip route list table "$(uci get mihomox.routing.tun_route_table)"
`
\`\`\`
## ip6 rule
\`\`\`
`
ip -6 rule list
`
\`\`\`
## ip6 route
\`\`\`
TPROXY:
`
ip -6 route list table "$(uci get mihomox.routing.tproxy_route_table)"
`

TUN:
`
ip -6 route list table "$(uci get mihomox.routing.tun_route_table)"
`
\`\`\`
## nftables
\`\`\`
`
nft list table inet mihomox
`
\`\`\`
## service
\`\`\`json
`
/etc/init.d/mihomox info
`
\`\`\`
"
