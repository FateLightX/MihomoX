# MihomoX

MihomoX 是运行在 OpenWrt 上的 Mihomo 透明代理 LuCI 服务。项目以 Nikki 的
UCI、procd、防火墙、路由、配置混入和 LuCI 为功能基础，同时独立交付和更新
Mihomo 内核。

## 主要功能

- 支持 IPv4、IPv6 的 Redirect、TPROXY 和 TUN 透明代理；TUN 可选
  system / gVisor / Mixed / Mips 四种协议栈
- 通过 LuCI 管理配置文件、订阅、混入配置、访问控制、规则、编辑器、面板和日志
- 编译时打包目标架构的 Mihomo 内核，不依赖独立的 `mihomo-meta` 或
  `mihomo-alpha` 软件包
- 编译时下载官方最新 Mihomo Alpha 二进制，验证 SHA256 和 ELF 架构后直接打包
- 运行时内核更新包含可信 SHA256、原子替换及失败回滚
- TPROXY 策略路由兼容 `src_valid_mark=1`（如与 Tailscale 共存），策略路由固定使用 `ip-full`
- 编译时打包 GeoSite、GeoIP、ASN 数据和 Zashboard
- 首次安装时可导入现有 Nikki 配置，但不会修改或启用 Nikki
- API Secret 与本地代理认证密码的出厂默认值均为 `2333`，LuCI 使用掩码输入框，可修改；升级保留已有值
- 订阅更新、路由清理和 China IP 更新均保留失败前的有效运行状态

## 系统要求

- 使用公开安装脚本或 Feed：OpenWrt SNAPSHOT、`x86_64`
- `firewall4`
- 从源码构建：源码/API 兼容下限为 OpenWrt 23.05，支持其 Go 工具链覆盖的目标架构；
  非公开产物目标需自行构建验证

公开安装脚本和 Feed 会在下载前拒绝非 OpenWrt SNAPSHOT 或非 `x86_64` 设备，避免请求
当前发布链未生成的路径。

## 安装

```sh
wget -qO- https://raw.githubusercontent.com/FateLightX/MihomoX/main/install.sh | sh
```

安装脚本同时支持使用 `opkg` 和 `apk` 的 OpenWrt SNAPSHOT x86_64 设备。

## 编译

使用与目标固件匹配的 OpenWrt SDK：

```sh
make defconfig
make package/mihomox/compile V=s
make package/luci-app-mihomox/compile V=s
```

GitHub Actions 只构建 `x86_64-SNAPSHOT`。构建前会执行
`mihomox/scripts/fetch_mihomo.sh`，解析并下载官方最新 Alpha 二进制，验证发布资产 SHA256、
gzip 格式和 ELF 架构后直接打包；不会重新编译 Mihomo Go 源码。内核、规则数据和面板资源会缓存在 OpenWrt
`DL_DIR`。GeoData 使用带提交版本的原始文件 URL 和 Makefile 固定 SHA256；Zashboard
默认跟随最新发布版本，并在构建时解析上游 SHA256。下载或校验失败时构建直接停止。
更新资源时必须同时验证 URL 和摘要。

设备运行时依赖通过 `EXTRA_DEPENDS` / `LUCI_EXTRA_DEPENDS` 写入 APK 元数据，不加入
Action 的源码构建依赖图。安装时仍由 `apk` 或 `opkg` 从对应 OpenWrt 软件源解析依赖。

手动运行 `release-packages` 时不需要填写版本号，也不需要手动改 `PKG_VERSION`。工作流
先执行 `tests/run.sh`，再由 `scripts/release-version.sh` 按**发版当天的 UTC+8 日期**
生成标签作为 GitHub Release 的标签和标题，并上传 `mihomox_x86_64-SNAPSHOT.tar.gz`。

当天首次发版 tag 为 `v2026.10.21`，之后再发依次是 `v2026.10.21.1`、`v2026.10.21.2`；
日期变了又回到纯日期 tag（`v2026.10.22`）。

**忘记改版本号不会出错**：tag 始终取当天日期，提交里残留的旧 `PKG_VERSION` 会被 `sync`
job 覆盖。工作流解析 tag 时会跳过本日期已经发布过的所有 tag，自动落到下一个空闲
revision，把解析出的 `PKG_VERSION` 与 `PKG_RELEASE` 一起写回两个 `Makefile` 后提交推送，
再用该提交构建。因此直接重跑 `release-packages` 永远发布新东西，不会撞 tag、也不会把
新构建追加到上一次 release。Cloudflare 凭据未配置时仅跳过 Feed 部署，不影响 GitHub
Release 成功。

## 使用

LuCI 页面位于 `服务 → MihomoX`：

- `插件配置`：服务、管理面板和内核更新
- `配置文件`：本地配置文件和订阅
- `混入配置`：Mihomo 混入及 DNS 设置
- `代理配置`：透明代理和访问控制
- `编辑器`：配置文件、混入文件和规则提供者文件
- `日志`：插件、内核和调试日志

在 `插件配置 → 内核更新` 中更新内核，或执行：

```sh
/etc/init.d/mihomox update_core
```

自定义内核地址必须同时填写 64 位 SHA256。运行时更新不会通过 `opkg` 或 `apk` 安装、
删除或升级软件包；服务重启失败或更新进程被信号中断时会返回失败并记录对应状态。

若配置了 `GitHub Mirror Prefix`，下载二进制时镜像低于 32 KB/s 持续 15 秒会自动切换直连；
可信 SHA256 始终从 GitHub 直连获取，不信任镜像提供的校验值。

局域网代理默认开启（`allow_lan=1`），混入中的 `Bind Address` 默认为 `*`。即使订阅自带
`bind-address: 127.0.0.1`，也不会把局域网监听覆盖为本机回环；自定义绑定地址会保留。

开启 TPROXY 且系统中有软件（例如默认开启 `NetfilterMode` 的 Tailscale）把
`net.ipv4.conf.all.src_valid_mark` 设为 `1` 时，MihomoX 会自动安装前置的 IPv4 反向路径查表
规则避免局域网流量被内核静默丢弃，并在 `app.log` 中记录提示；不需要手动关闭 Tailscale
或修改全局 sysctl。

订阅只有在下载内容通过 YAML 校验并成功替换文件后，才会更新配额、更新时间和成功状态；
下载、校验或替换失败时保留上一份订阅文件及元数据。

### 中国大陆 IP 绕过列表更新

`代理配置 → 绕过 → 绕过中国大陆 IP` 一个开关同时绕过 IPv4 与 IPv6 中国大陆地址段。
启用 `自动更新中国大陆 IP` 后，MihomoX 从同一份列表同时更新两个 nftables 集合：

- [`cn.list`](https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geoip/cn.list)（MetaCubeX/meta-rules-dat，含 IPv4 与 IPv6 CIDR）

下载失败或内容校验失败时，按以下顺序回退：

1. GitHub Raw
2. `v4.gh-proxy.org`
3. `fastly.jsdelivr.net`

默认每周一 `04:00` 更新。可在同一页面的 `China IP Update Cron` 中填写五段式
cron 表达式自定义时间，也可以手动执行：

```sh
/etc/init.d/mihomox update_china_ip
```

更新只替换运行中的 nftables `china_ip` / `china_ip6` 集合，不重载完整 Mihomo 配置，
不会触发订阅更新或节点测速。内容未变化时跳过 nftables 更新；失效的更新锁会自动恢复。
单个地址列表更新失败时保留对应的旧列表。

## 迁移与保留

首次安装时，MihomoX 可复制现有 Nikki 的配置、配置文件、订阅和混入文件。
导入过程不会修改 Nikki，并会保持 MihomoX 为禁用状态，避免服务和防火墙冲突。

配置文件、订阅、混入文件、规则提供者、内核和内核元数据均已列入 sysupgrade
保留范围。二进制 conffile 在不同 OpenWrt 版本上的包管理行为仍需按目标系统验证。

## 测试

```sh
./tests/run.sh
```

测试覆盖 Shell 语法、架构映射、资源摘要、内核更新及重启失败、订阅原子更新、运行路由
清理、China IP 锁恢复、LuCI 请求流程、文件编辑以及 RPC/ACL 安全检查。

## 设计与上游审计

- [移植与架构设计](PORTING.md)
- [AI/开发者操作约定](AGENTS.md)
- [AI 开发手册](docs/ai-development.md)
- [参考源审计](docs/upstream.md)

Nikki 是主要功能基础。

## 致谢

- [OpenWrt-nikki](https://github.com/nikkinikki-org/OpenWrt-nikki)
- [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo)
