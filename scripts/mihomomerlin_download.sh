#!/bin/sh

PATH=/koolshare/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH
export PATH
set -u

ROOT=/koolshare/mihomomerlin
# Only the service may commit a subscription after validation.
if [ "${1:-}" != "--stage" ]; then
    exec /bin/sh /koolshare/scripts/mihomomerlin_config.sh download
fi
umask 077
RAW="$ROOT/run/subscription.new.yaml"
TMP="/tmp/mihomomerlin-subscription.$$.yaml"
URL=$(dbus get mihomomerlin_sub_url 2>/dev/null)

log() {
    mkdir -p "$ROOT/logs"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$ROOT/logs/plugin.log"
}

cleanup() {
    rm -f "$TMP"
}
trap cleanup EXIT INT TERM

if [ -z "$URL" ]; then
    log "未设置订阅地址。"
    exit 2
fi

rm -f "$TMP"
if curl --version >/dev/null 2>&1; then
    curl --fail --location --silent --show-error \
        --connect-timeout 15 --max-time 180 \
        -A 'clash.meta' "$URL" -o "$TMP" >> "$ROOT/logs/plugin.log" 2>&1
    ret=$?
elif which wget >/dev/null 2>&1; then
    wget -q -O "$TMP" --timeout=15 --user-agent='clash.meta' "$URL" >> "$ROOT/logs/plugin.log" 2>&1
    ret=$?
else
    log "系统中没有 curl 或 wget。"
    exit 3
fi

if [ "$ret" -ne 0 ] || [ ! -s "$TMP" ]; then
    log "订阅下载失败，返回码 $ret。"
    exit 4
fi

# The supplied subscription is a full Mihomo YAML document. A small set of
# structural markers catches HTML error pages and base64-only responses while
# allowing provider-only configurations that intentionally have no proxies:
# section.
if ! grep -qE '^(proxy-providers:|proxies:|mixed-port:|port:|allow-lan:)' "$TMP"; then
    log "下载内容不是 Mihomo/Clash YAML，已拒绝覆盖现有配置。"
    exit 5
fi

mkdir -p "$ROOT"
cp -f "$TMP" "$RAW" || exit 6
chmod 600 "$RAW"
log "订阅下载成功，大小 $(wc -c < "$RAW") 字节。"
exit 0
