'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { execFileSync, spawnSync } = require('child_process');

const mixinPath = path.join(__dirname, '../mihomox/files/ucode/mixin.uc');
const source = fs.readFileSync(mixinPath, 'utf8');

function assertContains(fragment, message) {
    assert.ok(source.includes(fragment), message);
}

const expectedMappings = [
    "config['bind-address'] = (bind_address != null && bind_address != '') ? bind_address : '*';",
    "config['lan-allowed-ips'] = uci_array(uci.get('mihomox', 'mixin', 'lan_allowed_ips'));",
    "config['lan-disallowed-ips'] = uci_array(uci.get('mihomox', 'mixin', 'lan_disallowed_ips'));",
    "config['dns']['cache-max-size'] = uci_int(uci.get('mihomox', 'mixin', 'dns_cache_max_size'));",
    "config['dns']['ipv6-timeout'] = uci_int(uci.get('mihomox', 'mixin', 'dns_ipv6_timeout'));",
    "config['dns']['fallback-lazy-query'] = uci_bool(uci.get('mihomox', 'mixin', 'dns_fallback_lazy_query'));",
    "const fake_ip_disable_mapping = uci.get('mihomox', 'mixin', 'fake_ip_disable_mapping');",
    "config['dns']['fake-ip-disable-mapping'] = fake_ip_disable_mapping == '1';",
    "config['inbound-tfo'] = uci_bool(uci.get('mihomox', 'mixin', 'inbound_tfo'));",
    "config['dns']['listen-routing-mark'] = uci_int(uci.get('mihomox', 'mixin', 'dns_listen_routing_mark'));",
    "config['experimental']['dialer-ip4p-convert'] = uci_bool(uci.get('mihomox', 'mixin', 'dialer_ip4p_convert'));",
    "config['geosite-matcher'] = uci.get('mihomox', 'mixin', 'geosite_matcher');",
    "config['tun']['congestion-controller'] = uci.get('mihomox', 'mixin', 'tun_congestion_controller');",
    "config['tun']['udp-timeout'] = uci_int(uci.get('mihomox', 'mixin', 'tun_udp_timeout'));",
    "config['tun']['icmp-timeout'] = uci_int(uci.get('mihomox', 'mixin', 'tun_icmp_timeout'));",
    "config['skip-auth-prefixes'] = uci_array(uci.get('mihomox', 'mixin', 'skip_auth_prefixes'));",
    "config['tls']['client-auth-type'] = uci.get('mihomox', 'mixin', 'api_client_auth_type');",
    "config['tls']['client-auth-cert'] = uci.get('mihomox', 'mixin', 'api_client_auth_cert');",
    "'allow-origins': uci_array(uci.get('mihomox', 'mixin', 'api_cors_allow_origins')),",
    "'allow-private-network': uci_bool(uci.get('mihomox', 'mixin', 'api_cors_allow_private_network')),",
    "config['sniffer']['skip-src-address'] = uci_array(uci.get('mihomox', 'mixin', 'sniffer_skip_src_addresses'));",
    "config['sniffer']['skip-dst-address'] = uci_array(uci.get('mihomox', 'mixin', 'sniffer_skip_dst_addresses'));",
    "'size-limit': uci_int(section.file_size_limit),",
    "interval: uci_int(section.update_interval),",
    "config['experimental']['quic-go-disable-gso'] = uci_bool(uci.get('mihomox', 'procd', 'env_disable_quic_go_gso'));",
    "config['experimental']['quic-go-disable-ecn'] = uci_bool(uci.get('mihomox', 'procd', 'env_disable_quic_go_ecn'));",
];

for (const mapping of expectedMappings) {
    assertContains(mapping, `missing mixin mapping: ${mapping}`);
}
assert.ok(!source.includes('endpoint-independent-nat'), 'removed endpoint-independent NAT must not be generated');

assert.ok(!source.includes("['port'] = uci_array(section.port)"), 'sniffer must not emit the obsolete port key');
assert.ok(!source.includes('tun_dns_mode'), 'TUN dns-mode must not be emitted: it is inert on OpenWrt');
assert.ok(
    source.includes("access('/proc/sys/net/mptcp/enabled', 'r')") &&
        source.includes("substr(mptcp_state, 0, 1) == '1'"),
    'inbound-mptcp must be gated on an enabled MPTCP sysctl'
);
assert.ok(!/\bsize_limit\s*:/.test(source), 'rule providers must not emit size_limit');
assert.ok(
    source.indexOf("const fake_ip_disable_mapping =") < source.indexOf("config['dns']['fake-ip-disable-mapping']"),
    'Fake-IP mapping boolean must be guarded by the UCI value'
);
assert.ok(
    source.includes("if (fake_ip_disable_mapping == '0' || fake_ip_disable_mapping == '1')"),
    'an unset Fake-IP mapping option must not override the profile'
);

const sniffStart = source.indexOf("if (uci_bool(uci.get('mihomox', 'mixin', 'sniffer_sniff'))) {");
const sniffEnd = source.indexOf("\n\nconfig['profile'] = {};", sniffStart);
assert.ok(sniffStart >= 0 && sniffEnd > sniffStart, 'sniffer protocol block not found');

const sniffBlock = source.slice(sniffStart, sniffEnd);
const disabledGuard = sniffBlock.indexOf('if (!uci_bool(section.enabled)) {');
const disabledReturn = sniffBlock.indexOf('return;', disabledGuard);
const protocolInit = sniffBlock.indexOf("config['sniffer']['sniff'][section.protocol] = {};");
const portsOutput = sniffBlock.indexOf("config['sniffer']['sniff'][section.protocol]['ports'] = uci_array(section.port);");

assert.ok(disabledGuard >= 0, 'sniffer sections must check enabled state');
assert.ok(disabledReturn > disabledGuard && disabledReturn < protocolInit, 'disabled sniffer sections must return before creating a protocol object');
assert.ok(protocolInit > disabledGuard, 'protocol objects must be created only after the enabled check');
assert.ok(portsOutput > protocolInit, 'enabled protocols must emit ports after creating their object');
assert.ok(!/\['sniff'\]\['(?:HTTP|TLS|QUIC)'\]\s*=\s*\{\}/.test(sniffBlock), 'disabled protocols must not be pre-created');

const filterBlock = source.slice(source.indexOf('const fake_ip_filter ='), source.indexOf('const fake_ip_disable_mapping ='));
const renderFilter = new Function('config', 'uci', 'uci_array', 'getenv', filterBlock);
for (const [setting, fallback, shouldWrite] of [
    ['0', '1', false], ['1', '0', true], ['auto', '0', false], ['auto', '1', true]
]) {
    const options = { fake_ip_filter: setting, fake_ip_filters: ['+.lan'], fake_ip_filter_mode: 'blacklist' };
    const config = { dns: {} };
    renderFilter(config, { get: (_, section, key) => options[key] }, value => value,
        name => name === 'MIHOMOX_USE_FAKE_IP_DEFAULTS' && fallback);
    assert.deepStrictEqual(config.dns, shouldWrite ? {
        'fake-ip-filter': ['+.lan'], 'fake-ip-filter-mode': 'blacklist'
    } : {});
}

// Exercise the init script's actual yq expression when the device tool is available.
if (!spawnSync('yq', ['--version']).error) {
    const init = fs.readFileSync(path.join(__dirname, '../mihomox/files/mihomox.init'), 'utf8');
    const query = init.match(/filter_count=\$\(yq -M eval-all '([^']+)'/)[1];
    for (const [input, count] of [
        ['dns: {}', 0],
        ['dns: {fake-ip-filter: []}', 1],
        ['dns: {fake-ip-filter-mode: whitelist}', 1],
        ['dns: {}\n---\ndns: {fake-ip-filter-mode: rule}', 1],
        ['base: &base {fake-ip-filter: []}\ndns: {<<: *base}', 1]
    ]) {
        const result = execFileSync('yq', ['-M', 'eval-all', query, '-'], { input, encoding: 'utf8' });
        assert.strictEqual(result.trim(), String(count), input);
    }
}

console.log('Mixin generator regression tests passed');
