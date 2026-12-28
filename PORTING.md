# MihomoX 移植与架构边界

本文只记录长期有效的架构、兼容和验收边界。开发操作看 `AGENTS.md` 和
`docs/ai-development.md`，参考仓库的版本和逐次结论看 `docs/upstream.md`。

## 1. 项目边界

MihomoX 是单 Mihomo 内核的 OpenWrt 透明代理服务：

- 主包：`mihomox`
- LuCI 包：`luci-app-mihomox`
- 内核：`/etc/mihomox/bin/mihomo`
- 源码/API 兼容 OpenWrt 23.05、24.10、25.12 和 SNAPSHOT
- 公开安装脚本和 Feed 只支持 OpenWrt SNAPSHOT x86_64；其他目标需自行构建验证
- 支持 Redirect、TPROXY、TUN 及 IPv4/IPv6
- 编译期打包内核、GeoData 和 Zashboard
- 运行时只替换自带内核，不调用 `opkg` 或 `apk` 更新内核

明确不做：

- 生成独立 `mihomo-meta`、`mihomo-alpha`、Mihomo 或 sing-box 核心包
- 多内核并存、Smart、自动定时更新或在线历史版本选择
- 回退到 `/usr/bin/mihomo`
- 从参考仓库批量复制或整目录覆盖

## 2. 参考来源

### Nikki

主要功能基础，包括 UCI、procd、firewall4、策略路由、DNS 劫持、访问控制、配置混入、
订阅及 LuCI/RPC 结构。MihomoX 不移植 Nikki 的独立核心软件包。

## 3. 配置和运行链

```text
/etc/config/mihomox
  -> /etc/init.d/mihomox
  -> /etc/mihomox/ucode/mixin.uc
  -> /var/run/mihomox/config.yaml
  -> /etc/mihomox/bin/mihomo
```

防火墙配置由 `hijack.ut` 生成并引用随包安装的 nftables 数据。LuCI 通过
`luci.mihomox` RPC 读取状态、更新订阅和编辑允许路径内的文件。

策略路由与入站约定：

- 脚本统一通过 `include.sh` 的 `ip()` 调用 `/usr/libexec/ip-full`（不存在时才回退 PATH 的
  `ip`），不依赖 `/sbin/ip` 指向——BusyBox 升级可能将其切回 BusyBox `ip`，后者不支持 `-j`、
  `tuntap` 和 `rule pref`。关键路由安装用 `ip_must()` 报错并触发失败回滚。
- IPv4 TPROXY 除 `tproxy_rule_pref`（默认 `1024`）的 mark 查表规则外，还安装一条前置
  `iif lo` 查 `main` 规则（默认 `tproxy_rpf_rule_pref=1023`），使 `src_valid_mark=1`（如
  Tailscale 写入）时的反向源地址校验不命中本地 TPROXY 表而静默丢包。该规则不改全局
  sysctl、不匹配本机出站重路由（`ip_route_me_harder` 的 `iif` 为 0）；实际值持久化在
  `routing.state`，停止/清理时按持久化参数移除。
- `allow_lan=1` 时 `bind-address` 默认覆盖为 `*`（`bind_address` 非空则取用户值），防止订阅
  自带的 `bind-address: 127.0.0.1` 覆盖局域网监听。`core_only=1` 不做 mixin 覆盖。

默认值以 `mihomox/files/mihomox.conf` 为准。LuCI 默认显示、UCI 默认值和生成后的
Mihomo YAML 必须保持一致；修改字段时应沿完整链路验证。

新安装默认启用透明代理，TCP 使用 TPROXY、UDP 使用 TUN；路由器自身与 LAN 设备代理
默认启用。该文件只定义新安装默认值，升级不得覆盖已有 UCI 选择。

## 4. 编译期交付

GitHub Actions 使用 `x86_64-SNAPSHOT` SDK（VERSION_PATH=snapshots，即 trunk 最新），`mihomox/Makefile` 的准备阶段依次执行：

1. `fetch_mihomo.sh`：解析并下载官方最新 Alpha 二进制，验证发布资产 SHA256、gzip
   格式和 ELF 架构。
2. `fetch_geodata.sh`：从带提交版本的 URL 准备 GeoSite、Country.mmdb、GeoIP.dat 和
   ASN.mmdb，并强制校验 Makefile 中的 SHA256。
3. `fetch_zashboard.sh`：解析最新发布版本准备离线面板，并强制校验 SHA256。

内核和资源缓存在 OpenWrt `DL_DIR`。Mihomo 使用官方预编译二进制，不经过 OpenWrt Go
工具链。解析、下载或校验失败必须终止构建，
未知架构由 `fetch_mihomo.sh` 拒绝。

设备运行时依赖使用 `EXTRA_DEPENDS` / `LUCI_EXTRA_DEPENDS` 写入包元数据，不作为当前
Feed 的源码构建依赖；安装阶段仍由目标 OpenWrt 软件源解析这些依赖。

## 5. 运行时内核更新

LuCI 和 `/etc/init.d/mihomox update_core` 最终都调用
`/etc/mihomox/scripts/update_core.sh`：

1. 建立带 PID 的互斥锁并清理失效锁。
2. 解析通道、架构、镜像或自定义 URL。
3. 下载并校验 SHA256、压缩格式、架构和可执行版本。
4. 在同一文件系统备份并原子替换内核和元数据。
5. 新内核验证失败时回滚。
6. 仅当服务更新前正在运行时重启。
7. 写入状态并清理临时文件和锁。

自定义 URL 必须是 HTTP(S)，且必须同时提供 64 位 SHA256。

下载镜像（`mirror_prefix`）只作用于二进制/页面候选地址，低于 32 KB/s 持续 15 秒会自动切到
直连候选。可信 SHA256 只从 GitHub 直连获取（`checksums.txt`、`expanded_assets` 摘要、
GitHub API `assets[].digest`），**永不经过 `mirror_prefix`**，避免镜像同时替换二进制和摘要。

## 6. 持久化和迁移

首次安装可复制 Nikki 的 UCI、profiles、subscriptions 和 mixin，但不得修改或启用
Nikki，并保持 MihomoX 默认禁用，避免服务冲突。

需要跨 sysupgrade 保留：

```text
/etc/config/mihomox
/etc/mihomox/profiles/
/etc/mihomox/subscriptions/
/etc/mihomox/mixin.yaml
/etc/mihomox/bin/
/etc/mihomox/run/providers/rule/
/etc/mihomox/run/providers/proxy/
```

二进制 conffile 在 `opkg` 和 `apk` 下的升级行为必须分别真机验证。

## 7. 兼容与安全约束

- OpenWrt 23.05 是源码/API 兼容下限。
- 公开产物只覆盖 OpenWrt SNAPSHOT x86_64；扩展发布范围前需补对应 SDK 构建与验证。
- rpcd ucode 外部命令参数必须引用；兼容字符串形式的布尔值和数字。
- RPC 文件写入只允许明确路径，禁止目录穿越，单文件上限 16 MiB。
- 长任务必须有限时、错误状态和 UI 恢复路径，不能无限占用 ubus。
- reload/stop 只删除 MihomoX 实际安装的路由规则和路由，不 flush 可能共享的路由表。
- HTTPS Core API 默认校验证书；仅在最终配置明确提供本地证书和私钥时兼容自签证书。
- 订阅文件和对应 UCI 元数据必须在完整校验成功后一起切换，失败时保留上一份有效状态。
- 分块文本使用流式 `TextDecoder`，避免 UTF-8 跨块损坏。
- ACL 只开放页面实际需要的方法和文件范围。
- 内核枚举必须与 LuCI 选项保持同集：TUN `stack`、`dns.fake-ip-filter-mode` 和 sniffer 协议
  都直接写入核心，多一项会在 `-t` 阶段失败，少一项会让该能力无法选择。内核增删枚举值时，
  同步改 `mixin.js`、断言测试和 `docs/upstream.md` 的审计记录。

## 8. 验收

基础检查：

```sh
git diff --check
./tests/run.sh
```

发布前还需验证：

- OpenWrt SDK 能交叉编译 `mihomox` 和 `luci-app-mihomox`。
- 首次启动、Redirect/TPROXY/TUN、IPv4/IPv6 和防火墙规则正常；TUN 的每种协议栈至少各测一次。
- LuCI 菜单、RPC、编辑器和日志在真机工作。
- 内核更新失败会回滚，停止状态更新后仍保持停止。
- 包升级和 sysupgrade 后配置、订阅、规则及用户内核按预期保留。
- Nikki 与 MihomoX 同时安装时不会默认同时启用。

本地测试通过不等于真机、浏览器、网络条件或所有架构已经验证。
