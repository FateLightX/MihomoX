'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');

const source = fs.readFileSync(path.join(
    __dirname,
    '../luci-app-mihomox/htdocs/luci-static/resources/view/mihomox/mixin.js'
), 'utf8');

function optionBlock(option) {
    const start = source.indexOf(`'${option}'`);
    assert.ok(start >= 0, `missing LuCI option: ${option}`);
    const next = source.indexOf('s.taboption(', start + 1);
    return source.slice(start, next > start ? next : source.length);
}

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
assert.ok(
    /'outbound_interface'[\s\S]{0,180}o\.placeholder = _\('Auto'\);/.test(source),
    'outbound interface placeholder must be Auto'
);
assert.ok(
    optionBlock('outbound_interface').includes('o.value(storedOutboundInterface)'),
    'outbound interface must preserve a stored interface missing from the current network list'
);
assert.ok(
    /'disable_tcp_keep_alive'[\s\S]{0,220}o\.rmempty = false;[\s\S]{0,80}o\.optional = false;[\s\S]{0,80}o\.default = '0';/.test(source),
    'disable_tcp_keep_alive must expose only Disable and Enable with Enable as default'
);
assert.ok(
    optionBlock('disable_tcp_keep_alive').includes("_('TCP Keep Alive')") &&
    optionBlock('disable_tcp_keep_alive').includes("o.value('0', _('Enable'))") &&
    optionBlock('disable_tcp_keep_alive').includes("o.value('1', _('Disable'))"),
    'disable_tcp_keep_alive must use positive TCP Keep Alive labels'
);
for (const option of ['tcp_keep_alive_idle', 'tcp_keep_alive_interval']) {
    assert.ok(
        new RegExp(`'${option}'[\\s\\S]{0,160}o\\.placeholder = '15';`).test(source),
        `${option} placeholder must show the default 15 seconds`
    );
}
assert.ok(
    /'bind_address'[\s\S]{0,200}o\.default = '\*';[\s\S]{0,60}o\.placeholder = '\*';/.test(source),
    'bind_address placeholder must show the default *'
);
assert.ok(
    /'lan_allowed_ips'[\s\S]{0,180}o\.placeholder = _\('Allow All'\);/.test(source),
    'lan_allowed_ips placeholder must show Allow All'
);
assert.ok(
    /'tun_congestion_controller'[\s\S]{0,220}o\.rmempty = false;[\s\S]{0,80}o\.optional = false;[\s\S]{0,80}o\.default = 'cubic';/.test(source),
    'tun_congestion_controller must expose four choices with cubic as default'
);
assert.ok(
    /'tun_mtu'[\s\S]{0,160}o\.placeholder = '9000';/.test(source),
    'tun_mtu placeholder must show the default 9000'
);
assert.ok(
    /'tun_gso'[\s\S]{0,220}o\.rmempty = false;[\s\S]{0,80}o\.optional = false;[\s\S]{0,80}o\.default = '0';/.test(source),
    'tun_gso must expose only Disable and Enable with Disable as default'
);
for (const [option, value] of Object.entries({ tun_udp_timeout: '300', tun_icmp_timeout: '10' })) {
    assert.ok(
        new RegExp(`'${option}'[\\s\\S]{0,160}o\\.placeholder = '${value}';`).test(source),
        `${option} placeholder must show the default ${value} seconds`
    );
}
assert.ok(
    /'dns_cache_algorithm'[\s\S]{0,220}o\.rmempty = false;[\s\S]{0,80}o\.optional = false;[\s\S]{0,80}o\.default = 'arc';/.test(source),
    'dns_cache_algorithm must expose only LRU and ARC with ARC as default'
);
assert.ok(
    /'dns_cache_max_size'[\s\S]{0,160}o\.placeholder = '4096';/.test(source),
    'dns_cache_max_size placeholder must show the default 4096'
);
assert.ok(
    /'dns_ipv6_timeout'[\s\S]{0,160}o\.placeholder = '100';/.test(source),
    'dns_ipv6_timeout placeholder must show the default 100 ms'
);
assert.ok(
    /'dns_fallback_lazy_query'[\s\S]{0,220}o\.rmempty = false;[\s\S]{0,80}o\.optional = false;[\s\S]{0,80}o\.default = '0';/.test(source),
    'dns_fallback_lazy_query must expose only Disable and Enable with Disable as default'
);
assert.ok(
    /'dns_listen_routing_mark'[\s\S]{0,160}o\.placeholder = '0';/.test(source),
    'dns_listen_routing_mark placeholder must show the default 0'
);
assert.ok(
    /'fake_ip_ttl'[\s\S]{0,160}o\.placeholder = '1';/.test(source),
    'fake_ip_ttl placeholder must show the default 1 second'
);
for (const option of ['lan_disallowed_ips', 'api_tls_listen', 'api_tls_cert', 'api_tls_key', 'api_tls_ech_key', 'api_client_auth_cert', 'sniffer_skip_src_addresses', 'sniffer_skip_dst_addresses']) {
    const start = source.indexOf(`'${option}'`);
    const next = source.indexOf('s.taboption(', start + 1);
    const block = source.slice(start, next > start ? next : start + 500);
    assert.ok(start >= 0, `missing LuCI option: ${option}`);
    assert.ok(!block.includes("o.placeholder = _('Unmodified')"), `${option} must not show an Unmodified hint`);
}
assert.ok(
    /'api_client_auth_type'[\s\S]{0,260}o\.optional = true;[\s\S]{0,80}o\.default = '';[\s\S]{0,120}o\.value\('', _\('No Client Cert'\)\)/.test(source) &&
    !source.includes("'no-client-cert'"),
    'api_client_auth_type must represent No Client Cert with an empty value, not a sentinel'
);
assert.ok(
    /'geodata_loader'[\s\S]{0,220}o\.rmempty = false;[\s\S]{0,80}o\.optional = false;[\s\S]{0,80}o\.default = 'standard';/.test(source),
    'geodata_loader must expose only Standard and Memory Conservative with Standard as default'
);
assert.ok(
    /'geosite_matcher'[\s\S]{0,220}o\.rmempty = false;[\s\S]{0,80}o\.optional = false;[\s\S]{0,80}o\.default = 'succinct';/.test(source),
    'geosite_matcher must expose only Succinct and MPH with Succinct as default'
);
assert.ok(
    /'mode'[\s\S]{0,220}o\.rmempty = false;[\s\S]{0,80}o\.optional = false;[\s\S]{0,80}o\.default = 'rule';/.test(source),
    'mode must expose only Global, Rule and Direct with Rule as default'
);
assert.ok(
    /'log_level'[\s\S]{0,220}o\.rmempty = false;[\s\S]{0,80}o\.optional = false;[\s\S]{0,80}o\.default = 'warning';/.test(source),
    'log_level must not offer an Unmodified choice and defaults to warning'
);
for (const [option, def] of Object.entries({
    allow_lan: '1',
    tun_enabled: '1',
    tun_stack: 'mips',
    dns_enabled: '1',
    dns_ipv6: '1',
    dns_mode: 'fake-ip',
    sniffer: '1',
    sniffer_sniff_dns_mapping: '1',
    geoip_format: 'mmdb',
    geox_auto_update: '1',
    match_process: 'off',
    ipv6: '1',
    unify_delay: '1',
    tcp_concurrent: '1'
})) {
    assert.ok(
        new RegExp(`'${option}'[\\s\\S]{0,240}o\\.rmempty = false;[\\s\\S]{0,80}o\\.optional = false;[\\s\\S]{0,80}o\\.default = '${def}';`).test(source),
        `${option} must expose explicit choices with default ${def}`
    );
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
    /'fake_ip_filter'[\s\S]{0,160}o\.optional = false;[\s\S]{0,80}o\.default = 'auto';/.test(source),
    'fake_ip_filter LuCI default must match mihomox.conf (auto)'
);
assert.ok(
    optionBlock('fake_ip_filter').includes("o.value('auto', _('Auto'))") &&
    optionBlock('fake_ip_filter').includes("o.value('1', _('Enable'))") &&
    !optionBlock('fake_ip_filter').includes("o.value('0'"),
    'fake_ip_filter must expose only Auto and Enable, without an Unmodified choice'
);
assert.ok(
    optionBlock('fake_ip_filter').includes("o.description = _('Only applies the list when the profile has no Fake-IP filter settings.')"),
    'fake_ip_filter Auto behavior must be explained'
);
for (const [option, def] of Object.entries({
    fake_ip_disable_mapping: '0',
    fake_ip_cache: '0',
    dns_respect_rules: '0',
    dns_doh_prefer_http3: '0',
    dns_system_hosts: '1',
    dns_hosts: '1',
    dns_direct_nameserver_follow_policy: '0',
    sniffer_sniff_pure_ip: '1'
})) {
    assert.ok(
        new RegExp(`'${option}'[\\s\\S]{0,240}o\\.rmempty = false;[\\s\\S]{0,80}o\\.optional = false;[\\s\\S]{0,80}o\\.default = '${def}';`).test(source),
        `${option} must expose two choices with default ${def}`
    );
}
assert.ok(
    /'fake_ip_disable_mapping'[\s\S]{0,260}depends\('dns_mode', 'fake-ip'\)/.test(source),
    'Fake-IP mapping option must only appear for Fake-IP mode'
);
assert.ok(
    optionBlock('fake_ip_disable_mapping').includes("_('Fake-IP Mapping')") &&
    optionBlock('fake_ip_disable_mapping').includes("o.value('0', _('Enable'))") &&
    optionBlock('fake_ip_disable_mapping').includes("o.value('1', _('Disable'))"),
    'fake_ip_disable_mapping must use positive Fake-IP Mapping labels'
);
assert.ok(source.includes("Controls whether filtered real-IP responses are mapped back to their domain names."), 'Fake-IP mapping description is missing');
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
