# 参考源同步与审计

MihomoX 不直接合并参考仓库，也不把参考源码复制进本仓库。每次更新先对独立、干净
的 Git 克隆执行快进同步，再按提交范围审计，最后记录“需要移植”或“无需移植”。

## 权威源与本地参考仓库

官方 Mihomo/Zashboard 是配置、API 和面板资产的直接权威源；Nikki 是功能参考仓库：

| 参考源 | 本地目录 | 定位 | 当前审计版本 |
| --- | --- | --- | --- |
| [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo) | 按需使用系统临时目录 | 配置、API、内核资产权威源 | Alpha `1014944feda7d78a1fb37bac6ace5e79a443cfb2` |
| [Starfie1d1272/zashboard](https://github.com/Starfie1d1272/zashboard) | 不保留克隆 | 面板资产权威源（原 Zephyruso/zashboard 的维护延续） | `v3.31.1` |
| [OpenWrt-nikki](https://github.com/nikkinikki-org/OpenWrt-nikki) | `../OpenWrt-nikki` | 主要功能基础 | `2f47af5` |
| [openwrt-clashoo](https://github.com/kenzok8/openwrt-clashoo) | `../openwrt-clashoo` | 防火墙、TUN、下载与 LuCI 修复参考（非默认移植边界） | `3876a82` |

## 同步流程

当前长期约定（后续审计不得回退）：新安装 `geodata_loader=standard`、`api_secret` 与认证
密码默认 `2333`、Fake-IP 默认过滤列表仅在配置和自定义混入均未指定时启用，直连 DNS 策略
与 Fake-IP 映射使用显式 `0`/`1` 默认值。升级保留已有 UCI 选择，认证迁移覆盖具名和匿名
账户，凭据生成失败时停止启动。

同步前必须确认参考仓库工作区干净：

```sh
for repo in ../OpenWrt-nikki ../openwrt-clashoo; do
	git -C "$repo" status --short --branch
	git -C "$repo" fetch --prune origin
	git -C "$repo" merge --ff-only origin/main
done
git ls-remote https://github.com/MetaCubeX/mihomo.git refs/heads/Alpha
```

同步后检查 `旧版本..新版本` 的提交、文件和实际行为。只有符合
[移植边界](../PORTING.md#2-参考来源) 的变化才进入 MihomoX；禁止整目录覆盖。

## 2026-12-28：上游同步与 TPROXY/BusyBox/内核更新修复移植

- MihomoX 本地 `main` 与 `origin/main` 均为 `291f710d`（未推送改动）；远端 tag
  `v2026.12.22` 指向发布提交 `b5d83f87`（CI 重打 tag，本地 tag 未改动）。
- OpenWrt-nikki 主分支仍为 `2f47af5`（v1.27.0），无新增提交。
- openwrt-clashoo 本地已在同步前快进至 `3876a82`，本轮补审
  `f88bdea..3876a82` 全部 51 个提交（47 个非 merge 与 4 个 merge）。
- 官方 Alpha 由 `148bb6b3` 前进至 `1014944f`（32 个提交），路由器本机内核已自行更新到
  `alpha-1014944`（Linux `linux-amd64-v2`）。
- Zashboard 最新发布为 `v3.31.1`，`dist.zip` 9,588,893 字节，SHA256
  `b31c29bea1644295944c58c330a44895058eef9d42e92c19b5f8f01120abcc49`；
  `fetch_zashboard.sh` 默认跟随 `releases/latest`，自动解析并校验通过，无需改 URL。

移植与落地：

- `5c3e142`（Clashoo #101）+ Nikki issue #903（`src_valid_mark` 静默丢包）：
  当 Tailscale 等软件把 `net.ipv4.conf.all.src_valid_mark` 置为 `1` 时，IPv4 源地址反查携带
  TPROXY fwmark 命中本地路由表导致 `RTN_LOCAL` 丢包（仅 `in_martian_src` 增长）。
  对照 Linux v6.12 源码确认：`__fib_validate_source` 中反查使用 `flowi4_iif = LOOPBACK_IFINDEX`
  （命中 `iif lo`），而 nftables `type route` output 重路由调用的 `ip_route_me_harder` 使用
  `flowi4_iif = 0`（不命中 `iif lo`）。因此新增 IPv4 专用规则
  `ip -4 rule add pref <tproxy_rpf_rule_pref> iif lo fwmark <mark>/<mask> table main`
  （默认优先级 `1023`，位于主规则 `tproxy_rule_pref=1024` 之前；若用户把主规则调到 1023 以下，
  自动取 `主规则优先级 - 1`，也可通过 `mihomox.routing.tproxy_rpf_rule_pref` 指定正值）。
  该规则只作用于反向路径校验，不改变本机出站 TPROXY 重路由，也不修改全局 sysctl；
  `src_valid_mark=1` 时在 app.log 给出明确提示。实际生效优先级写入 `routing.state`，
  `cleanup()` 按持久化参数删除，自定义 mark/pref 不会在升级或重载后残留。IPv6 不改动。
- `700a2a9`（订阅自带 `bind-address` 覆盖）：`mixin.uc` 原先生成的空 `bind-address`
  会被 `trim_all` 删除，导致订阅中的 `bind-address: 127.0.0.1` 在 `allow_lan=1` 时依然生效。
  现在 `mihomox.conf`、LuCI `bind_address` 默认值与 `mixin.uc` 未设置时的回退统一为 `*`，
  `migrate.sh` 仅在值为空时写入 `*`（保留自定义绑定地址）；`core_only=1` 仍跳过 mixin 合并。
- `3876a82`（BusyBox 升级顶掉 `/sbin/ip`）：BusyBox `ip` 不支持 `-j`、`tuntap` 子命令，
  其 `ip rule` 只识别 `preference/priority/order` 而不识别脚本使用的 `pref`。
  `include.sh` 新增 `ip()` 包装：存在 `/usr/libexec/ip-full` 时直接调用本体，否则回退 PATH 的
  `command ip`。`mihomox.init`、`hotplug/net` 与 `debug.sh` 均引用 `include.sh` 自动生效
  （`ip-full` 已是包硬依赖）。新增 `ip_must()`：忽略 `File exists` 重复项，其余策略路由/规则
  失败写入 `app.log`，并在 `mihomox.init` 中触发失败回滚而不是带着残缺路由启动；`hotplug/net`
  路由恢复失败时记录明确错误。
- `3876a82` / `5fcaada` / `032ef59` 的内核下载超时与镜像容错（部分移植）：
  `download_url` 增加 `--speed-limit 32768 --speed-time 15`，镜像下载 15 秒低于 32 KB/s
  时快速失败并自动切到候选直连地址，重试次数调为 1 避免在坏源上无谓重试。
  **安全边界保留**：`resolve_expected_sha256` 仍然只直连 GitHub，不经过 `mirror_prefix`，
  避免恶意镜像同时替换二进制和期望哈希；在原有直连 `checksums.txt` 和 `expanded_assets`
  页面解析之上，新增直连 `https://api.github.com/repos/MetaCubeX/mihomo/releases/tags/<tag>`
  的 `assets[].digest`（经 `jsonfilter` 按资产名精确提取并校验 64 位十六进制）作为第三重兜底，
  三个来源都带低速超时。未移植 Clashoo 硬编码 `ghfast.top`/`cdn.gh-proxy.org` 等公共镜像列表。
- GeoData 固定资源刷新到当前发布分支提交，Makefile URL 与 SHA256 同步更新并通过
  `fetch_geodata.sh` 校验：
  - MetaCubeX/meta-rules-dat `5c441ce8182db57b8b7ae07faf36e5a95505a419`
    （`geosite.dat` SHA256 `a483b587fb5662dbe383b0c96af7284e43992bc6d2aefff322e4005993bb51bc`、
    `geoip.dat` SHA256 `ee2eef2e340ee28729eb2a81929e20fc4662a98151f893f1a04bf4b275606ffc`）；
  - Loyalsoldier/geoip `59a496cc9dccc27246a0642106218d0defd6a7fe`
    （`Country.mmdb` SHA256 `fded1433834a974a398e7c8f2841246df152badbbb69264e4c14b24b98a63a66`）；
  - xishang0128/geoip `e29759deb58a7a710b5fd6f7f1be9e321fb82719`
    （`GeoLite2-ASN.mmdb` SHA256 `397f7c0549849a70463779c0710aa17c098ab705d98d0231f97e4cf4127a88c8`）。

审计后无需移植：

- Clashoo：`e2ac865`（`flock -w` 兼容，本项目用 `mkdir` 原子目录锁）、`890d2e5`（健康检查 DNS
  端口，本项目无对应 health 状态机）、`fe26e45`/`85a2ec5`/`8f8e78b`（组件更新异步与角标）、
  `7edbd43`（回环免认证：本项目脚本不走本机代理端口，未改变默认认证行为；需要时可自行在
  Skip Auth Prefixes 配置 `127.0.0.1/32`/`::1/128`）、`ba1daa0` 与 fast-path/防泄漏/VoWiFi/853/
  单文件 `compile_mihomo.uc` 重构及 sing-box 双核清理（`3f1d228`/`52c1705`/`57c662f`/`6b0ae46`/
  `c78a88f`/`ae1718b`/`53e2ce9`/`8876c1e`/`219649a`/`66fe972` 等，绑定 Clashoo 自有 DNS 与转发链，
  不照搬；`firewall_include.sh` 未改动）、面板切换/自动登录/多面板与概览 UI 重构、规则文件
  `.srs` 刷新、stable v1.19.36 bump、CI/版本号/i18n/脚本目录整理与 `test/concord-core` 分支。
- 官方 Alpha `148bb6b3..1014944f`：
  - `4cd419e2`/`3324a289`/`60d43709` 等新增 Naive 出站、UoT 与 `naive` 入站 listener：属于订阅
    `proxies` 或自定义 `listeners` 字段，`config/config.go` 的全局/DNS/TUN 顶层配置未变，不新增
    静态 LuCI 表单。
  - `6a1b869e`（Linux 双栈 socket 上 `UID`/`PROCESS-NAME` 规则漏匹配 IPv4 修复）、
    `a7491bf1`/`95492550`（HTTP/2、HTTP/3 写完立即关闭造成的数据丢失）、`500a0d72`
    （弱类型字符串解码浮点数不再输出科学计数法）、`90a5d27b`（legacy ss 链接带 padding base64
    解码）、`525d060a`/`d46a8e8b`（范围解析溢出校验）、`943c31fa`（masque 重连 goroutine 泄漏）
    及其余 HTTP/Naive 生命周期修复均随新内核生效；`sing-tun`/`mipstack` 版本未变。

验证：

- `./tests/run.sh` 全部通过，`git diff --check` 干净。新增行为测试覆盖 RPF 优先级计算与
  `ip`/`ip_must` 容错、`bind_address` LuCI/UCI 默认值一致、下载低速超时参数、SHA256 解析不经过
  镜像前缀及 GitHub API digest 兜底。
- 官方 `mihomo-darwin-amd64-v1-alpha-1014944.gz`（SHA256
  `f862a935412eabaf7bfbfdfe8e7e0c94f6ea66b9b31764794b179139450b94fc` 与上游发布页一致）配合
  刷新后的 GeoData、`geodata-loader=standard`、`geosite-matcher=mph`、TUN `mips`、IPv4 Fake-IP
  与 HTTP/TLS/QUIC sniffer 跑 `mihomo -t` 通过（GEOSITE `cn` 108,674 条规则）。
- 在路由器 `10.0.0.1` 上用真实 OpenWrt `jsonfilter` 对 GitHub API 资产 JSON 提取 `digest` 精确匹配
  期望值；用 `/usr/libexec/ip-full` 实测添加、查询、删除 `iif lo fwmark ... table main` 规则成功且
  无残留；修改后的 `mixin.uc` 在路由器真实 OpenWrt `ucode` 下只读运行通过并输出
  `"bind-address": "*"`，新增 `include.sh` 函数在 BusyBox `ash` 下断言全部正确（测试后已清理
  全部临时规则与 `/tmp` 文件）。未改动路由器运行配置，未进行 OpenWrt SDK 交叉编译。

## 2026-12-18 上游同步与 Alpha 兼容复核

- MihomoX 由 `fe247ae9` 快进至 `5b135012`，仅包含 `v2026.12.16` 的包版本提交。
  没有覆盖本地改动，也没有手动修改版本、提交或推送。
- OpenWrt-nikki 主分支仍为 `2f47af5`（v1.27.0），没有新增待移植提交。
- openwrt-clashoo 主分支仍为 `f88bdea`。补审上次记录的 `0bff215..f88bdea` 两个提交，
  分别为稳定版内核更新至 v1.19.35 和规则数据刷新。MihomoX 独立解析 Alpha 资产，
  中国大陆 IP 列表有自己的更新流程，不复制 Clashoo 的核心版本或规则文件。
- 官方 Alpha 由 `af0c8cd6` 前进至 `148bb6b3`，共 9 个提交。变更未触及
  `config/config.go` 或 `constant/`，现有 UCI/LuCI 混入映射和透明代理入口无需适配。
  - `1ca3a688`、`92395ca6`、`d14c0b3d`、`3b5380ea` 更新 Mieru、LZ4 和
    SevenZip 依赖，随新内核获得，不修改本项目资源下载链。
  - `1c0a2ef6` 新增 Tailscale 节点级 `advertise-tags`，继续由订阅或 YAML 提供。
  - `57233cc1` 为代理组测速 API 增加可选查询参数 `keep-fixed=true`，默认行为保持不变。
    MihomoX 没有专用代理组测速调用，通用 API 转发无需适配。
  - `89c812ba` 修复 macOS 进程路径探测，不影响 OpenWrt。
  - `fb87c1a2` 新增 `mihomo yq` 子命令，原有 `-v`、`-t` 和启动参数路径保留。
    本轮保留独立 `yq` 依赖及现有调用，兼容用户保留的旧内核和自定义内核。
  - `148bb6b3` 新增 Sudoku v2（tsudoku），配置仍使用 `type: sudoku`，出站通过
    `server-key` 选择 v2。这些是节点与自定义 listener 字段，不增加静态 LuCI 表单。
    同时移除了 Sudoku 的 `padding-min` / `padding-max`，改用取值为 0–1 的
    `padding-rate`。使用旧字段的订阅需要提供方调整，MihomoX 不擅自转换节点参数。
- 现有构建脚本已解析到 `mihomo-linux-amd64-v1-alpha-148bb6b.gz`，无需固定新版本。
  此项验证不代表已经重新构建安装包或更新设备运行中的内核。
- Zashboard latest 仍为 `v3.30.0`，`dist.zip` 上游 SHA256 仍为
  `1f91c014e61e768240a86ad0a9bd565b247ec5a0e26b125fb5d19076682905b7`。
- 复核 TUN 配置消费链时确认 `endpoint-independent-nat` 在当前 sing-tun/mipstack
  没有消费者，已从当前 LuCI 和 mixin 生成链移除；旧安装中的 UCI 值保留但不再输出。
  `gso-max-size` 仍由 gVisor 路径使用，因此保留并限制为 gVisor 栈显示。
- 结论为本轮无需移植功能代码。`./tests/run.sh` 全部通过。官方 darwin-amd64-v1
  `alpha-148bb6b` 二进制通过上游资产 SHA256 校验，`-v`、`mihomo yq` 和含 TUN mips、
  IPv4/IPv6 Fake-IP、三协议嗅探及 standard GeoData 加载器的离线 `-t` 预检通过。
  未进行 OpenWrt SDK 交叉编译、Linux 真机升级或网络转发验证。

## 2026-12-14：Fake-IP 回环域名默认值整理

- 新安装默认 Fake-IP 过滤补入 `localhost.ptlogin2.qq.com`、
  `localhost.sec.qq.com`、`localhost.ptlogin2.weixin.qq.com`，避免 QQ/微信本地回环域名
  被分配 Fake-IP。
- 删除 Sniffer 默认忽略列表中的 `Mijia Cloud`。
- 本轮只调整 `mihomox.conf` 新安装默认值与回归断言；不增加升级迁移，升级继续保留已有
  UCI 选择。

## 2026-12-18：Zashboard 切换到 Starfie1d1272 维护分支

- 原 `Zephyruso/zashboard` 最后发布为 `v3.30.0`（2026-10-29）。用户指定的
  `Starfie1d1272/zashboard` 是 README 写明的独立维护延续，2026-12-14 发布 `v3.31.0`；
  资产为 `dist.zip`（9,588,893 字节，SHA256
  `f5f1c4556bf8173ab5cc9618eedee76167cdaadd659dbbb90b45d6fb4928eaea`）与
  `dist-no-fonts.zip`（2,901,057 字节，SHA256
  `6d3a63d839290e624265b1846931f44eb9f3ecc9f53101551bf6d2ee7f09cc02`）。
- 切换位置：`mihomox/Makefile` 的 `ZASHBOARD_URL`、`fetch_zashboard.sh` 默认 URL、
  `mihomox.conf` 的 `ui_url`、LuCI 的 UI Url 预设。构建期仍解析 `releases/latest` 并读取
  `expanded_assets` 中的 sha256 字段，不固定版本。
- LuCI 预设：`Zephyruso` 独有的 `dist-cdn-fonts.zip` 移除，改为新仓库提供的
  `dist-no-fonts.zip`（Zashboard (No Fonts)）。
- 迁移：`migrate.sh` 仅在 `ui_url` 仍是旧默认
  `https://github.com/Zephyruso/zashboard/releases/latest/download/dist.zip` 时改为新默认；
  自定义 URL 不动。
- 实测：`fetch_zashboard.sh` 对新仓库默认 URL 解析到 `v3.31.0`、SHA256 校验通过、解压得到
  `index.html` 与 `assets/app.js`。

## 2026-12-13：Nikki 1.27.0 同步与四项修复移植

- MihomoX：`4de6bc1a..e0c1af49`，只有 CI 版本提交（`v2026.12.10`）。
- 官方 Alpha 头：`af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0`（与 Nikki 的 `4cf6956` 一致）。
- OpenWrt-nikki：`aaf46bf..2f47af5`（v1.27.0），16 个提交。
- openwrt-clashoo：`3ec462e..0bff215`，27 个提交，全部是它自己的 Feed/CI/文档；`1728bea`
  的端口转发顺序修复不适用，MihomoX 的 nft 表优先级是 `dstnat + 1`，本就排在 fw4 DNAT 之后。

移植：

- `12b061b fix: restore tun routes after tun device recreated`：新增
  `mihomox/files/hotplug/net`（安装为 `/etc/hotplug.d/net/99-mihomox`）。核心被 procd
  拉起或运行时换核时 TUN 设备会重建，内核随之删除绑定在旧设备上的路由；脚本在设备
  `add`、`routing.state` 存在（表示上次劫持成功）且接口匹配时把
  `ip -4/-6 route replace ... table $tun_route_table` 补回；用状态文件而不是过早写入的
  `started.flag`。
- `9fa518b fix: keep flags interval/auto-merge only for ip/port sets`：
  `hijack.ut` 的 `dns_hijack_nfproto`、`proxy_nfproto`（nf_proto）、`lan_inbound_device`
  （ifname）、`bypass_dscp`（dscp）去掉 `flags interval` / `auto-merge`；IP 与端口集合保留。
- `4b295a3 fix: check if subscription section exists when update`：`update_subscription`
  在读取配置前先用 `uci -q get` 校验 section 类型，删除后的订阅不再落到“URL 必须是
  HTTP/HTTPS”的误导报错。
- `3647520 feat: support configuring request headers for subscription`：订阅弹窗新增
  `subscription_header` 匿名表（名称/值/用于信息/用于内容）；生成配置前把 header 写入
  `$TEMP_DIR` 下的 600 权限文件，curl 用 `-H @file` 同时作用于订阅信息和订阅正文。
  删除订阅时通过 `handleRemove` 一并清理关联 header。

不移植：内核版本 bump（构建期自动取 Alpha），缓存 db 保留、curl 参数转义、订阅元数据只在
成功后重置（MihomoX 已具备），Zashboard URL 调整（`dist.zip` 仍可解析到 v3.30.0）。

测试：`tests/test_backend_regressions.sh` 增加 hotplug、订阅 section/header、nft 集合标志
断言；`tests/test_luci_profile.js` 增加订阅 header 表断言。

## 2026-12-13：版本、GeoData 与导入失败处理复核

- MihomoX 主分支已同步至 `d0f0fb9`，两个包的 `PKG_VERSION` 更新为 `2026.12.13`。
- GeoData 固定资源更新到发布分支当前提交：MetaCubeX/meta-rules-dat `93afdc1`、
  Loyalsoldier/geoip `188fad3`、xishang0128/geoip `9e237c8`，Makefile 中的 URL 和
  SHA256 同步更新。
- `prune_missing_fake_ip_rule_sets` 依赖包声明的 `yq`。缺失时现在返回失败，让启动校验
  中止，不再静默跳过规则集清理。
- Nikki 导入脚本逐项检查文件复制和 UCI 配置转换，失败时终止导入，避免留下不完整的迁移结果。
- 以上变更通过 `tests/run.sh` 回归测试后再交付，未修改用户配置和运行时文件。

## 2026-12-10：Alpha 复核与 LuCI 配置面补齐

- 官方 Alpha：`100ff73..8fd7667`（2026-11-20 → 2026-12-10），共 15 个提交。`config/` 与
  `constant/` 无改动；`listener/` 只有 VMess/VLESS/Trojan/Snell 的入站修复；`docs/config.yaml`
  只新增 `xhttp-opts.max-receive-buffer-per-stream` 与 GOST relay 的 WebSocket 字段，都是
  节点级能力。其余为 TUN 的 sing-tun 0.4.30 升级、DNS `ResetConnection` 清理、WS Upgrade
  校验、sniffer 零字节连接、Hysteria 分片、TUIC ECH 等内部修复。
- 兼容性复核：从 `mixin.uc` 抽出 40 个顶层键 + 53 个嵌套键，逐个对照 Alpha 结构体的
  `yaml` tag，**0 个不存在**；用 Alpha `8fd7667` 的 darwin 二进制对等价完整配置跑
  `mihomo -t`（含 TLS 客户端认证、Fake-IP rule 模式、sniffer 三协议）通过。
- 本轮的配置面调整（按 `2026-12-10` 的复核结论）：
  - TUN 新增 `congestion-controller`（`cubic`/`reno`/`bbr`/`bbr3`，仅 mips 栈）、
    `udp-timeout`、`icmp-timeout`、`endpoint-independent-nat`。
  - 新增 `inbound-tfo`、`skip-auth-prefixes`、`external-controller-cors`
    （`allow-origins` / `allow-private-network`）以及 TLS 客户端认证
    （`client-auth-type` / `client-auth-cert`）；其中 `inbound-tfo` 和 CORS
    仅保留 `mixin.uc` 生成支持，不再显示在 LuCI。
  - DNS `enhanced-mode` 增加 `normal`，与 `redir-host`、`fake-ip` 并列。
  - 移除 TUN `dns-mode` 的 LuCI 选项与生成逻辑：sing-tun 只在 systemd-resolved
    （OpenWrt 没有）或 `auto-redirect` 的 hijack 规则中使用它，而 MihomoX 强制关闭
    `auto-route`/`auto-redirect`，DNS 劫持由 `hijack.ut` 的 nft 链完成；保留只会造成
    “选了没用”。mixin 文件仍可手写 `tun.dns-mode`。
  - `mihomox.conf` 的 `geodata_loader` 改回 `standard`：`0901aae4` 曾按上游默认改为
    `memconservative`，与 `2026-10-16` 的明确要求不一致，本轮按用户要求恢复。
  - API 密钥保持 `2333`（用户明确要求）；CORS 默认不写入以沿用内核默认值，需要时通过
    `uci set mihomox.mixin.api_cors_allow_origins` / `api_cors_allow_private_network` 配置。
- 后续解除门禁，并保留 UCI/`mixin.uc` 后端支持但不加入 LuCI 表单：
  - `inbound-tfo`、`inbound-mptcp`、`experimental.dialer-ip4p-convert`：低频或仅特殊网络
    需要的选项，已按 LuCI 精简原则从 `mixin.js` 移除；仍可通过 `uci set` 或 `mixin.yaml`
    配置。`inbound-mptcp` 仅当 `/proc/sys/net/mptcp/enabled` 存在且值为 `1` 时才写入；
    Go 的 `SetMultipathTCP(true)` 使用 `IPPROTO_MPTCP`，内核没有 `CONFIG_MPTCP` 时监听会
    直接失败，因此在不支持的固件上选择该选项等于不生效，`mihomox.init` 会向 `app.log`
    写一条忽略提示。
  - `geosite-matcher`：`succinct`（默认，省内存）/ `mph`（匹配更快，更吃内存）。
  - `dns.listen-routing-mark`：DNS 监听 socket 的 fwmark（Linux）；只有需要单独给 DNS 监听
    做策略路由时才用。
  - `external-controller-cors`（`api_cors_allow_origins` / `api_cors_allow_private_network`）：
    仅约束浏览器跨域调用外部控制 API，低频且涉及 API 暴露面，保留 UCI 生成但不显示在 LuCI。
- 仍未暴露：`global-ua`、`etag-support`（上游默认 true）、`sub-rules`、`tunnels`、`ntp`、
  `listeners`（可在 mixin 文件手写）。
- 测试：`tests/test_luci_mixin.js` 增加新选项断言并断言 `tun_dns_mode` 不再出现；
  `tests/test_mixin_generator.js` 增加 13 条生成映射断言；`tests/test_default_settings.sh`
  改为断言 `geodata_loader=standard` 且不再断言 `tun_dns_mode`。

## 2026-11-22：参考源同步与大陆 IP 白名单更新加固

- MihomoX 自身：`448cc3d..b0fed35`，只有一次 CI 发版提交，代码无变化。
- 官方 Mihomo Alpha 头：`100ff73ae769c15562d6e174e88bf0da401ec4e2`（
  `git ls-remote refs/heads/Alpha` 实测），构建期资产与之对应。
- OpenWrt-nikki：`78e1a75..aaf46bf`，2 个提交，只改 `mihomo-alpha/Makefile` 和
  `mihomo-meta/Makefile` 的内核版本（alpha `0455d0d`、meta `v1.19.34`）与镜像摘要。
  MihomoX 构建期通过 `mihomox/scripts/fetch_mihomo.sh` 独立解析 Prerelease-Alpha 资产，
  实测当前解析结果为 `mihomo-linux-amd64-v1-alpha-100ff73.gz`；无需固定上游提交。
- openwrt-clashoo：`2d264af..3ec462e`，24 个提交。聚合 Feed 重写、文档站、依赖升级和
  规则数据刷新都属于 clashoo 自己的发布链，不适用。移植下面这一条。
- 移植 `7c8892a`（大陆 IP 白名单更新的失败可诊断性）。原实现把 `awk`/`nft` 的报错
  重定向到 `/dev/null`，失败只留一句 `nft set update failed`；`$TEMP_DIR` 又会被
  `trap` 清空，事后无法定位坏行。
  - 校验逻辑收敛到 `include.sh` 的 `normalise_china_ip_list()`：逐行记录被拒行到
    `<family>.bad`，由 `update_china_ip.sh` 把首个命中写进 `ChinaIP` 日志。
  - 新增 IPv4 前导零和前缀检查：`010.1.2.0/24` 这类写法 nft 会直接拒绝，原正则放行；
    同时对前缀 >32 与每段 >255 做显式拦截。IPv6 补充前缀 >128 检查。
  - `nft -c` / `nft -f` 的 stderr 落到 `<family>.nft-error`，失败时记首行、条目数和
    `nft --version`。
  - 失败现场复制到 `/tmp/mihomox_china_ip_failed_<family>.txt`（可用
    `MIHOMOX_KEEP_FAILED_DIR` / `MIHOMOX_KEEP_FAILED_PREFIX` 覆盖），不随 `trap` 消失。
  - curl 失败也记录首行错误，不再静默跳到下一个源。
  - 测试：新增 `tests/test_china_ip_failure_log.sh` 并加入 `tests/run.sh`，覆盖前导零、
    前缀越界、IPv6 前缀越界、`nft` 拒绝候选文件与在线 set 两条分支、成功后正常安装；
    断言失败时目标 nft 文件保持不变、日志含行号与 nft 原始报错。
- 不移植：`6a64b45` 的 fake-ip-filter 剪枝（MihomoX 在 `448cc3d` 已自带
  `prune_missing_fake_ip_rule_sets` 并有测试）、`69828fb` 的 Mips 栈与 eBPF 识别
  （MihomoX 的 `tun_stack` 早已含 `mips`，不支持 eBPF 核心）、`eed0cee` 的 BTF
  同系列回退（MihomoX 无 BTF 安装逻辑）。

## 2026-11-05：Mihomo Alpha、Zashboard 与必要防护

- Mihomo：`94b13aed..69c16319`，共 11 个提交。需要跟随的运行时修复包括
  `CVE-2026-97031`（crypto/tls）、SOCKS 域名长度整数溢出、HTTP CONNECT 响应粘包、
  TFO 兼容性和上游缓存读取。构建与运行时本就跟随 Alpha，无需固定版本；设备已从
  `alpha-6780eee` 升级到 `alpha-69c1631`，最终配置预检通过。
- 配置面新增 `tun.dns-mode`，只接受 `disabled` / `native` / `hijack`；留空保持旧行为。
  MihomoX 新增同名 UCI 选项并默认留空，不改变现有安装。
- Zashboard：`v3.29.1..v3.30.0`，共 10 个提交。包含 axios/dompurify/Vue 更新、Clash API
  版本响应校验、后台标签页连接历史上限和连接页改进。默认 `latest` 构建会自动使用该版本；
  设备已核对为 `v3.30.0`。
- OpenWrt-nikki：`main` 仍为 `78e1a75`，本轮无更新。
- 参考 `openwrt-clashoo`：`65acfca..2d264af`，共 36 个提交。采用其中两类必要防护：
  启动前移除引用不存在 `rule-provider` 的 Fake-IP filter 条目；运行日志增加固定
  16 MiB 硬上限，超限时原地保留最后 1 MiB。MihomoX 通过每分钟轻量脚本和启动前检查执行，
  不依赖用户配置的 5 分钟定时清理。

## 2026-10-21：发版版本号改为自动跟随 UTC+8 日期

- 背景：`PKG_VERSION` 一直靠人工跟日期。`2026-10-16` 那次改动漏了升版本号，发版只能
  往后滚出 `v2026.10.15.1`；`2026-10-21` 的提交又漏了一次，滚出 `v2026.10.16.2`
  （tag 日期与实际发版日期相差 5 天）。
- 改法：`scripts/release-version.sh` 不再从 `Makefile` 取 `PKG_VERSION`，改为取发版时的
  UTC+8 日期；`--check-remote` 仍负责跳过当天已占用的 tag 并滚动序号。新增 `--emit`
  一次输出 `release_version` / `pkg_version` / `pkg_release` 三行供 `$GITHUB_OUTPUT`
  使用，新增 `--set-pkg-version` 把算出的日期写回两个 `Makefile`。
- 工作流：`validate` 用 `--check-remote --emit` 解析；`sync` job 先 `--set-pkg-version`
  再 `--set-pkg-release`，然后提交推送，最后由该提交构建。因此提交里残留的旧
  `PKG_VERSION` 会被覆盖，忘记改版本号不再产生错误日期的 release。
- 实现细节：日期用 `TZ=Asia/Shanghai date` 分字段取值后手动去前导零，避免依赖 GNU 专有的
  `%-m`/`%-d`。
- 两个包的 `PKG_VERSION` 与 `PKG_RELEASE` 仍必须分别相等，否则脚本拒绝生成 tag。
- 测试：`tests/test_release_support.sh` 改为用 `--date` 固定日期断言，并覆盖
  `--emit`、`--set-pkg-version`、同日滚动以及“陈旧 `PKG_VERSION` 不得影响 tag”。

## 2026-10-16：默认值调整与版本号补正

- 按需求调整出厂默认值：`start_delay` 0→10、`api_secret` 空→`2333`、认证 `password`
  空→`2333`、`tun_enabled` 0→1、`geodata_loader` `memconservative`→`standard`、
  `udp_mode` `tproxy`→`tun`（`tun_stack` 原本已是 `mips`，`tcp_mode` 保持 `tproxy`）。
- `uci-defaults/init.sh` 原本**无条件**重新生成 `api_secret`，会覆盖包内默认值，改为仅在为空时
  生成；认证密码循环本就有判空，无需改动。`README.md` 的随机凭据声明同步为固定凭据。
- 版本号补正：上述改动提交于 `2026-10-16`（UTC+8），但 `PKG_VERSION` 未同步，仍为
  `2026.10.15`，导致 `release-packages` 只能往后滚出 `v2026.10.15.1`。按“版本号等于提交当天
  UTC+8 日期”的既有惯例（历史 7 次提交逐一核对一致），把 `PKG_VERSION` 更正为 `2026.10.16`、
  `PKG_RELEASE` 重置为 1，生成 tag `v2026.10.16`。
- 同批修正：`tests/test_default_settings.sh` 的断言随新默认值同步（首次触发 `38826502071` 因
  `validate` 的 `test` 步骤失败而中断，`sync`/`release`/`feed` 全部 skipped）。

> 2026-11-23 后续：按用户要求恢复固定默认凭据 `2333`。新安装直接写入 `2333`；升级只把
> 空白字段补为 `2333`，已有 `2333` 或自定义值保持不变。Fake-IP 默认列表同时补入 Windows NCSI
> 域名，并接入 `dns.fake-ip-disable-mapping`；绝对 UI Path 校验与 Alpha 的
> home/`SAFE_PATHS` 语义一致。

## 2026-10-15：Mihomo Alpha、Nikki 与 Zashboard

- Mihomo：官方 `Alpha` 最新提交为 `94b13aed49b8dc41973e4bb3f721c5fa2c5c5c1f`（2026-10-13），
  上一轮审计基线为 `5019cc09`（2026-09-19），范围共 22 个提交；稳定版为 `v1.19.32`
  （2026-09-30）。
- Zashboard：`latest` 从 `v3.28.0` 更新为 `v3.29.1`（2026-09-23）。实测 `dist.zip`
  9,570,334 字节，SHA256 `4f16cce229e223bd07b5a3daccfbfb8bf349d7335572d412959284ab6c9bab50`，
  与 GitHub 发布资产 `digest` 字段一致；该值仅作为审计证据，不写回默认 Makefile。
- Nikki：`7b203f6` 到 `78e1a75`，范围 5 个提交。

### Mihomo Alpha

- 配置面：`config/config.go` 的 `yaml:` 键名集合与上一基线逐条比对，新增/删除/改名 **0 条**
  （两版各 189 条）。该比对只覆盖键名，**同一键名新增到另一个结构体位置时不会显现**，
  因此仍按结构体 diff 复核：
  - 新增 `tun.congestion-controller`（string，取值 `cubic`/`reno`/`bbr`/`bbr3`，仅 mips 栈
    生效），同时出现在 `listener/config/tun.go` 与 `hub/route/configs.go` 的 PATCH schema。
  - `63bd52ec`、`88dcbf7f`：默认 TUN 栈由 `gvisor` 改为 **`mips`**，`tun` 与 tun `listener`
    两条路径都改。
- 决策 1（移植）：MihomoX 的出厂默认 `tun_stack` 由 `mixed` 改为 **`mips`**，与上游默认一致
  （先例：`geodata-loader` 默认值同样对齐上游）。只改 `mihomox/files/mihomox.conf` 的新安装
  默认值，迁移脚本不得覆盖已有安装的 UCI 选择。
- 决策 2（不移植）：`tun.congestion-controller` 不暴露为 UCI/LuCI 字段。它是仅对 mips 栈生效
  的调优项，上游默认不设置；MihomoX 的 TUN 面保持最小集合（enable/device/stack/mtu/gso/
  gso-max-size/dns-hijack）。
- 其余提交为内核内部修复，随内核升级自然获得，无配置面动作：mipstack 惰性接收缓冲与 RX 校验和
  卸载、UDP/ICMP 错误对齐、`e4dd968d`（重载克隆 fake-ip 池时保留分配状态）、
  `80101933`（限制 DoH 拨号堆积）、`df1b07af`（亚毫秒 URL 测试被误报为失败）、
  `94b13aed`（dialer-proxy 环路检测的二次复杂度）、`349af191`（内置 shadowsocks 监听无法
  关闭）、`3025efad`（load-balance 的 `hash-key`，节点级能力）、`3c947c76`（xhttp
  `extra.headers`，节点级能力）。
- 未新增 outbound 类型：`adapter/parser.go` 与 `constant/adapters.go` 本范围无改动。

### OpenWrt-nikki

- `bf032e5 chore: update mihomo-meta to v1.19.32`：Nikki 的独立核心包版本。MihomoX 不交付
  独立核心包，无需移植。
- `9d561a2 feat: support mips tun stack`：为 LuCI 增加 `mips` 选项。MihomoX 已在
  `2026-09-18` 移植（`mixin.js` 的 `o.value('mips', 'Mips')`），无需重复。
- `20b2abf fix: test profile execution with environment variables`：**需要移植**。Nikki 的
  `-t` 预检改为带上与真实启动相同的环境变量。MihomoX 的 `test_profile` 原本直接执行
  `$PROG -d "$RUN_DIR" -t`，而 procd 启动时注入 7 个环境变量（GOMAXPROCS、GOMEMLIMIT、
  SAFE_PATHS、DISABLE_LOOPBACK_DETECTOR、QUIC_GO_DISABLE_GSO、QUIC_GO_DISABLE_ECN、
  SKIP_SYSTEM_IPV6_CHECK）；预检与实际启动环境不一致时，配置可能在预检通过后于真实启动
  失败。已按同样方式移植，并在 `tests/test_default_settings.sh` 增加断言。
- `31339d5 chore: bump version to 1.26.2`：Nikki 自身版本号，无需移植。
- `78e1a75 fix: do not restart cron service after crontab changed`：**需要移植**。Nikki 删除了
  写入 crontab 后的 `/etc/init.d/cron restart`。核实 busybox crond 自身会在 crontab 目录
  mtime 变化时重扫（`miscutils/crond.c` 的 `rescan_crontab_dir()`），因此重启共享的 cron
  服务没有必要；而且 MihomoX 的 `reload_service()` 是 `cleanup` 加 `start`，每次重载都会
  触发该重启。已移除 `start_service` 与 `cleanup` 两处重启以及 `reload_cron` 记账。
  - 边界说明：busybox crond 只比对**目录** mtime，`echo >> crontab` 这类追加不改变目录
    mtime，因此新追加的条目最迟在下一次强制重扫（约 60 分钟）生效；`sed -i` 经临时文件加改名
    会改变目录 mtime，所以删除条目约 1 分钟内生效。定时重启、日志清理、China IP 更新的周期都
    远大于该窗口，判定影响可忽略。

本轮从 Alpha 对齐 TUN 默认栈、从 Nikki 移植预检环境变量与 cron 重载行为；面板可选项集合未变。

包版本：本轮改动 `mihomox` 包内容（`mihomox.conf`、`mihomox.init`），按日期式规则把
`PKG_VERSION` 从 `2026.10.5` 更新为 `2026.10.15`，两个包保持一致并把 `PKG_RELEASE` 重置为 1，
生成 tag `v2026.10.15`（解析实测未被占用）。

## 2026-10-05：发布 tag 自动滚进

- 反复出现的失败模式：每次成功发布都会占用一个 tag，之后重跑 `release-packages` 仍然
  解析出同一个 tag，被拒绝。已连续发生四次（`v2026.9.18`、`v2026.9.21`、`v2026.9.30`、
  `v2026.9.30.1`）。
- 改为自动滚进：`scripts/release-version.sh --check-remote` 现在跳过本日期已占用的 tag，
  返回第一个空闲 tag；新增 `--pkg-release`（打印对应 `PKG_RELEASE`）和
  `--set-pkg-release N`（写回两个 Makefile）。
- `release-packages` 新增 `sync` job，把 `PKG_RELEASE` 写回并提交推送，
  `release` job 改用该提交，`target_commitish` 也指向它。
- 未验证：新 job 编排需要真实 CI 运行确认（推送权限、job 输出传递）。

## 2026-10-05：发布标签冲突（v2026.9.30.1 已占用）

- `3e01ffc`（`PKG_RELEASE=2`）的发布已占用 `v2026.9.30.1`，产物为
  `mihomox_x86_64-SNAPSHOT.tar.gz`。2026-10-03 重跑 `release-packages` 时再次在
  “resolve release version” 被拦下，报 `release tag v2026.9.30.1 already exists on origin`。
- 日期已推进，按日期式规则把两个包的 `PKG_VERSION` 更新为 `2026.10.5`，`PKG_RELEASE`
  重置为 1，生成新 tag `v2026.10.5`。
- 未验证：本轮不发公开构建。

## 2026-09-30：发布标签冲突（v2026.9.30 已占用）

- `5cb9319` 的发布已占用 `v2026.9.30`；切到 OpenWrt SNAPSHOT 后重跑 `release-packages`
  再次在 “resolve release version” 被拦下，报 `release tag v2026.9.30 already exists on origin`。
- 同日第二次发布，按日期式规则保持 `PKG_VERSION=2026.9.30`，把两个包的 `PKG_RELEASE`
  一起加一到 2，生成新 tag `v2026.9.30.1`。
- 未验证：本轮不发公开构建。

## 2026-09-30：发布标签冲突（v2026.9.21 已占用）

- 2026-09-20 的发布已占用 `v2026.9.21`；2026-09-29 重跑 `release-packages` 在
  “resolve release version” 被 `scripts/release-version.sh --check-remote` 拦下，报
  `release tag v2026.9.21 already exists on origin`。
- 本轮无参考源改动。按日期式规则把两个包的 `PKG_VERSION` 更新为 `2026.9.30`，
  `PKG_RELEASE` 保持 1，生成新 tag `v2026.9.30`。
- 未验证：本轮不发公开构建，真机数据面未复测。

## 2026-09-21：Mihomo Alpha

- Mihomo：官方 `Alpha` 最新提交为 `5019cc090ed7cafb76643f964a76b1e97aee2985`（2026-09-19）；
  上一轮审计基线为 `fbb6742`（2026-09-16）。范围 `fbb6742..5019cc09` 共 1 个提交。
  稳定版仍为 `v1.19.31`（tag 指向 `ab405bad`，2026-09-14）。
- 核对结果：
  - `5019cc09 fix: potential race condition in c.idleSession.Len() in idleCleanupExpTime() for anytls (#3225)`
    只改 `transport/anytls/session/client.go`，把 `sessionToClose` 的分配移进 `idleSessionLock`。
  - 配置面：`config/config.go` 的 `yaml:` tag 集合与 `fbb6742` 逐条一致（189 条，`comm -3` 无输出）。
  - API 面：`hub/route/` 与 `fbb6742` 无差异，路由表与 `/version` 返回结构未变。
  - CLI 面：`main.go` 未变，`-v` 输出格式不变，`update_core.sh` 的版本解析仍命中。
  - 结论：无需移植；不改配置、不改面板、不改测试。
- 与更早基线 `ac017cdd`（2026-08-16，Nikki 侧记录）的差异复核，均不需要本仓库动作：
  - 新增 `tun.processors-per-channel`（gVisor 专用，上游源码注释标注为非公开选项，默认 1）。
  - TUN `stack: mips`（`ab405bad`）已在上一轮移植，`constant/tun.go` 与面板选项保持一致。
  - 新增 `easytier` outbound、`et://` / `easytier://` DNS 名称服务器、ZeroTier `identity-secret`，
    均为节点级能力，按既有决策不暴露为 UCI/LuCI 字段。
  - 删除或改名的键：0 条。
- 资产核对：`mihomo-linux-amd64-v1-alpha-5019cc0.gz` 存在；构建期 `fetch_mihomo.sh` 与运行时
  `update_core.sh` 的资产解析都要求“前缀匹配 + `.gz$`”，新增的 `.deb` 与 `-go120-`/`-go123-`
  变体不会被误选；实测
  `sh mihomox/scripts/fetch_mihomo.sh --arch x86_64 --channel Prerelease-Alpha --resolve-alpha-only`
  输出该资产名，退出状态 0。
- Zashboard latest 仍为 `v3.28.0`，无需变更。
- 包版本：审计本身不含包内容改动，但上一版 `v2026.9.18` 的 tag 已被
  `2026-09-18` 的 release 占用，直接重跑会被 `release-version.sh --check-remote` 拦下
  （报 `release tag v2026.9.18 already exists on origin`）。按日期式规则把 `PKG_VERSION`
  更新为 `2026.9.21`、`PKG_RELEASE` 保持 1，生成新 tag `v2026.9.21`；该 tag 本次构建会
  打包上游最新 Alpha `5019cc09`。
- 未验证：新内核的真机数据面（TUN/TPROXY 转发、断流表现）本轮未复测；本轮只做源码与资产面核对。

## 2026-09-18：Mihomo Alpha 与 Zashboard

- Mihomo：官方 `Alpha` 最新提交为 `fbb674227d5cf5a3796a1dd1451849fa1872884a`（2026-09-16）；
  上一轮审计基线为 `68ec4fae`（2026-08-31）。范围 `68ec4fae..fbb6742` 共 38 个提交。
  稳定版为 `v1.19.31`（2026-09-14）。
- 核对方法（沿用 2026-09-01 的结论：`-t` 通过不能证明键名正确，上游对未知键静默忽略）：
  在两个 revision 上分别编译 `config.DefaultRawConfig()` 的反射遍历程序，展开全部 `yaml:`
  路径后逐条比对。
  - `68ec4fae`：179 条路径；`fbb6742`：180 条。差异只有新增 `.tun.processors-per-channel`，
    没有任何路径被删除或改名，字段类型也全部一致。
  - `mixin.uc` 写入的路径在 Alpha 中全部命中；`.lan-allowed-ips`、`.lan-disallowed-ips`、
    `.hosts`、`.sniffer.sniff{}` 这类反射遍历无法展开的 `[]netip.Prefix` 与 map，已在源码
    中逐一确认仍然存在（`config/config.go:414-415`、`hub/route/configs.go:113`）。
  - 枚举核对：`fake-ip-filter-mode`、sniffer 协议集合、TUN stack 枚举均在范围内；
    `constant/dns.go` 与 `constant/sniffer/` 本次零改动。
- 实测：用 `-tags with_gvisor` 从 `fbb6742` 源码构建 alpha 内核，对覆盖 MihomoX 全部输出
  字段的“全字段”配置执行 `-t`，结果 `configuration file ... test is successful`，
  无 warning/deprecation。
- 上游修复核对（有实际影响的项）：
  - `5f951098 fix: DomainSet wildcard matching with overlapping rules`：在 `68ec4fae` 上用
    该提交的三组用例复现，`*.example.com` + `dead.a.example.com` 查 `a.example.com`
    等三条全部失败；在 `fbb6742` 上同一用例通过。这是本仓库当前运行基线里真实存在的规则
    匹配缺陷，新 Alpha 已修复，换内核即可获得，无需改配置或代码。
  - `77b9393c fix: preserve domain rules across Foreach round trips`：影响 `+.domain` /
    `.domain` 往返与 MRS 导出；MihomoX 不导出规则集，只在 `.mihomox-rules` 写普通规则
    字符串，不受影响。
  - `c210be21`（geodata 16 KiB 读缓冲）、`92433dba`（gVisor 内存默认值
    `processors-per-channel=1`）、`2ecceb5b`（mipstack 背压）属内核内部优化，无配置面变化。
  - 其余提交为各 outbound/inbound 的连接生命周期修复与 EasyTier/ZeroTier 新能力，
    不改变 MihomoX 写入的字段。
- 新增能力核对：
  - `ab405bad`（TUN 新增 `stack: mips`）：核心新增 `TunMips` 枚举。实测
    `stack=system/gvisor/mixed/mips` 四种 `-t` 全部通过，非法值报 `invalid tun stack`。
    MihomoX 的 LuCI 原本只提供 system/gvisor/mixed，该栈在页面上无法选择。
    决策：**移植**。`mixin.js` 增加 `o.value('mips', 'Mips')`，`tests/test_luci_mixin.js`
    增加四种栈的存在性断言。mipstack 不需要 `with_gvisor` 构建标签，对内存受限设备比
    gVisor 更省内存。
  - `dca26db0`（EasyTier outbound）：新增 outbound 类型与 `et://` / `easytier://`
    名称服务器；属节点级新能力，MihomoX 节点列表由订阅提供，不做静态枚举，无需移植。
  - `390870c7`（ZeroTier `identity-secret`）：同为节点级字段，无需移植。
  - `processors-per-channel`：上游标注为 "Non-public option; do not include it in the
    document"，默认值 1 已由核心内部生效；MihomoX 不写该键，保持默认，无需移植。
- 默认值兼容性：把 `mihomox.conf` 随包发布的全部域名模式（`+.lan`、`+.local`、
  `+.gstatic.com`、`+.miwifi.com`、`+.market.xiaomi.com`、`+.push.apple.com`、
  `Mijia Cloud`）送进 Alpha 的 `trie.ValidAndSplitDomain()`，全部 accepted；非法样例按预期
  报具体原因（`a*b.com` 通配符必须占满整个 label、`example.com.` 不允许尾点、空值与首尾
  空白各有对应错误）。默认配置不会因更严格的解析器在新内核上启动失败。
- API：`/configs` 的 PATCH schema 只新增可选的非公开字段 `processors-per-channel`，
  现有端点与 Zashboard 调用不受影响。
- Zashboard：`latest` 从 `v3.24.0` 更新为 `v3.28.0`（2026-09-17）。实测 `dist.zip`
  9,428,099 字节，SHA256 `8d966a3b75292764d16a0e5796b6c6de0468bc71a7e9302f430f27b681f77b43`，
  与 GitHub 发布资产 `digest` 字段一致；该值仅作为审计证据，不写回默认 Makefile。
  MihomoX 构建时动态解析 `releases/latest` 并校验 SHA256，不固定标签，无需代码改动。

本轮从 Alpha 移植 `stack: mips` 的 LuCI 可选值，并记录 wildcard 匹配缺陷已由新内核修复。

包版本：本轮同时改动两个包的内容（`mihomox` 的 `include.uc`/`debug.sh`，
`luci-app-mihomox` 的 `mixin.js`/`luci.mihomox`），按版本规则把 `PKG_VERSION` 从
`2026.9.1` 更新为日期式 `2026.9.18`，两个包保持一致并把 `PKG_RELEASE` 重置为 1。

Release tag 规则同时改为“日期 + 递增序号”：tag 由 `scripts/release-version.sh` 生成，
`PKG_RELEASE=1` 时是 `v2026.9.18`，同日再发布则 `PKG_RELEASE=2` 对应 `v2026.9.18.1`。
旧的 `v<PKG_VERSION>-<release>-<release>` 方案弃用（`v2026.9.1-1-1` 已被 `47a00a9`
占用，是同一天重发时撞车的根因）。工作流带 `--check-remote`，目标 tag 已存在即失败。

## 2026-09-18：Nikki

- 上游：`nikkinikki-org/OpenWrt-nikki`
- 旧参考：`3799926`
- 已审计至：`7b203f6`
- 范围：`3799926..7b203f6`（2 个提交）

审计结果：

- `21befe0 fix: read yq output fully before json() in load_profile (#905)`
  - `json(process)` 走 `uc_json_from_object()` 的 1024 字节分块增量解析；当 yq 输出的 JSON
    正文长度正好是 1024 的整数倍时，`}` 落在块尾、尾随换行落在下一块，ucode 把这一情形判为
    `Trailing garbage after JSON data`，`load_profile()` 抛异常，hijack 规则不再生成。Nikki 上
    表现为内核继续运行、LAN 流量静默绕过代理；任何一次配置编辑都可能让同一台设备在成功和
    失败之间切换，与内容无关，只与长度对齐有关。
  - MihomoX 存在同一调用形态 3 处：`mihomox/files/ucode/include.uc` 的 `load_profile()`
    （`hijack.ut` 启动路径直接依赖）、`mihomox/files/scripts/debug.sh` 与 rpcd
    `luci-app-mihomox/.../luci.mihomox` 的 `profile` 方法。
  - 决策：三处全部改为 `json(process.read('all'))`，并在 `tests/test_backend_regressions.sh`
    增加禁止 `json(process)` 的静态断言。复现证据与回滚见
    `.codex-verification/nikki-905-popen-json-audit-20260918/`：用 json-c 复刻
    `uc_json_from_object()` 的分块循环，96256 字节正文必失败、96257 字节（含“前导一个空格”
    的对照）通过；90000..98000 区间失败点恰为每 1024 字节一次。
  - 差异说明：MihomoX 在 hijack 之后检查 `nft list tables`，缺失即回滚并停止服务，不会像
    Nikki 那样静默继续运行；yq 输出为空时错误形态由 `null` 变为语法异常，两条都是错误路径。
  - 兼容性：`read('all')` 自 ucode fs 模块引入即存在，不影响 OpenWrt 23.05 兼容下限。
- `7b203f6 chore: update mihomo-meta to v1.19.31 (#906)`
  - 只更新独立 `mihomo-meta` 包版本与镜像哈希。
  - 决策：MihomoX 不交付独立核心包，无需移植。

本轮只移植 `json(process)` 分块解析修复及其回归断言，不合并 Nikki 提交或目录。

## 2026-09-01：Mihomo Alpha 全字段核对

- 官方 `Alpha` 最新提交为 `68ec4fae652318bb1474bdfca3918191b167806d`（2026-08-31）。
  `65287f0e..68ec4fae` 只有 `68ec4fae fix: ipv6 url parse in xhttp (#3160)`，仅改
  `adapter/outbound/vless.go`，不涉及配置字段和 API。
- 核对方法：上游对未知键静默忽略（实测塞入 `bogus-key-xyz`、拼错的 `dns.fake-ip-rang`
  和残留的 `mihomox-rules` 后 `mihomo -t` 仍然通过），因此 `-t` 通过不足以证明键名正确。
  改为解析上游 Go struct 的 `yaml:` tag 并递归展开 `RawConfig`，逐条比对
  `ucode/mixin.uc` 与 `mihomox.init` 写入/读取的 93 个配置路径：全部命中，0 缺失。
- 实测：用真实订阅节点生成“出厂默认值”和“全字段”两份配置，`mihomo -t`（alpha-68ec4fa）
  均通过，无 deprecation 警告。
- 枚举核对：`fake-ip-filter-mode` 的 `rule` 对应 `constant/dns.go` 的 `FilterRule`；
  sniffer 协议集合等于 `constant/sniffer/sniffer.go:26` 的 `List`（`TLS/HTTP/QUIC`，比较前
  `ToUpper`）；`Mijia Cloud` 通过 `trie.ValidAndSplitDomain`（`2f7eae5a` 只收紧首尾空白、
  尾点、空 label 和错位通配符）；rule-provider 的 `size-limit`/`interval` 以字符串传出无碍，
  上游 decoder 开启 `WeaklyTypedInput`；GeoData 文件名与 `constant/path.go:18-20,136-144` 一致。
- 适配 1：`mihomox.init` 的 TUN 预检 yq 表达式括号不平衡（9 开 10 闭），yq 报
  `bad expression, got close brackets without matching opening bracket` 并退出非零，
  使该检查从未生效。已补外层括号，并在 `tests/test_backend_regressions.sh` 增加对全部 yq
  表达式的括号平衡断言。
- 适配 2：`QUIC_GO_DISABLE_ECN` 单靠 procd 环境变量无效——`hub/executor/executor.go:218`
  会按 `config/config.go:573` 的内置默认 `true` 重新 `os.Setenv`，而 quic-go 在建连时才
  `strconv.ParseBool`（`sys_conn_oob.go:62`）。改为由 mixin 输出
  `experimental.quic-go-disable-gso` 和 `experimental.quic-go-disable-ecn`，出厂默认与上游
  对齐（ECN 关闭），迁移脚本把既有安装的存量值对齐到实际运行行为。`QUIC_GO_DISABLE_GSO`
  原本就有效（上游默认 `false`，核心不覆盖），保留环境变量以覆盖 `core_only` 模式。
- `/proxies`（`85c1798f`，2026-07-02）不再合并 proxy-provider 节点。MihomoX 前端只调
  `POST /upgrade/ui`，其余走通用 passthrough，不受影响；面板侧由 Zashboard 负责，latest
  已在该提交之后。
- Zashboard latest 仍为 `v3.24.0`，与上一轮记录一致，无需变更。
- keep-alive 三项不设值时，上游落到 `component/keepalive/tcp_keepalive.go` 的 `0/0/false`，
  go1.23+ 路径下等价于 `net.KeepAliveConfig{Enable:true, Idle:0, Interval:0}`，Go 文档零值为
  15s/15s/9，抗 NAT 老化有利，本轮不改。
- 断流实测（本机 alpha-68ec4fa，仅回环端口，不启用 tun/tproxy/redir）：持续下载
  290 MB/300 s，每秒采样无 ≥3 s 停顿窗口；定频探测 33/33、DNS over UDP 110/110 成功；
  内核日志 0 条 warn/error。空闲复用 A/B 中经代理（60 s、95 s 正常，125 s 收到 FIN）比直连
  （60 s 即被关）撑得更久，属源站 keep-alive 策略，不是断流。
- 未暴露但可考虑的上游能力：`external-controller-cors`、`ntp`、`etag-support`、`global-ua`、
  `sub-rules`、`external-doh-server`、rule-provider 的 `header`/`path-in-bundle`/`inline`，
  以及规则类型中缺少的 16 种。`external-controller-routing-mark` 继续按上一轮决策不暴露。
- 未验证：nftables 重载对已建立连接的影响、tproxy/conntrack UDP 老化、TUN 栈真机行为，
  以及修复后 TUN 预检的真机拦截效果。
- 本轮对应包版本统一更新为 `2026.9.1`，两个包的 release 保持 1。

## 2026-08-17：Nikki

- 上游：`nikkinikki-org/OpenWrt-nikki`
- 旧参考：`388f34e`
- 已审计至：`3799926`
- 范围：`388f34e..3799926`（5 个提交）

审计结果：

- `3799926 fix: redundant cron task in edge cases`
  - 仅在文件中发现旧任务时清除 `#mihomox` Cron，并确保删除任务后重启 Cron；停止时
    没有 MihomoX 任务则不做无意义重启。
  - 决策：按 MihomoX 的定时重启、日志清理和 China IP 更新范围移植，并补静态回归测试。
- `2221830 fix: allow read/write to the target of log file symbolic link`
  - OpenWrt 的 `/var/log` 最终指向 `/tmp/log`，LuCI 文件读取会校验解析后的目标路径。
  - 决策：为 `/tmp/log/mihomox/*.log` 增加读写 ACL，保留原 `/var/log` 路径，并补 ACL 测试。
- `8aaa68c`、`6beb04c` 更新 Alpha 内核至 `3cac869`、`ac017cd`。
  - MihomoX 通过官方 Release 资产独立解析最新 Alpha；当前设备和构建链已使用 `ac017cd`。
  - 决策：无需移植独立 `mihomo-alpha` 包版本。
- `c7cee04` 更新稳定内核至 `v1.19.30`。
  - MihomoX 不交付独立 `mihomo-meta` 包。
  - 决策：无需移植。

本轮只移植 Cron 生命周期和日志真实路径 ACL，不合并 Nikki 提交或目录。

## 2026-08-30：Mihomo Alpha 与 Zashboard

- Mihomo：官方 `Alpha` 最新提交为 `65287f0e0f3f8e5aaa1e95ded15a80235ecb8c04`（2026-08-29），稳定版为 `v1.19.30`（2026-08-16）。核心下载脚本已能动态解析并校验最新 Alpha 资产。
- API：REST/WS 端点、Bearer 认证、`/storage`、`/rules/disable`、`/configs` 和 `/upgrade/ui` 与 MihomoX/Zashboard 调用保持兼容。
- 适配：补充 TLS 证书对校验、Fake-IP Rule 模式、DNS policy 依赖、UI 路径/名称和域名通配符校验；启动时提示已移除的旧字段。
- Zashboard：默认改为 `releases/latest/download/dist.zip`，构建时解析发布位置并动态获取 SHA256；不再固定旧版本标签。
- 实测 latest 为 `v3.24.0`，`dist.zip` SHA256 为 `5ba15d3388adf0483929970663053871c530312224dd6d13bdf396a7f517697b`；该值仅记录审计证据，不写回默认 Makefile，避免固定版本。
- 默认 GeoData loader 调整为 `memconservative`，与当前核心默认值一致。
- `external-controller-routing-mark` 属于可选能力，本轮未暴露到 UCI/LuCI；`dns.listen-routing-mark` 已暴露。不影响现有面板和配置兼容。
- 本轮对应包版本统一更新为 `2026.8.30`，两个包的 release 重置为 1。

本轮未发现需要移植的 Mihomo API 破坏性变更。

## 2026-08-24：Clashoo（最终审计与移植）

- 上游：`kenzok8/openwrt-clashoo`
- 已审计至：`a93f16f`
- 范围：`53f0766..a93f16f`（17 个提交）

审计结果：

- `062cbf7 fix acl catch-all ordering and log date offset`
  - LAN ACL catch-all 规则排到设备规则之后；日志日期字段偏移修正。
  - 决策：移植 catch-all 排序到 `hijack.ut`。MihomoX 无对应 log_format.awk。
- `1126a25 Skip local domains in injected sniffer`
  - Sniffer skip-domain 加 `+.lan`/`+.local`，防止嗅探覆盖局域网域名真实 IP。
  - 决策：修改默认值并补迁移脚本，为已有安装自动追加。
- `ef9b20f Fix local fake-IP filtering`
  - fake-ip-filter 从 `*.lan` 改为 `+.lan`/`+.local` 并加迁移。
  - MihomoX 默认值已是 `+.lan`/`+.local`。
  - 决策：无需移植。
- `ce1cb5b Guarantee China direct rule and skip needless firewall reload (#41)`
  - 内容比较跳过防火墙重载、锁恢复已在 MihomoX 实现。
  - 决策：无需移植。
- 其余内核 bump ×8、规则数据刷新 ×1、Feed 同步修复、opkg 兼容修复、China bypass
  回归修复不在移植边界或已有独立实现。

本轮从 Clashoo 移植两项行为后移除该参考源。

> **注意**：Clashoo 参考源已于 2026-08-24 移除，以下为历史审计记录。

## 2026-08-12：Clashoo

- 上游：`kenzok8/openwrt-clashoo`
- 旧参考：`95de5e2`
- 已审计至：`53f0766`
- 范围：`95de5e2..53f0766`（40 个提交）

审计结果：

- `b2d5fb2 Make IPv6 usable in fake-ip mode`
  - 确认 Fake-IP 开启 IPv6 时需要显式 IPv6 地址池及对应防火墙处理。
  - 决策：只移植 MihomoX 相关的 IPv6 Fake-IP 默认值与回归测试，不复制 Clashoo 的
    sing-box 归一化、页面或整套防火墙实现。
- `ce1cb5b Guarantee China direct rule and skip needless firewall reload (#41)`
  - 内容未变化时跳过 nft set 刷新适用于 MihomoX 的 China IP 更新脚本。
  - 决策：只移植内容比较和失效锁恢复，不移植 Clashoo 的诊断工具及 China bypass 架构。
- 其余内核版本、规则数据刷新、面板、APK 组件更新、访问探测和 LuCI 变化不在当前
  Clashoo 参考边界，或 MihomoX 已有独立实现；无需移植。

本轮仅按上述两个提交移植相关行为，不合并参考仓库提交或目录。

## 2026-08-05：Nikki

- 上游：`nikkinikki-org/OpenWrt-nikki`
- 旧参考：`34a0367`
- 已审计至：`388f34e`
- 范围：`34a0367..388f34e`

审计结果：

- `388f34e fix(rpcd): use TLS listen address for API requests when configured (#884)`
  - Nikki 修正了启用 TLS API 监听时仍使用普通监听地址的问题。
  - MihomoX 的 `core_api_request()` 已优先选择 `external-controller-tls`，并根据所选
    地址构造控制器 URL，现补充回归测试固定该行为。
  - 决策：等价行为已存在，移植测试与审计记录。

## 2026-07-29：Nikki

- 上游：`nikkinikki-org/OpenWrt-nikki`
- 版本描述：`v1.26.1-9-g34a0367`
- 旧参考：`cce63f8`
- 已审计至：`34a0367`
- 范围：`cce63f8..34a0367`

审计结果：

- `f06b6b4 fix: mojibake when saving a large file`
  - Nikki 对分块写入启用流式 `TextDecoder`。
  - MihomoX 已在 `tools/mihomox.js` 使用等价的 `stream: !finalChunk`，并在
    `tests/test_luci_writefile.js` 覆盖多字节字符跨块场景。
  - 决策：无需移植。
- `34a0367 docs: Update README`
  - Nikki 删除中英文 README 中的服务推荐内容。
  - MihomoX 从未包含该内容。
  - 决策：无需移植。

## 2026-07-29：Clashoo

- 上游：`kenzok8/openwrt-clashoo`
- 版本：`v2026.07.28` / `95de5e2`
- 旧参考：`8040bce`
- 已审计至：`95de5e2`
- 范围：`8040bce..95de5e2`

该范围共 9 个提交：5 次 Alpha 内核版本更新、1 次规则数据刷新，以及分组 LAN
访问控制、订阅更新加固和访问控制布局修复。

审计结果：

- 内核版本更新：Clashoo 固定源码版本，MihomoX 解析 Release 资产并独立校验；无需移植。
- 规则数据刷新：两项目的数据格式和交付链不同；无需移植。
- LAN 访问控制和页面布局：不属于 Clashoo 的内核更新参考范围，MihomoX 继续沿用
  Nikki 架构；无需移植。
- 订阅更新加固：MihomoX 已支持每个订阅独立 `user_agent`；Clashoo 更细的 curl
  错误分类尚未移植，但不属于当前 Clashoo 参考边界。

本轮结论：无需移植源码。

> **注意**：Momo 参考源已于 2026-08-24 移除，以下为历史审计记录。

## 2026-07-29：Momo

- 上游：`nikkinikki-org/OpenWrt-momo`
- 已审计至：`6fb94df`
- 定位：基于 sing-box 的同组织兄弟项目，不是 MihomoX 直接上游。

可按需对照 UCI/procd、firewall4、策略路由、DNS 劫持、访问控制和通用 LuCI/RPC
模式。sing-box JSON、inbound、命令行、mixin 和 API 字段不得直接移植。

本轮只建立参考基线，没有需要移植的变更。
