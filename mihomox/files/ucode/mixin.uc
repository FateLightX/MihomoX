#!/usr/bin/ucode

'use strict';

import { cursor } from 'uci';
import { connect } from 'ubus';
import { access, readfile } from 'fs';
import { uci_bool, uci_int, uci_array, trim_all } from '/etc/mihomox/ucode/include.uc';

const uci = cursor();
const ubus = connect();

const config = {};

const outbound_interface = uci.get('mihomox', 'mixin', 'outbound_interface');
const outbound_interface_status = ubus.call('network.interface', 'status', { 'interface': outbound_interface });
const outbound_device = outbound_interface_status?.l3_device ?? outbound_interface_status?.device ?? '';

config['log-level'] = uci.get('mihomox', 'mixin', 'log_level');
config['mode'] = uci.get('mihomox', 'mixin', 'mode');
config['find-process-mode'] = uci.get('mihomox', 'mixin', 'match_process');
config['interface-name'] = outbound_device;
config['ipv6'] = uci_bool(uci.get('mihomox', 'mixin', 'ipv6'));
config['unified-delay'] = uci_bool(uci.get('mihomox', 'mixin', 'unify_delay'));
config['tcp-concurrent'] = uci_bool(uci.get('mihomox', 'mixin', 'tcp_concurrent'));
config['disable-keep-alive'] = uci_bool(uci.get('mihomox', 'mixin', 'disable_tcp_keep_alive'));
config['keep-alive-idle'] = uci_int(uci.get('mihomox', 'mixin', 'tcp_keep_alive_idle'));
config['keep-alive-interval'] = uci_int(uci.get('mihomox', 'mixin', 'tcp_keep_alive_interval'));
config['inbound-tfo'] = uci_bool(uci.get('mihomox', 'mixin', 'inbound_tfo'));
// socket(IPPROTO_MPTCP) fails when CONFIG_MPTCP is missing or the sysctl is 0,
// so only emit the option when the kernel actually has MPTCP enabled.
const inbound_mptcp = uci_bool(uci.get('mihomox', 'mixin', 'inbound_mptcp'));
let mptcp_ready = false;
if (access('/proc/sys/net/mptcp/enabled', 'r')) {
	const mptcp_state = readfile('/proc/sys/net/mptcp/enabled');
	mptcp_ready = mptcp_state != null && substr(mptcp_state, 0, 1) == '1';
}
if (inbound_mptcp == true && mptcp_ready) {
	config['inbound-mptcp'] = true;
}

config['external-ui'] = uci.get('mihomox', 'mixin', 'ui_path');
config['external-ui-name'] = uci.get('mihomox', 'mixin', 'ui_name');
config['external-ui-url'] = uci.get('mihomox', 'mixin', 'ui_url');
config['external-controller'] = uci.get('mihomox', 'mixin', 'api_listen');
config['external-controller-tls'] = uci.get('mihomox', 'mixin', 'api_tls_listen');
config['tls'] = {};
config['tls']['certificate'] = uci.get('mihomox', 'mixin', 'api_tls_cert');
config['tls']['private-key'] = uci.get('mihomox', 'mixin', 'api_tls_key');
config['tls']['ech-key'] = uci.get('mihomox', 'mixin', 'api_tls_ech_key');
config['tls']['client-auth-type'] = uci.get('mihomox', 'mixin', 'api_client_auth_type');
config['tls']['client-auth-cert'] = uci.get('mihomox', 'mixin', 'api_client_auth_cert');
config['secret'] = uci.get('mihomox', 'mixin', 'api_secret');
config['external-controller-cors'] = {
	'allow-origins': uci_array(uci.get('mihomox', 'mixin', 'api_cors_allow_origins')),
	'allow-private-network': uci_bool(uci.get('mihomox', 'mixin', 'api_cors_allow_private_network')),
};

config['allow-lan'] = uci_bool(uci.get('mihomox', 'mixin', 'allow_lan'));
config['bind-address'] = uci.get('mihomox', 'mixin', 'bind_address');
config['lan-allowed-ips'] = uci_array(uci.get('mihomox', 'mixin', 'lan_allowed_ips'));
config['lan-disallowed-ips'] = uci_array(uci.get('mihomox', 'mixin', 'lan_disallowed_ips'));
config['port'] = uci_int(uci.get('mihomox', 'mixin', 'http_port'));
config['socks-port'] = uci_int(uci.get('mihomox', 'mixin', 'socks_port'));
config['mixed-port'] = uci_int(uci.get('mihomox', 'mixin', 'mixed_port'));
config['redir-port'] = uci_int(uci.get('mihomox', 'mixin', 'redir_port'));
config['tproxy-port'] = uci_int(uci.get('mihomox', 'mixin', 'tproxy_port'));

if (uci_bool(uci.get('mihomox', 'mixin', 'authentication'))) {
	config['authentication'] = [];
	uci.foreach('mihomox', 'authentication', (section) => {
		if (!uci_bool(section.enabled)) {
			return;
		}
		push(config['authentication'], `${section.username}:${section.password}`);
	});
}
config['skip-auth-prefixes'] = uci_array(uci.get('mihomox', 'mixin', 'skip_auth_prefixes'));

config['tun'] = {};
config['tun']['enable'] = uci_bool(uci.get('mihomox', 'mixin', 'tun_enabled'));
config['tun']['device'] = uci.get('mihomox', 'mixin', 'tun_device');
config['tun']['stack'] = uci.get('mihomox', 'mixin', 'tun_stack');
config['tun']['congestion-controller'] = uci.get('mihomox', 'mixin', 'tun_congestion_controller');
// dns-mode is desktop-only: sing-tun only applies it through systemd-resolved
// (absent on OpenWrt) and through auto-redirect DNS hijack rules, which MihomoX
// disables because its own nftables chain does the hijack.
config['tun']['mtu'] = uci_int(uci.get('mihomox', 'mixin', 'tun_mtu'));
config['tun']['gso'] = uci_bool(uci.get('mihomox', 'mixin', 'tun_gso'));
config['tun']['gso-max-size'] = uci_int(uci.get('mihomox', 'mixin', 'tun_gso_max_size'));
config['tun']['udp-timeout'] = uci_int(uci.get('mihomox', 'mixin', 'tun_udp_timeout'));
config['tun']['icmp-timeout'] = uci_int(uci.get('mihomox', 'mixin', 'tun_icmp_timeout'));
config['tun']['endpoint-independent-nat'] = uci_bool(uci.get('mihomox', 'mixin', 'tun_endpoint_independent_nat'));
if (uci_bool(uci.get('mihomox', 'mixin', 'tun_dns_hijack'))) {
	config['tun']['dns-hijack'] = uci_array(uci.get('mihomox', 'mixin', 'tun_dns_hijacks'));
}

config['dns'] = {};
config['dns']['enable'] = uci_bool(uci.get('mihomox', 'mixin', 'dns_enabled'));
config['dns']['cache-algorithm'] = uci.get('mihomox', 'mixin', 'dns_cache_algorithm');
config['dns']['cache-max-size'] = uci_int(uci.get('mihomox', 'mixin', 'dns_cache_max_size'));
config['dns']['listen'] = uci.get('mihomox', 'mixin', 'dns_listen');
config['dns']['listen-routing-mark'] = uci_int(uci.get('mihomox', 'mixin', 'dns_listen_routing_mark'));
config['dns']['ipv6'] = uci_bool(uci.get('mihomox', 'mixin', 'dns_ipv6'));
config['dns']['ipv6-timeout'] = uci_int(uci.get('mihomox', 'mixin', 'dns_ipv6_timeout'));
config['dns']['fallback-lazy-query'] = uci_bool(uci.get('mihomox', 'mixin', 'dns_fallback_lazy_query'));
config['dns']['enhanced-mode'] = uci.get('mihomox', 'mixin', 'dns_mode');
config['dns']['fake-ip-range'] = uci.get('mihomox', 'mixin', 'fake_ip_range');
config['dns']['fake-ip-range6'] = uci.get('mihomox', 'mixin', 'fake_ip6_range');
config['dns']['fake-ip-ttl'] = uci_int(uci.get('mihomox', 'mixin', 'fake_ip_ttl'));
const fake_ip_filter = uci.get('mihomox', 'mixin', 'fake_ip_filter');
if (fake_ip_filter == '1' || (fake_ip_filter == 'auto' && getenv('MIHOMOX_USE_FAKE_IP_DEFAULTS') == '1')) {
	config['dns']['fake-ip-filter'] = uci_array(uci.get('mihomox', 'mixin', 'fake_ip_filters'));
	config['dns']['fake-ip-filter-mode'] = uci.get('mihomox', 'mixin', 'fake_ip_filter_mode');
}
const fake_ip_disable_mapping = uci.get('mihomox', 'mixin', 'fake_ip_disable_mapping');
if (fake_ip_disable_mapping == '0' || fake_ip_disable_mapping == '1') {
	config['dns']['fake-ip-disable-mapping'] = fake_ip_disable_mapping == '1';
}

config['dns']['respect-rules'] = uci_bool(uci.get('mihomox', 'mixin', 'dns_respect_rules'));
config['dns']['prefer-h3'] = uci_bool(uci.get('mihomox', 'mixin', 'dns_doh_prefer_http3'));
config['dns']['use-system-hosts'] = uci_bool(uci.get('mihomox', 'mixin', 'dns_system_hosts'));
config['dns']['use-hosts'] = uci_bool(uci.get('mihomox', 'mixin', 'dns_hosts'));
if (uci_bool(uci.get('mihomox', 'mixin', 'hosts'))) {
	config['hosts'] = {};
	uci.foreach('mihomox', 'hosts', (section) => {
		if (!uci_bool(section.enabled)) {
			return;
		}
		config['hosts'][section.domain_name] = uci_array(section.ip);
	});
}
if (uci_bool(uci.get('mihomox', 'mixin', 'dns_nameserver'))) {
	config['dns']['default-nameserver'] = [];
	config['dns']['proxy-server-nameserver'] = [];
	config['dns']['direct-nameserver'] = [];
	config['dns']['nameserver'] = [];
	config['dns']['fallback'] = [];
	uci.foreach('mihomox', 'nameserver', (section) => {
		if (!uci_bool(section.enabled)) {
			return;
		}
		push(config['dns'][section.type], ...uci_array(section.nameserver));
	})
}
if (uci_bool(uci.get('mihomox', 'mixin', 'dns_proxy_server_nameserver_policy'))) {
	config['dns']['proxy-server-nameserver-policy'] = {};
	uci.foreach('mihomox', 'proxy_server_nameserver_policy', (section) => {
		if (!uci_bool(section.enabled)) {
			return;
		}
		config['dns']['proxy-server-nameserver-policy'][section.matcher] = uci_array(section.nameserver);
	});
}
const direct_follow_policy = uci.get('mihomox', 'mixin', 'dns_direct_nameserver_follow_policy');
if (direct_follow_policy == '0' || direct_follow_policy == '1') {
	config['dns']['direct-nameserver-follow-policy'] = direct_follow_policy == '1';
}
if (uci_bool(uci.get('mihomox', 'mixin', 'dns_nameserver_policy'))) {
	config['dns']['nameserver-policy'] = {};
	uci.foreach('mihomox', 'nameserver_policy', (section) => {
		if (!uci_bool(section.enabled)) {
			return;
		}
		config['dns']['nameserver-policy'][section.matcher] = uci_array(section.nameserver);
	});
}

config['sniffer'] = {};
config['sniffer']['enable'] = uci_bool(uci.get('mihomox', 'mixin', 'sniffer'));
config['sniffer']['force-dns-mapping'] = uci_bool(uci.get('mihomox', 'mixin', 'sniffer_sniff_dns_mapping'));
config['sniffer']['parse-pure-ip'] = uci_bool(uci.get('mihomox', 'mixin', 'sniffer_sniff_pure_ip'));
config['sniffer']['skip-src-address'] = uci_array(uci.get('mihomox', 'mixin', 'sniffer_skip_src_addresses'));
config['sniffer']['skip-dst-address'] = uci_array(uci.get('mihomox', 'mixin', 'sniffer_skip_dst_addresses'));
if (uci_bool(uci.get('mihomox', 'mixin', 'sniffer_force_domain_name'))) {
	config['sniffer']['force-domain'] = uci_array(uci.get('mihomox', 'mixin', 'sniffer_force_domain_names'));
}
if (uci_bool(uci.get('mihomox', 'mixin', 'sniffer_ignore_domain_name'))) {
	config['sniffer']['skip-domain'] = uci_array(uci.get('mihomox', 'mixin', 'sniffer_ignore_domain_names'));
}
if (uci_bool(uci.get('mihomox', 'mixin', 'sniffer_sniff'))) {
	config['sniffer']['sniff'] = {};
	uci.foreach('mihomox', 'sniff', (section) => {
		if (!uci_bool(section.enabled)) {
			return;
		}
		config['sniffer']['sniff'][section.protocol] = {};
		config['sniffer']['sniff'][section.protocol]['ports'] = uci_array(section.port);
		config['sniffer']['sniff'][section.protocol]['override-destination'] = uci_bool(section.overwrite_destination);
	});
}

config['profile'] = {};
config['profile']['store-selected'] = uci_bool(uci.get('mihomox', 'mixin', 'selection_cache'));
config['profile']['store-fake-ip'] = uci_bool(uci.get('mihomox', 'mixin', 'fake_ip_cache'));

// The core rewrites QUIC_GO_DISABLE_ECN from its own default on every start, so the
// procd environment variable alone cannot re-enable ECN; emit the config fields too.
config['experimental'] = {};
config['experimental']['dialer-ip4p-convert'] = uci_bool(uci.get('mihomox', 'mixin', 'dialer_ip4p_convert'));
config['experimental']['quic-go-disable-gso'] = uci_bool(uci.get('mihomox', 'procd', 'env_disable_quic_go_gso'));
config['experimental']['quic-go-disable-ecn'] = uci_bool(uci.get('mihomox', 'procd', 'env_disable_quic_go_ecn'));

if (uci_bool(uci.get('mihomox', 'mixin', 'rule_provider'))) {
	config['rule-providers'] = {};
	uci.foreach('mihomox', 'rule_provider', (section) => {
		if (!uci_bool(section.enabled)) {
			return;
		}
		if (section.type == 'http') {
			config['rule-providers'][section.name] = {
				type: section.type,
				url: section.url,
				proxy: section.node,
				'size-limit': uci_int(section.file_size_limit),
				format: section.file_format,
				behavior: section.behavior,
				interval: uci_int(section.update_interval),
			}
		} else if (section.type == 'file') {
			config['rule-providers'][section.name] = {
				type: section.type,
				path: section.file_path,
				format: section.file_format,
				behavior: section.behavior,
			}
		}
	})
}
if (uci_bool(uci.get('mihomox', 'mixin', 'rule'))) {
	config['mihomox-rules'] = [];
	uci.foreach('mihomox', 'rule', (section) => {
		if (!uci_bool(section.enabled)) {
			return;
		}
		const rule = [ section.type, section.matcher, section.node, uci_bool(section.no_resolve) ? 'no-resolve' : null ];
		push(config['mihomox-rules'], join(',', filter(rule, (item) => item != null && item != '')));
	})
}

const geoip_format = uci.get('mihomox', 'mixin', 'geoip_format');
config['geodata-mode'] = geoip_format == null ? null : geoip_format == 'dat';
config['geodata-loader'] = uci.get('mihomox', 'mixin', 'geodata_loader');
config['geosite-matcher'] = uci.get('mihomox', 'mixin', 'geosite_matcher');
config['geox-url'] = {};
config['geox-url']['geosite'] = uci.get('mihomox', 'mixin', 'geosite_url');
config['geox-url']['mmdb'] = uci.get('mihomox', 'mixin', 'geoip_mmdb_url');
config['geox-url']['geoip'] = uci.get('mihomox', 'mixin', 'geoip_dat_url');
config['geox-url']['asn'] = uci.get('mihomox', 'mixin', 'geoip_asn_url');
config['geo-auto-update'] = uci_bool(uci.get('mihomox', 'mixin', 'geox_auto_update'));
config['geo-update-interval'] = uci_int(uci.get('mihomox', 'mixin', 'geox_update_interval'));

print(trim_all(config));
