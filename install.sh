#!/bin/sh

# Mihomo Merlin for KoolShare/Asuswrt-Merlin ARMv7 routers.
# The package deliberately uses its own namespace and never replaces
# /koolshare/bin/clash from an existing plugin.

set -u

ROOT=/koolshare/mihomomerlin
DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
LINUX_VER=$(uname -r 2>/dev/null | awk -F. '{print $1$2}')
ARCH=$(uname -m 2>/dev/null)

log() {
    echo "[Mihomo Merlin] $*"
}

fail() {
    log "$*"
    rm -rf /tmp/mihomomerlin 2>/dev/null
    exit 1
}

if [ ! -d /koolshare ] || [ ! -x /koolshare/bin/httpdb ]; then
    fail "未检测到 KoolShare/梅林软件中心，停止安装。"
fi

case "$ARCH" in
    armv7l|armv7*|armhf)
        ;;
    *)
        fail "此安装包需要 ARMv7 32 位用户空间，当前架构为 $ARCH。"
        ;;
esac

if [ -z "$LINUX_VER" ]; then
    fail "无法读取 Linux 内核版本。"
fi

if [ ! -f "$DIR/bin32/mihomo.gz" ]; then
    fail "缺少 ARMv7 Mihomo 内核文件 bin32/mihomo.gz。"
fi

# Stop only this plugin during an upgrade. The old Merlin Clash plugin is
# intentionally left untouched so the user can roll back safely.
if [ -x /koolshare/scripts/mihomomerlin_config.sh ]; then
    /bin/sh /koolshare/scripts/mihomomerlin_config.sh stop >/dev/null 2>&1
fi

SPACE_AVAIL=$(df /jffs 2>/dev/null | tail -n 1 | awk '{print $4}')
SPACE_NEED=$(du -sk "$DIR" 2>/dev/null | awk '{print $1}')
if [ -n "$SPACE_AVAIL" ] && [ -n "$SPACE_NEED" ]; then
    # Leave a small margin for the software center and router services.
    if [ "$SPACE_AVAIL" -lt $((SPACE_NEED + 2048)) ]; then
        fail "JFFS 空间不足，至少需要约 ${SPACE_NEED}KB，并保留 2MB 系统空间。"
    fi
fi

log "安装到 $ROOT"
mkdir -p "$ROOT" "$ROOT/bin32" "$ROOT/ui" "$ROOT/logs" \
    "$ROOT/providers" "$ROOT/ruleset" "$ROOT/run"

cp -f "$DIR/bin32/mihomo.gz" "$ROOT/bin32/mihomo.gz" || fail "复制 Mihomo 内核失败。"
cp -f "$DIR/version" "$ROOT/version"
cp -f "$DIR/scripts/mihomomerlin_config.sh" "$ROOT/mihomomerlin_config.sh"
cp -f "$DIR/scripts/mihomomerlin_status.sh" "$ROOT/mihomomerlin_status.sh"
cp -f "$DIR/scripts/mihomomerlin_download.sh" "$ROOT/mihomomerlin_download.sh"
cp -rf "$DIR/dashboard/metacubexd/." "$ROOT/ui/"
cp -f "$DIR/webs/Module_mihomomerlin.asp" /koolshare/webs/Module_mihomomerlin.asp
cp -f "$DIR/res/icon-mihomomerlin.png" /koolshare/res/icon-mihomomerlin.png 2>/dev/null || true

chmod 755 "$ROOT/mihomomerlin_config.sh" "$ROOT/mihomomerlin_status.sh" "$ROOT/mihomomerlin_download.sh"
chmod 644 "$ROOT/bin32/mihomo.gz" "$ROOT/version"
find "$ROOT/ui" -type f -exec chmod 644 {} \; 2>/dev/null

cp -f "$DIR/scripts/mihomomerlin_config.sh" /koolshare/scripts/mihomomerlin_config.sh
cp -f "$DIR/scripts/mihomomerlin_status.sh" /koolshare/scripts/mihomomerlin_status.sh
cp -f "$DIR/scripts/mihomomerlin_download.sh" /koolshare/scripts/mihomomerlin_download.sh
chmod 755 /koolshare/scripts/mihomomerlin_*.sh

ln -sf /koolshare/scripts/mihomomerlin_config.sh /koolshare/init.d/S99mihomomerlin.sh
ln -sf /koolshare/scripts/mihomomerlin_config.sh /koolshare/init.d/N99mihomomerlin.sh
ln -sf "$ROOT/logs/plugin.log" /tmp/upload/mihomomerlin.log
ln -sf "$ROOT/logs/core.log" /tmp/upload/mihomomerlin_core.log

dbus set softcenter_module_mihomomerlin_install=1
dbus set softcenter_module_mihomomerlin_version="$(cat "$ROOT/version")"
dbus set softcenter_module_mihomomerlin_title="Mihomo Merlin"
dbus set softcenter_module_mihomomerlin_description="Mihomo 透明代理插件，保留完整 proxy-providers 配置"

[ -n "$(dbus get mihomomerlin_enable 2>/dev/null)" ] || dbus set mihomomerlin_enable=0
[ -n "$(dbus get mihomomerlin_tun 2>/dev/null)" ] || dbus set mihomomerlin_tun=0
[ -n "$(dbus get mihomomerlin_udp 2>/dev/null)" ] || dbus set mihomomerlin_udp=0
[ -n "$(dbus get mihomomerlin_mixed_port 2>/dev/null)" ] || dbus set mihomomerlin_mixed_port=7890
[ -n "$(dbus get mihomomerlin_redir_port 2>/dev/null)" ] || dbus set mihomomerlin_redir_port=7891
[ -n "$(dbus get mihomomerlin_tproxy_port 2>/dev/null)" ] || dbus set mihomomerlin_tproxy_port=7892
[ -n "$(dbus get mihomomerlin_dns_port 2>/dev/null)" ] || dbus set mihomomerlin_dns_port=1053
[ -n "$(dbus get mihomomerlin_api_port 2>/dev/null)" ] || dbus set mihomomerlin_api_port=9090

if [ -z "$(dbus get mihomomerlin_api_secret 2>/dev/null)" ]; then
    secret=$(tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 20)
    [ -n "$secret" ] || secret="mihomo-$(date +%s)"
    dbus set mihomomerlin_api_secret="$secret"
fi

dbus set mihomomerlin_arch="$ARCH"
dbus set mihomomerlin_kernel="$(uname -r 2>/dev/null)"
dbus set mihomomerlin_core_version="mihomo v1.19.35 ARMv7"
dbus set mihomomerlin_state=stopped

touch "$ROOT/logs/plugin.log" "$ROOT/logs/core.log"
/koolshare/scripts/mihomomerlin_status.sh >/dev/null 2>&1

log "安装完成。请在软件中心打开 Mihomo Merlin，先保存订阅地址，再执行更新订阅。"
exit 0
