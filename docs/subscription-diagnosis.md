# 订阅诊断记录

对用户提供的 `Beta` 文件做了只读检查，文件是 YAML，包含：

- `proxy-providers`：`avps`、`sntp`、`z`
- `mixed-port: 7890`
- `external-controller: 127.0.0.1:9090`
- `tun`、`dns`、`rule-providers`
- 香港、台湾、日本、美国、新加坡等地区分组
- 两个显式香港节点

旧插件的预处理逻辑先把 `mixed-port` 改成 `port`，然后定位 `proxies:`。当 `proxies:` 行号大于端口行号时，它执行 `tail +$proxies_line`，从 `proxies:` 截断到文件末尾。`proxy-providers` 因此被删除，地区分组引用的 provider 也失效，只剩文件内显式写出的香港节点。

新插件把下载内容保存为 `config.raw.yaml`，从完整文件生成 `config.yaml`，不会删除 `proxy-providers` 或 `rule-providers`。
