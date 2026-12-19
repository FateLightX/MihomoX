'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');

const source = fs.readFileSync(path.join(
    __dirname,
    '../luci-app-mihomox/htdocs/luci-static/resources/view/mihomox/mixin.js'
), 'utf8');

for (const option of [
    'bind_address',
    'lan_allowed_ips',
    'lan_disallowed_ips',
    'dns_cache_max_size',
    'dns_ipv6_timeout',
    'dns_fallback_lazy_query',
    'fake_ip_disable_mapping',
    'sniffer_skip_src_addresses',
    'sniffer_skip_dst_addresses'
]) {
    assert.ok(source.includes(`'${option}'`), `missing LuCI option: ${option}`);
}

for (const ruleType of [
    'IP-CIDR6', 'IP-ASN', 'SRC-IP-CIDR', 'SRC-PORT', 'NETWORK',
    'PROCESS-PATH', 'IN-NAME', 'REMATCH-NAME', 'SUB-RULE', 'MATCH'
]) {
    assert.ok(source.includes(`'${ruleType}'`), `missing rule type hint: ${ruleType}`);
}

assert.ok(source.includes("value === 'mrs'"), 'MRS format validation is missing');
assert.ok(source.includes("behaviorOption.formvalue(section_id) === 'classical'"), 'MRS/Classical guard is missing');
assert.ok(source.includes("description = _('Bytes; 0 means unlimited.')"), 'size limit unit is missing');
assert.ok(source.includes('mihomox.inlineDescriptions'), 'tips must render inline beside their fields');
assert.ok(source.includes('ensureAuthenticationTableLayout'), 'authentication table layout repair is missing');
assert.ok(
    source.includes('#cbi-mihomox-authentication .cbi-section-table td[data-name="password"] .control-group'),
    'authentication password control layout is not scoped to the authentication table'
);
assert.ok(source.includes('flex-wrap: nowrap;'), 'authentication password controls may still wrap');
assert.ok(source.includes('width: 40%;'), 'authentication username and password columns must stay balanced');
for (const option of ['ui_url', 'geosite_url', 'geoip_mmdb_url', 'geoip_dat_url', 'geoip_asn_url']) {
    assert.ok(
        new RegExp(`'${option}'[\\s\\S]{0,240}validateURL\\(value\\)`).test(source),
        `${option} must validate URL syntax`
    );
}
for (const [option, url] of Object.entries({
    geosite_url: 'https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geosite.dat',
    geoip_mmdb_url: 'https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geoip.metadb',
    geoip_dat_url: 'https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geoip.dat',
    geoip_asn_url: 'https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/GeoLite2-ASN.mmdb'
})) {
    const start = source.indexOf(`'${option}'`);
    assert.ok(start >= 0 && source.slice(start, start + 400).includes(`o.default = '${url}'`), `${option} default URL must match`);
}
for (const option of ['api_tls_cert', 'api_tls_key', 'api_tls_ech_key']) {
    assert.ok(
        new RegExp(`'${option}'[\\s\\S]{0,180}\\.datatype = 'file'`).test(source),
        `${option} must validate file path syntax`
    );
}
assert.ok(/'ui_path'[\s\S]{0,180}\.datatype = 'directory'/.test(source), 'UI path must validate directory syntax');
assert.ok(/'url', _\('Url'\)[\s\S]{0,280}validateURL\(value\)/.test(source), 'HTTP rule providers must validate URL syntax');
assert.ok(source.includes('function validateDomainPattern'), 'domain pattern validation is missing');
assert.ok(source.includes('function validateFakeIPRule'), 'Fake-IP rule validation is missing');
assert.ok(source.includes('function validateTLSBundle'), 'TLS bundle validation is missing');
assert.ok(source.includes('function validatePolicyMatcher'), 'DNS policy matcher validation is missing');
assert.ok(source.includes("UI Name must be a local relative path."), 'UI name path validation is missing');
assert.ok(source.includes("Relative UI Path must stay within Mihomo home."), 'UI path validation is missing');
assert.ok(source.includes("UI Path must stay within Mihomo home or Safe Paths."), 'absolute UI path validation is missing');
assert.ok(
    /'ui_path'[\s\S]{0,300}parseSafePaths[\s\S]{0,100}env_safe_paths[\s\S]{0,160}validateUIPath\(value, safePaths\)/.test(source),
    'UI path validation must include configured Safe Paths'
);
assert.ok(
    /'fake_ip_filter'[\s\S]{0,160}o\.default = 'auto';/.test(source),
    'fake_ip_filter LuCI default must match mihomox.conf (auto)'
);
assert.ok(
    /'fake_ip_disable_mapping'[\s\S]{0,260}depends\('dns_mode', 'fake-ip'\)/.test(source),
    'Fake-IP mapping option must only appear for Fake-IP mode'
);
assert.ok(source.includes("Prevents filtered real-IP responses from being mapped back to their domain names."), 'Fake-IP mapping description is missing');
assert.ok(source.includes("API TLS requires listen address, certificate and private key together."), 'TLS pair validation is missing');
assert.ok(source.includes("mode === 'rule' ? validateFakeIPRule(value) : validateDomainPattern(value)"), 'Fake-IP mode-aware validation is missing');
assert.ok(source.includes('so.validate = validatePolicyMatcher;'), 'DNS policy matcher validation is missing');
// The core also honours no-resolve on RULE-SET (rules/provider/rule_set.go), which
// matters for ipcidr rule sets under Fake-IP.
assert.ok(
    /'no_resolve'[\s\S]{0,320}depends\('type', \/RULE-SET\/i\)/.test(source),
    'no-resolve must be offered for RULE-SET rules'
);
for (const type of ['DOMAIN', 'DOMAIN-SUFFIX', 'DOMAIN-KEYWORD', 'DOMAIN-WILDCARD', 'GEOSITE', 'RULE-SET', 'MATCH']) {
    assert.ok(source.includes(`'${type}'`), `missing Fake-IP rule type: ${type}`);
}

// Mihomo Alpha ab405bad added the mipstack TUN stack; the core accepts it, so the
// page must offer it next to system/gvisor/mixed or the option is unreachable.
for (const stack of ['system', 'gvisor', 'mixed', 'mips']) {
    assert.ok(
        new RegExp(`'tun_stack'[\\s\\S]{0,640}o\\.value\\('${stack}'`).test(source),
        `TUN stack option is missing: ${stack}`
    );
}
// dns-mode only has an effect through systemd-resolved or auto-redirect, neither
// of which is used here, so the option is intentionally not offered.
assert.ok(!source.includes("'tun_dns_mode'"), 'TUN DNS mode must not be exposed: it is inert on OpenWrt');

// Tun options added after the Alpha congestion-controller/udp-timeout work.
assert.ok(
    /'tun_congestion_controller'[\s\S]{0,420}o\.value\('bbr3'/.test(source),
    'TUN congestion controller must expose bbr3'
);
for (const key of ['tun_udp_timeout', 'tun_icmp_timeout']) {
    assert.ok(source.includes(`'${key}'`), `missing TUN option: ${key}`);
}
assert.ok(!source.includes("'tun_endpoint_independent_nat'"), 'endpoint-independent NAT must not be exposed without a current consumer');
assert.ok(
    /'tun_gso_max_size'[\s\S]{0,180}depends\(\{ 'tun_stack': 'gvisor', 'tun_gso': '1' \}\)/.test(source),
    'GSO max size must be limited to gVisor with GSO enabled'
);
assert.ok(!source.includes("'inbound_tfo'"), 'inbound-tfo must not be exposed in LuCI');
assert.ok(!source.includes("'inbound_mptcp'"), 'inbound-mptcp must not be exposed in LuCI');
assert.ok(
    /'geosite_matcher'[\s\S]{0,360}o\.value\('mph'/.test(source),
    'missing geosite-matcher option'
);
assert.ok(source.includes("'dns_listen_routing_mark'"), 'missing dns listen-routing-mark option');
assert.ok(!source.includes("'dialer_ip4p_convert'"), 'dialer-ip4p-convert must not be exposed in LuCI');
assert.ok(source.includes("'skip_auth_prefixes'"), 'missing skip-auth-prefixes option');
assert.ok(!source.includes("'api_cors_allow_origins'"), 'CORS allow-origins must not be exposed in LuCI');
assert.ok(!source.includes("'api_cors_allow_private_network'"), 'CORS allow-private-network must not be exposed in LuCI');
assert.ok(
    /'api_client_auth_type'[\s\S]{0,520}o\.value\('require-and-verify'/.test(source),
    'missing api client auth options'
);
assert.ok(
    /'dns_mode'[\s\S]{0,240}o\.value\('normal'/.test(source),
    'DNS mode must expose normal alongside redir-host and fake-ip'
);

// Zashboard moved to the maintained Starfie1d1272 fork.
assert.ok(source.includes('https://github.com/Starfie1d1272/zashboard/releases/latest/download/dist.zip'), 'missing Zashboard preset');
assert.ok(source.includes('https://github.com/Starfie1d1272/zashboard/releases/latest/download/dist-no-fonts.zip'), 'missing Zashboard no-fonts preset');
assert.ok(!source.includes('Zephyruso/zashboard'), 'old Zephyruso Zashboard URL must not remain');

console.log('LuCI mixin tests passed');
