# MihomoX AI 开发入口

本文件是后续 AI 或开发者继续开发 MihomoX 时的主操作手册。第一次进入仓库，按下面的顺序读取：

1. `AGENTS.md`：最短操作约定和提交边界。
2. 本文件：代码结构、开发循环、发布流程和验证命令。
3. `PORTING.md`：长期架构边界和参考来源。
4. `docs/upstream.md`：参考仓库同步与逐次审计记录。
5. `README.md`：用户视角的功能和安装说明。

## 1. 开始前必须确认

仓库根目录不是上一层 `App/MihomoX`，而是 Git 根目录：

```sh
cd "$(git rev-parse --show-toplevel)"
```

开始改动前执行：

```sh
git status --short
git branch --show-current
git rev-list --left-right --count HEAD...@{upstream}
```

规则：

- 保留已有未提交修改，不执行破坏性的 `reset`、`checkout` 或 `clean`。
- 不提交、不推送、不改版本标签，除非用户明确要求。
- 不输出密码、Token、私钥或订阅内容。
- 涉及 LuCI 页面或 RPC 时，先读现有实现和测试，不凭字段名猜测。

## 2. 项目形态

MihomoX 是运行在 OpenWrt 上的 Mihomo 透明代理 LuCI 服务：

- 主包：`mihomox`
- LuCI 包：`luci-app-mihomox`
- 源码/API 兼容 OpenWrt 23.05、24.10、25.12 和 SNAPSHOT
- 公开安装脚本和 Feed 只支持 OpenWrt SNAPSHOT x86_64；其他目标需自行构建验证
- 支持 Redirect、TPROXY、TUN，以及 IPv4/IPv6
- 编译期下载官方 Mihomo Alpha 二进制，验证 SHA256、gzip 和 ELF 架构后打包
- 编译期同时准备 GeoSite、GeoIP、ASN 数据和 Zashboard
- 运行时内核更新只替换 `/etc/mihomox/bin/mihomo`，不经过 `opkg`/`apk`
- LuCI 通过 `luci.mihomox` rpcd 方法读写配置、更新订阅、编辑文件

配置和运行链：

```text
/etc/config/mihomox
  -> /etc/init.d/mihomox
  -> /etc/mihomox/ucode/mixin.uc
  -> /var/run/mihomox/config.yaml
  -> /etc/mihomox/bin/mihomo
```

防火墙规则由 `mihomox/files/ucode/hijack.ut` 生成。默认值以
`mihomox/files/mihomox.conf` 为准，不得只改 LuCI 页面默认值。

### 当前上游接续基线（2026-12-28）

以下只是已验证检查点，开始新一轮适配前必须重新查询，不得假定仍是最新：

| 项目 | 已验证版本 | 本地处理 |
| --- | --- | --- |
| Mihomo Alpha | `1014944feda7d78a1fb37bac6ace5e79a443cfb2` | `fetch_mihomo.sh` 构建时动态解析最新 Alpha；配置/API 审计以官方源码为准 |
| Zashboard | `Starfie1d1272/zashboard` `v3.31.1`，`dist.zip` SHA256 `b31c29bea1644295944c58c330a44895058eef9d42e92c19b5f8f01120abcc49` | 默认跟随 `Starfie1d1272/zashboard` 的 `releases/latest/download/dist.zip`，构建时解析并校验发布资产 SHA256 |
| OpenWrt-nikki | `2f47af5`（v1.27.0） | 主要功能基础，审计 UCI/procd/nft/订阅/LuCI 变更 |
| openwrt-clashoo | `3876a82` | 补充审计参考，只挑符合本项目边界的防火墙、路由与下载修复 |
| 包版本 | `2026.12.22`，两个包 release 均为 1 | 发布日期变化时由 release workflow 自动写回；同日再发布时 revision 加一 |

重新查询：

```sh
git ls-remote https://github.com/MetaCubeX/mihomo.git refs/heads/Alpha
curl -fsSL -o /dev/null -w '%{url_effective}\n' \
  https://github.com/Starfie1d1272/zashboard/releases/latest
```

Mihomo 兼容审计优先读取官方源码：

- `config/config.go`：顶层配置、DNS、TLS、默认值和路径限制。
- `adapter/outboundgroup/parser.go`：代理组已移除或禁止的字段。
- `hub/route/server.go`：REST/WS、TLS 和面板服务。
- Zashboard 实际使用的 API 再与 `luci-app-mihomox/htdocs/luci-static/resources/tools/mihomox.js`
  对照，不能只看字段名称。

已适配与长期保持项：

- 顶层 `geodata_loader` 出厂默认值固定为 `standard`（`mihomox.conf`、`migrate.sh`、LuCI
  一致；不要按核心默认改回 `memconservative`）。
- 最终 profile 检查 API TLS 监听、证书、私钥和 ECH 配置组合。
- 检查 `external-ui` 安全路径和 `external-ui-name` 本地相对路径语义。
- 检查 DNS `respect-rules`、`proxy-server-nameserver-policy` 对
  `proxy-server-nameserver` 的依赖。
- Fake-IP `rule` 模式只接受 Mihomo 支持的域名规则，并要求 `fake-ip`/`real-ip` 动作。
- 启动时提示已移除的 `global-client-fingerprint`，以及代理组级
  `routing-mark`、`interface-name`、`dialer-proxy`。
- TUN `stack` 提供 `system`/`gvisor`/`mixed`/`mips`；`mips` 是 Alpha `ab405bad` 新增的
  mipstack 后端，不需要 `with_gvisor` 构建标签。新增或删除内核栈枚举时，同时更新
  `mixin.js` 的 `tun_stack` 选项和 `tests/test_luci_mixin.js` 的栈断言。
- TUN 出厂默认栈跟随上游：Alpha `63bd52ec`/`88dcbf7f` 把核心默认从 `gvisor` 改为 `mips`，
  `mihomox.conf` 的 `tun_stack` 同步改为 `mips`（`tests/test_default_settings.sh` 有断言）。
- TUN `dns-mode` 不再暴露：sing-tun 只在 systemd-resolved（OpenWrt 没有）或
  `auto-redirect` 的 `hijack` 规则里使用它，而 MihomoX 强制关闭 `auto-route`/`auto-redirect`
  并由 `hijack.ut` 自己的 nft 链做 DNS 劫持。UCI 里残留的 `tun_dns_mode` 不再生成配置。
- 中国大陆 IP 绕过只保留 `bypass_china_mainland_ip` 一个开关（同时控制 IPv4/IPv6 两个
  nftables 集合），`bypass_china_mainland_ip6` 与 `china_ip6_url` 由迁移脚本删除，旧值
  通过 `bypass_china_mainland_ip6` 兜底读取。列表来源统一为 MetaCubeX/meta-rules-dat
  `meta/geo/geoip/cn.list`（IPv4/IPv6 混合），`normalise_china_ip_list()` 按地址族拆分并
  校验；`update_china_ip.sh` 只下载一次、按族写 `geoip_cn.nft` / `geoip6_cn.nft`。
- TUN 配置面提供 `congestion-controller`（仅 mips 栈）、`udp-timeout` 和 `icmp-timeout`；
  `endpoint-independent-nat` 虽被旧版本解析过，但当前 sing-tun/mipstack 没有消费点，
  已从 LuCI 和 mixin 生成链移除。升级时保留旧 UCI 字段，但不再写入运行配置。
- 其余 Alpha 选项：`inbound-mptcp` 必须先在生成阶段检查
  `/proc/sys/net/mptcp/enabled` 存在且为 `1`，否则无 `CONFIG_MPTCP` 的内核会让监听启动失败；
  `geosite-matcher`、`dns.listen-routing-mark`、`experimental.dialer-ip4p-convert` 直接映射。
- GeoX 运行期下载地址默认指向 `fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/`
  的 GeoSite、GeoIP(MMDB/DAT) 和 ASN 文件；`mihomox.conf`、升级迁移与 LuCI 的 `o.default`
  保持一致，已有自定义 URL 不被升级覆盖。
- 最终配置合并后、`mihomo -t` 前会移除引用不存在 `rule-provider` 的
  Fake-IP `RULE-SET`/`rule-set` 条目；有效 provider 原样保留。回归测试为
  `tests/test_fakeip_prune.sh`。
- `app.log`/`core.log` 有固定 16 MiB 硬上限，超限原地保留尾部 1 MiB；启动前和每分钟由
  `trim_logs.sh` 检查。该保护独立于用户可配置的 5 分钟日志清理。
- 预检与实际启动必须同环境：`test_profile` 的 `-t` 要与 procd 注入的 7 个环境变量一致，
  否则会出现预检通过、真实启动失败。
- TUN 设备由核心重建（重启/换核/procd respawn）时，绑定在旧设备上的路由会被内核删除；
  `/etc/hotplug.d/net/99-mihomox` 在设备 `add` 且 `routing.state` 存在时补回默认路由；
  不要用 `started.flag` 判断，它会在路由安装前就写入。
- 订阅请求头存放在匿名 `subscription_header` section，通过 `subscription` 选项关联；
  curl 用 `-H @file` 读取 `$TEMP_DIR` 下的 600 权限文件，不要改成命令行 `-H` 拼接。
- crontab 变更后不重启 cron 服务：busybox crond 自身会重扫，且 `reload_service()` 每次都跑
  该分支；`tests/test_default_settings.sh` 断言脚本内不出现 `/etc/init.d/cron`。

2026-09-21 轮次（`fbb6742..5019cc09`，1 个提交，仅 anytls 竞态修复）无需适配，
配置面、REST API、CLI 输出与面板资产解析均无变化。

对应本地实现和回归入口：

- LuCI 输入校验：`luci-app-mihomox/htdocs/luci-static/resources/view/mihomox/mixin.js`。
- 最终 profile 启动前检查：`mihomox/files/mihomox.init`。
- 默认值：`mihomox/files/mihomox.conf`。
- 回归测试：`tests/test_luci_validators.js`、`tests/test_luci_mixin.js`、
  `tests/test_backend_regressions.sh`、`tests/test_default_settings.sh`。

`dns.listen-routing-mark` 已作为 `dns_listen_routing_mark` 暴露并直接映射；
`external-controller-routing-mark` 仍未暴露。后续新增或移除 UCI/LuCI 字段时，必须同时修改
`mihomox.conf`、`migrate.sh`（补缺）、`mixin.uc`、LuCI、四份 PO/POT 与测试。

Alpha `fbb6742` / `5019cc09` 审计后有意未实现的项，不要为它们添加 UCI/LuCI 字段：

- `tun.processors-per-channel`：上游源码注释标注为 "Non-public option; do not include it
  in the document"，默认值 1 已由核心内部生效，写不写都一样，不要暴露。
- `easytier` outbound 与 ZeroTier `identity-secret`：属节点级能力，节点列表由订阅提供，
  不在页面做静态枚举。用户需要时经 `mixin.yaml` 的 `mihomox-proxies` 自行声明。
- EasyTier 的 `et://` / `easytier://` DNS 名称服务器：同上，属节点级配置。

`mihomox/Makefile` 中空的 `ZASHBOARD_SHA256` 是有意设计：默认 latest URL 会由
`fetch_zashboard.sh` 解析重定向后的发布标签和 GitHub 资产 SHA256；自定义 URL 没有可信
发布元数据，必须传入 64 位 SHA256。不要把空值直接替换为某一版本摘要，否则会重新固定
Zashboard 版本。

## 3. 目录职责

| 路径 | 职责 |
| --- | --- |
| `mihomox/Makefile` | 主包版本、依赖、编译期资源和安装 |
| `mihomox/files/mihomox.conf` | 新安装的 UCI 默认配置 |
| `mihomox/files/mihomox.init` | procd 服务入口、凭据初始化、防火墙和订阅 |
| `mihomox/files/ucode/` | Mihomo 配置生成和 nftables 模板 |
| `mihomox/files/scripts/` | 设备端更新、调试、防火墙脚本 |
| `mihomox/scripts/` | 编译期下载脚本 |
| `luci-app-mihomox/htdocs/` | LuCI 页面和前端工具 |
| `luci-app-mihomox/root/` | 菜单、ACL 和 rpcd ucode 后端 |
| `luci-app-mihomox/po/` | POT、简中、繁中翻译 |
| `tests/` | Shell、Node、LuCI、安全和发布回归测试 |

## 4. 开发循环

```text
读实现和测试
  -> 按现有模式改代码
  -> 更新对应测试和文档
  -> 本地验证
  -> 按用户要求提交/推送
```

每次修改至少检查：

```sh
git diff --check
./tests/run.sh
```

改动范围对应的额外检查：

```sh
# LuCI JS
node --check path/to/file.js

# 翻译
msgfmt --check -o /dev/null luci-app-mihomox/po/zh_Hans/mihomox.po

# OpenWrt 包编译（需要 SDK）
make package/mihomox/compile V=s
make package/luci-app-mihomox/compile V=s
```

临时下载、解包和人工核验使用系统临时目录，或使用已忽略的 `.codex-verification/`；完成后
清理。不要删除 `tests/` 下的正式回归测试，也不要把下载产物、面板静态文件或测试缓存提交。

## 5. 常见修改类型

### 修改默认配置

同时检查并更新：

- `mihomox/files/mihomox.conf`
- LuCI 页面对应的 `o.default`
- `tests/test_default_settings.sh`
- 如涉及迁移，检查 `mihomox/files/uci-defaults/migrate.sh`

升级不得覆盖已有 UCI 选择；迁移脚本只补齐缺失字段。

### 新增或修改 LuCI RPC

同步更新：

- 前端 RPC 声明：`luci-app-mihomox/htdocs/luci-static/resources/tools/mihomox.js`
- rpcd 后端：`luci-app-mihomox/root/usr/share/rpcd/ucode/luci.mihomox`
- ACL：`luci-app-mihomox/root/usr/share/rpcd/acl.d/luci-app-mihomox.json`
- 回归测试：`tests/test_luci_*.js`
- 用户可见字符串和翻译

安全约束：

- 外部命令参数必须用 `shell_quote()`。
- 布尔值和数字可能以字符串传入，兼容处理。
- 长任务必须有设备端和浏览器端超时，页面不能永久加载。
- 文件写入只允许明确路径，禁止 `..`，单文件上限 16 MiB。
- ACL 只开放页面实际需要的方法和文件范围。

### 修改编译期资源

`mihomox/Makefile` 的 `Build/Prepare` 依次执行：

1. `fetch_mihomo.sh`
2. `fetch_geodata.sh`
3. `fetch_zashboard.sh`

修改资源下载、校验或缓存逻辑时，必须同步：

- `mihomox/Makefile`
- 对应 `mihomox/scripts/fetch_*.sh`
- `tests/test_fetch_*.sh`

内核必须做 SHA256、gzip 和 ELF 架构校验。GeoData 默认 URL 固定到上游提交，Zashboard
默认 URL 跟随最新发布版本，构建时解析并校验 SHA256；不得把“无校验下载”作为默认
发布状态。

Zashboard 最低验证要求：

```sh
verify_root="$(mktemp -d /tmp/mihomox-zashboard.XXXXXX)"
./mihomox/scripts/fetch_zashboard.sh \
  --dl-dir "$verify_root/dl" \
  --output-dir "$verify_root/output"
test -s "$verify_root/output/index.html"
cat "$verify_root/output/.version"
```

默认 latest URL 必须能解析上游 SHA256；固定或自定义 URL 必须显式提供 SHA256。下载成功
但摘要、ZIP 结构或 `index.html` 不符合预期时仍视为失败。

### 修改版本和发布

版本规则：

- 版本号由**发版时的 UTC+8 日期**自动决定，例如 `2026.10.21`。不要依赖手工维护
  `PKG_VERSION`：即使它陈旧，tag 也始终取当天日期。
- `mihomox/Makefile` 和 `luci-app-mihomox/Makefile` 的两个 `PKG_VERSION` 必须相等，
  两个 `PKG_RELEASE` 也必须相等，否则脚本拒绝生成 tag。
- 同一天需要再次发布时，日期不变，序号自动递增。
- `release-packages` 不需要手动改任何版本号：解析阶段按当天日期 + 跳过已占用 tag 算出
  tag，`sync` job 把算出的 `PKG_VERSION` 与 `PKG_RELEASE` 一起写回两个 `Makefile`、
  提交推送，最后用该提交构建。
- Release tag 由 `scripts/release-version.sh` 生成，规则是“UTC+8 日期 + 递增序号”：

  | 发版日期（UTC+8） | 已占用 tag | 本次 tag | 写回的 `PKG_RELEASE` |
  | --- | --- | --- | --- |
  | `2026.10.21` | 无 | `v2026.10.21` | 1 |
  | `2026.10.21` | `v2026.10.21` | `v2026.10.21.1` | 2 |
  | `2026.10.21` | `v2026.10.21`、`v2026.10.21.1` | `v2026.10.21.2` | 3 |
  | `2026.10.22` | 无 | `v2026.10.22` | 1 |

  序号来自 `--check-remote` 的滚动解析，不再从 `PKG_RELEASE` 反推。
- 脚本选项：`--date YYYY.M.D` 覆盖日期（供测试使用）、`--check-remote` 查询 origin 并
  滚动到第一个空闲 tag、`--emit` 输出 `release_version=` / `pkg_version=` /
  `pkg_release=` 三行供 `$GITHUB_OUTPUT` 使用、`--set-pkg-version V` 与
  `--set-pkg-release N` 分别写回两个 `Makefile`。
- 因为版本号自动跟随日期，**忘记手动改 `PKG_VERSION` 不会再产出错误日期的 release**；
  提交里残留的旧版本号会被 `sync` job 覆盖。
- `release-packages` 的阶段顺序是 `validate`（测试 + 只读解析）→ `sync`（写回
  `PKG_VERSION`/`PKG_RELEASE` 并推送）→ `release`（按 `sync` 产出的提交构建并发布）→
  `feed`。

发布前必须运行 `./tests/run.sh`。`release-packages` 的 `validate` job 已内置测试；不要绕过。

### 修改安装或 Feed 脚本

`install.sh`、`feed.sh` 使用 `set -eu`，包管理器、下载或解析失败必须退出，不能继续打印 `success`。可选查询（如不存在某种语言包）必须显式容错。

## 6. GitHub Actions

### `release-packages`

- 手动触发；重复运行会发布下一个 revision，不需要手动改版本号。
- `validate` 运行测试，并解析出本次要用的 tag 与对应 `PKG_RELEASE`（只读）。
- `sync` 把 `PKG_RELEASE` 写回两个 `Makefile` 并提交推送。
- `release` 按 `sync` 的提交构建、签名索引、压缩、上传 GitHub Release 和 artifact。
- `feed` 在配置 Cloudflare 凭据时部署 Pages；未配置时跳过，不影响 Release。

MihomoX 的 Actions 引用已固定到 commit SHA；新增引用也应固定版本并加注释。

## 7. 运行时内核更新

入口：

- LuCI：`luci.mihomox.update_core`
- 命令行：`/etc/init.d/mihomox update_core`

统一执行 `/etc/mihomox/scripts/update_core.sh`。LuCI 使用 `nohup` 启动，最多等待 5 秒
确认脚本已初始化，不能仅凭后台 shell 返回零判定启动成功：

1. 建立带 PID 的互斥锁并清理失效锁。
2. 解析通道、架构、镜像或自定义 URL。
3. 下载并校验 SHA256、压缩格式、ELF 架构和可执行版本。
4. 原子替换内核和元数据，先备份。
5. 替换或安装后校验失败时回滚。
6. 只在更新前实际运行时重启；重启后有限次数确认服务运行，失败返回非零、写
   `restart_failed` 并保留旧内核和版本信息备份。
7. HUP、INT、TERM 中断写失败状态，避免状态永久停在 `running`。
8. 写状态文件并清理临时文件和锁。

自定义 URL 必须为 HTTP(S)，且必须提供 64 位 SHA256。

## 8. 安全与兼容约束

- OpenWrt 23.05 是源码/API 兼容下限。
- 公开产物只覆盖 OpenWrt SNAPSHOT x86_64；新增发布目标必须先进入 CI 构建和发布路径。
- rpcd ucode 外部命令参数逐项引用。
- RPC 文件写入只允许明确路径，禁止目录穿越，单文件上限 16 MiB。
- 分块文本必须使用流式 `TextDecoder`，避免 UTF-8 跨块损坏。
- 调试输出必须脱敏：secret、password、token、订阅 URL、代理服务器等。
- 不暴露用户凭据、订阅内容或 Actions secret。
- 官方 Mihomo/Zashboard 是配置、API 和面板资产权威源；Nikki 是唯一功能参考仓库，只能按
  `PORTING.md` 的边界参考，不得整目录覆盖。

## 9. 已知边界和后续优化

当前边界：

- 本地回归测试不替代 OpenWrt SDK 交叉编译和真机 rpcd/LuCI/网络验证。
- 公开发布矩阵目前只有 OpenWrt SNAPSHOT x86_64；不要仅修改安装声明来扩展目标。
- 公开目标使用 `x86_64-SNAPSHOT` SDK 容器（`VERSION_PATH=snapshots`，trunk 最新）；
  不要改回 `x86_64-openwrt-25.12`，那个容器指向 `releases/25.12-SNAPSHOT`，是 25.12
  维护分支的每日快照而不是 trunk。设备侧 `DISTRIB_RELEASE` 为 `SNAPSHOT`。
- GeoData URL 固定到上游提交；Zashboard 默认跟随最新发布 URL，构建时解析并校验 SHA256。
  更新上游资源时必须运行对应下载测试。
- 当前兼容审计基线和有意未实现字段记录在本文“当前上游接续基线”；新一轮审计完成后同时
  更新该节和 `docs/upstream.md`，避免后续 AI 重复猜测。
- reload 先生成并校验候选配置，通过后才替换运行配置并清理旧规则；失败保留现有服务。
- 运行路由参数保存在 `/var/run/mihomox/routing.state`；reload/stop 必须用旧运行参数精确
  删除 MihomoX 创建的规则和路由，禁止恢复为整表 flush。
- Core API HTTPS 默认校验证书；只有最终配置明确提供本地证书和私钥时才允许自签场景。
- 网络代理探测从最终 profile 按 `mixed-port`、`port`、`socks-port` 顺序选择端口，并同时
  使用最终 profile 的认证信息。


## 10. 提交和推送

只有用户明确要求时执行：

```sh
git status --short
git branch --show-current
git rev-list --left-right --count HEAD...@{upstream}
git diff --check
./tests/run.sh

git add <本次相关文件>
git commit -m "docs: add AI development guide"
git push origin main
```

推送后确认：

```sh
git status --short
git rev-list --left-right --count HEAD...@{upstream}
```

预期是工作区干净，`HEAD...@{upstream}` 为 `0 0`。
