# Mihomo Merlin

这是一个按 KoolShare/梅林软件中心插件格式制作的 RAX50 ARMv7 插件。它使用官方 Mihomo ARMv7 内核，保留完整 Mihomo YAML，并提供订阅更新、配置校验、启动停止、iptables 透明代理和 MetaCubeXD 面板。

## 为什么旧插件只有香港节点

你提供的 `Beta` 文件是完整的 Mihomo 配置。它包含 `proxy-providers`、地区分组和规则提供者，文件中另外写了两个香港节点。

旧插件的 `scripts/clash_yaml_upload_sub.sh` 会从 `proxies:` 行开始截断上传文件。这样会丢失前面的 provider、端口、DNS、TUN 和完整分组，剩下的内容正好只包含那两个香港节点，所以面板看不到美国、日本等 provider 节点。

本插件不会做这种截断。它只在启动前按开关移除顶层 `tun` 段，并重写本插件管理的监听端口和控制器地址。

## 安装

1. 先关闭旧的 Merlin Clash 插件，避免两个透明代理同时改写 iptables 和 DNS。
2. 在软件中心使用离线安装上传 `mihomo-merlin.tar.gz`。
3. 打开软件中心的 Mihomo Merlin 页面，粘贴完整订阅地址并保存。
4. 点击“更新订阅”，确认配置校验通过。
5. 点击“重启并应用配置”，等待 provider 首次下载。
6. 打开 Mihomo 面板查看 Proxies 页面。

插件不会删除 `/koolshare/merlinclash` 或 `/koolshare/bin/clash`，便于回滚。确认新插件正常后，再决定是否卸载旧插件。

## 默认行为

- RAX50 使用 ARMv7 32 位用户空间。Mihomo 压缩内核安装在 `/koolshare/mihomomerlin/bin32/mihomo.gz`，首次启动时展开到 `/tmp`，避免在闪存中保存 56MB 未压缩文件。
- 首次启动需要 `/tmp` 约 56MB 可用空间来展开内核，RAX50 的内存通常可以满足这一需求。
- 安装包约 22MB，安装后约占用 25MB。若软件中心提示 JFFS 空间不足，请先卸载旧插件释放空间，或把软件中心 JFFS 扩展到 USB 存储后再安装。
- 默认关闭订阅中的 TUN，使用 TCP REDIRECT 和 DNS 劫持。RAX50 的内核为 4.1 系列，先用此模式更稳妥。
- UDP TPROXY 默认关闭。启用前请确认固件加载了 `nf_tproxy_core` 和 `xt_TPROXY`。
- 控制器默认端口为 9090，API 密钥在页面上显示。控制器绑定所有地址，但插件只向 LAN 接口加入放行规则。
- provider 和 rule-provider 的相对路径都位于 `/koolshare/mihomomerlin` 下。

## 构建

工作区已经放入官方 `mihomo-linux-armv7-v1.19.35.gz`。在 Windows PowerShell 执行：

```powershell
Set-Location D:\work\codex
.\build-mihomo-merlin.ps1
```

生成文件为 `D:\work\codex\mihomo-merlin.tar.gz`。

如果要更新内核，把新的 ARMv7 gzip 文件替换为 `bin32/mihomo.gz`，并同步修改 `version`。RAX50 的实际架构仍应以路由器上 `uname -m` 的输出为准。

## 已知限制

- 软件中心和固件接口由 KoolShare/梅林提供。不同改版固件的 `dbus`、`httpdb` 或 iptables 选项可能有差异。
- 配置中的 provider URL 必须能从路由器访问。provider 节点通常会在 Mihomo 启动后几秒到几十秒才出现。
- 不建议同时启用旧 Merlin Clash、fancyss 或其他透明代理插件。
- TUN 和 UDP TPROXY 需要固件内核能力，插件只提供开关，无法替代内核模块。
