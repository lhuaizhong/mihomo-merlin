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

for script in "$DIR"/scripts/*.sh; do
    sh -n "$script" || fail "管理脚本语法检查失败。"
done

install_payload() {
    if [ -s "$DIR/core.md5" ]; then
        [ -x "$ROOT/bin32/mihomo" ] && [ -s "$ROOT/ui/index.html" ] &&
            [ "$(cat "$ROOT/bin32/core.md5")" = "$(cat "$DIR/core.md5")" ] ||
            fail "需要相同版本的已安装内核和面板，请使用完整包。"
        return 0
    fi
    if [ ! -f "$DIR/bin32/mihomo.gz" ]; then
        fail "缺少 ARMv7 Mihomo 内核文件 bin32/mihomo.gz。"
    fi

    SPACE_AVAIL=$(df /jffs 2>/dev/null | tail -n 1 | awk '{print $4}')
    SPACE_NEED=0
    if [ ! -x "$ROOT/bin32/mihomo" ] || [ "$(cat "$ROOT/bin32/core.md5" 2>/dev/null)" != "$(md5sum "$DIR/bin32/mihomo.gz" | awk '{print $1}')" ]; then
        SPACE_NEED=54849
        if [ -f "$ROOT/bin32/mihomo.new" ]; then
            partial=$(du -k "$ROOT/bin32/mihomo.new" | awk '{print $1}')
            SPACE_NEED=$((SPACE_NEED - partial))
        fi
    fi
    for db in GeoSite.dat GeoIP.dat Country.mmdb; do
        if [ ! -s "$ROOT/$db" ]; then
            [ -s "$DIR/geodata/$db" ] || fail "请用包含规则库的完整安装包。"
            db_size=$(du -k "$DIR/geodata/$db" | awk '{print $1}')
            SPACE_NEED=$((SPACE_NEED + db_size))
        fi
    done
    [ -d "$ROOT/ui" ] || SPACE_NEED=$((SPACE_NEED + 3500))
    if [ -n "$SPACE_AVAIL" ] && [ -n "$SPACE_NEED" ]; then
        # Leave a small margin for the software center and router services.
        if [ "$SPACE_AVAIL" -lt $((SPACE_NEED + 2048)) ]; then
            fail "JFFS 空间不足，至少需要约 ${SPACE_NEED}KB，并保留 2MB 系统空间。"
        fi
    fi

    if [ -s "$ROOT/run/mihomo.pid" ] && [ -x /koolshare/scripts/mihomomerlin_config.sh ] &&
       [ "$(cat "$ROOT/bin32/core.md5" 2>/dev/null)" != "$(md5sum "$DIR/bin32/mihomo.gz" | awk '{print $1}')" ]; then
        /bin/sh /koolshare/scripts/mihomomerlin_config.sh stop || fail "停止旧版本失败。"
    fi
    log "安装到 $ROOT"
    mkdir -p "$ROOT" "$ROOT/bin32" "$ROOT/ui" "$ROOT/logs" \
        "$ROOT/providers" "$ROOT/ruleset" "$ROOT/run"

    checksum=$(md5sum "$DIR/bin32/mihomo.gz" | awk '{print $1}')
    if [ ! -x "$ROOT/bin32/mihomo" ] || [ "$(cat "$ROOT/bin32/core.md5" 2>/dev/null)" != "$checksum" ]; then
        rm -f /tmp/mihomomerlin-core
        if ! gzip -dc "$DIR/bin32/mihomo.gz" > "$ROOT/bin32/mihomo.new"; then
            rm -f "$ROOT/bin32/mihomo.new"
            fail "解压内核失败。"
        fi
        chmod 755 "$ROOT/bin32/mihomo.new" && [ "$(wc -c < "$ROOT/bin32/mihomo.new")" -eq 56164478 ] && mv -f "$ROOT/bin32/mihomo.new" "$ROOT/bin32/mihomo" || fail "内核验证失败。"
        echo "$checksum" > "$ROOT/bin32/core.md5"
    fi
    rm -f "$ROOT/bin32/mihomo.gz" /tmp/mihomomerlin-core
    for db in GeoSite.dat GeoIP.dat Country.mmdb; do
        if [ ! -s "$ROOT/$db" ]; then
            cp -f "$DIR/geodata/$db" "$ROOT/$db.new" && mv -f "$ROOT/$db.new" "$ROOT/$db" || fail "安装 $db 失败。"
        fi
    done
    cp -rf "$DIR/dashboard/metacubexd/." "$ROOT/ui/" || fail "复制面板失败。"
    find "$ROOT/ui" -type f -exec chmod 644 {} \; 2>/dev/null
}

install_payload
set -e
cp -f "$DIR/version" "$ROOT/version"
cp -f "$DIR/scripts/mihomomerlin_config.sh" "$ROOT/mihomomerlin_config.sh"
cp -f "$DIR/scripts/mihomomerlin_status.sh" "$ROOT/mihomomerlin_status.sh"
cp -f "$DIR/scripts/mihomomerlin_download.sh" "$ROOT/mihomomerlin_download.sh"
cp -f "$DIR/webs/Module_mihomomerlin.asp" /koolshare/webs/Module_mihomomerlin.asp || fail "复制管理页失败。"
cp -f "$DIR/res/icon-mihomomerlin.png" /koolshare/res/icon-mihomomerlin.png 2>/dev/null || true

chmod 755 "$ROOT/mihomomerlin_config.sh" "$ROOT/mihomomerlin_status.sh" "$ROOT/mihomomerlin_download.sh"
chmod 644 "$ROOT/bin32/core.md5" "$ROOT/version"

cp -f "$DIR/scripts/mihomomerlin_config.sh" /koolshare/scripts/mihomomerlin_config.sh
cp -f "$DIR/scripts/mihomomerlin_status.sh" /koolshare/scripts/mihomomerlin_status.sh
cp -f "$DIR/scripts/mihomomerlin_download.sh" /koolshare/scripts/mihomomerlin_download.sh
cp -f "$DIR/uninstall.sh" /koolshare/scripts/mihomomerlin_uninstall.sh || fail "复制卸载脚本失败。"
chmod 755 /koolshare/scripts/mihomomerlin_*.sh

ln -sf /koolshare/scripts/mihomomerlin_config.sh /koolshare/init.d/S99mihomomerlin.sh
ln -sf /koolshare/scripts/mihomomerlin_config.sh /koolshare/init.d/N99mihomomerlin.sh
ln -sf "$ROOT/logs/plugin.log" /tmp/upload/mihomomerlin.log
ln -sf "$ROOT/logs/core.log" /tmp/upload/mihomomerlin_core.log

set +e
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
