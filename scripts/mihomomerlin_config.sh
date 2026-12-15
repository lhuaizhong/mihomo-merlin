#!/bin/sh

# Main service script. It is usable from the software-center API as well as
# from the S/N init.d symlinks created by install.sh.

set -u

ROOT=/koolshare/mihomomerlin
BIN_GZ="$ROOT/bin32/mihomo.gz"
BIN="$ROOT/run/mihomo"
CONFIG="$ROOT/config.yaml"
RAW="$ROOT/config.raw.yaml"
PIDFILE="$ROOT/run/mihomo.pid"
PLUGIN_LOG="$ROOT/logs/plugin.log"
CORE_LOG="$ROOT/logs/core.log"
LAN_IF=$(nvram get lan_ifname 2>/dev/null)
[ -n "$LAN_IF" ] || LAN_IF=br0

mkdir -p "$ROOT/run" "$ROOT/logs" "$ROOT/providers" "$ROOT/ruleset"
touch "$PLUGIN_LOG" "$CORE_LOG"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$PLUGIN_LOG"
}

get_number() {
    value=$(dbus get "$1" 2>/dev/null)
    case "$value" in
        ''|*[!0-9]*) echo "$2" ;;
        *) echo "$value" ;;
    esac
}

MIXED_PORT=$(get_number mihomomerlin_mixed_port 7890)
REDIR_PORT=$(get_number mihomomerlin_redir_port 7891)
TPROXY_PORT=$(get_number mihomomerlin_tproxy_port 7892)
DNS_PORT=$(get_number mihomomerlin_dns_port 1053)
API_PORT=$(get_number mihomomerlin_api_port 9090)
APPLIED_DNS_PORT=$(get_number mihomomerlin_applied_dns_port "$DNS_PORT")
APPLIED_API_PORT=$(get_number mihomomerlin_applied_api_port "$API_PORT")
API_SECRET=$(dbus get mihomomerlin_api_secret 2>/dev/null)

ensure_secret() {
    if [ -z "$API_SECRET" ]; then
        API_SECRET=$(tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 20)
        [ -n "$API_SECRET" ] || API_SECRET="mihomo-$(date +%s)"
        dbus set mihomomerlin_api_secret="$API_SECRET"
    fi
}

remove_tun_block() {
    in_tun=0
    awk '
        /^tun:[[:space:]]*$/ { in_tun=1; next }
        in_tun && /^[^[:space:]#]/ { in_tun=0 }
        !in_tun { print }
    ' "$1"
}

normalize_config() {
    source_file="$1"
    temp1="/tmp/mihomomerlin-config.$$.1"
    temp2="/tmp/mihomomerlin-config.$$.2"
    ensure_secret

    if [ "$(dbus get mihomomerlin_tun 2>/dev/null)" = "1" ]; then
        cp -f "$source_file" "$temp1"
    else
        remove_tun_block "$source_file" > "$temp1"
    fi

    # Keep the entire YAML document intact. In particular, do not cut at the
    # proxies: key. That older behavior is what lost proxy-providers here.
    awk -v mixed="$MIXED_PORT" -v redir="$REDIR_PORT" \
        -v tproxy="$TPROXY_PORT" -v api="$API_PORT" \
        -v secret="$API_SECRET" -v udp="$(dbus get mihomomerlin_udp 2>/dev/null)" '
        /^mixed-port:/          { print "mixed-port: " mixed; have_mixed=1; next }
        /^port:/                { print; have_port=1; next }
        /^redir-port:/          { print "redir-port: " redir; have_redir=1; next }
        /^tproxy-port:/         { if (udp == "1") print "tproxy-port: " tproxy; have_tproxy=1; next }
        /^external-controller:/ { print "external-controller: 0.0.0.0:" api; have_controller=1; next }
        /^external-ui-url:/     { next }
        /^external-ui:/         { print "external-ui: ui"; have_ui=1; next }
        /^secret:/              { print "secret: \"" secret "\""; have_secret=1; next }
        { print }
        END {
            if (!have_mixed && !have_port) print "mixed-port: " mixed
            if (!have_redir) print "redir-port: " redir
            if (udp == "1" && !have_tproxy) print "tproxy-port: " tproxy
            if (!have_controller) print "external-controller: 0.0.0.0:" api
            if (!have_ui) print "external-ui: ui"
            if (!have_secret) print "secret: \"" secret "\""
        }
    ' "$temp1" > "$temp2"

    # Keep the DNS listener aligned with the port intercepted by this plugin.
    # The subscription may already contain a DNS section with another port.
    temp3="/tmp/mihomomerlin-config.$$.3"
    awk -v dnsport="$DNS_PORT" '
        function emit_dns_listen() {
            if (in_dns && !have_dns_listen) print "  listen: 0.0.0.0:" dnsport
        }
        /^dns:[[:space:]]*$/ {
            if (in_dns) emit_dns_listen()
            in_dns=1
            have_dns_listen=0
            print
            next
        }
        {
            if (in_dns && $0 !~ /^[[:space:]]/ && $0 !~ /^[[:space:]]*$/) {
                emit_dns_listen()
                in_dns=0
            }
            if (in_dns && $0 ~ /^[[:space:]]+listen:[[:space:]]*/) {
                print "  listen: 0.0.0.0:" dnsport
                have_dns_listen=1
                next
            }
            print
        }
        END { if (in_dns) emit_dns_listen() }
    ' "$temp2" > "$temp3"
    mv -f "$temp3" "$temp2"

    if ! grep -q '^dns:' "$temp2"; then
        cat >> "$temp2" <<EOF
dns:
  enable: true
  enhanced-mode: redir-host
  listen: 0.0.0.0:$DNS_PORT
  nameserver: [223.5.5.5, 119.29.29.29]
EOF
    fi

    if [ -f "$CONFIG" ]; then
        cp -f "$CONFIG" "$CONFIG.bak"
    fi
    mv -f "$temp2" "$CONFIG"
    chmod 600 "$CONFIG"
    rm -f "$temp1"
    dbus set mihomomerlin_config_mtime="$(date '+%Y-%m-%d %H:%M:%S')"
}

prepare_config() {
    if [ ! -s "$RAW" ] && [ ! -s "$CONFIG" ]; then
        log "没有配置文件，请先设置订阅地址并点击更新订阅。"
        return 1
    fi
    if [ -s "$RAW" ]; then
        normalize_config "$RAW"
    else
        normalize_config "$CONFIG"
    fi
    return 0
}

extract_core() {
    if [ -x "$BIN" ]; then
        return 0
    fi
    if [ ! -s "$BIN_GZ" ]; then
        log "缺少 Mihomo ARMv7 压缩内核。"
        return 1
    fi
    temp_bin="/tmp/mihomomerlin-core.$$"
    rm -f "$temp_bin"
    if command -v gzip >/dev/null 2>&1; then
        gzip -dc "$BIN_GZ" > "$temp_bin" 2>> "$PLUGIN_LOG"
    elif command -v zcat >/dev/null 2>&1; then
        zcat "$BIN_GZ" > "$temp_bin" 2>> "$PLUGIN_LOG"
    elif command -v busybox >/dev/null 2>&1; then
        busybox gzip -dc "$BIN_GZ" > "$temp_bin" 2>> "$PLUGIN_LOG"
    else
        log "系统中没有 gzip/zcat，无法展开 Mihomo 内核。"
        return 1
    fi
    if [ ! -s "$temp_bin" ]; then
        log "展开 Mihomo 内核失败。"
        rm -f "$temp_bin"
        return 1
    fi
    chmod 755 "$temp_bin"
    mv -f "$temp_bin" "$BIN"
    return 0
}

delete_rule() {
    table="$1"
    shift
    "$table" "$@" >/dev/null 2>&1
}

remove_firewall() {
    # Delete all variants that this plugin may have installed. Repeating the
    # delete is harmless on BusyBox iptables and handles a changed LAN IF.
    for iface in "$LAN_IF" br0 br1 br2; do
        [ -n "$iface" ] || continue
        iptables -t nat -D PREROUTING -i "$iface" -p tcp -j MIHOMOMERLIN 2>/dev/null
        for dns_port in "$DNS_PORT" "$APPLIED_DNS_PORT"; do
            iptables -t nat -D PREROUTING -i "$iface" -p udp --dport 53 -j REDIRECT --to-ports "$dns_port" 2>/dev/null
            iptables -t nat -D PREROUTING -i "$iface" -p tcp --dport 53 -j REDIRECT --to-ports "$dns_port" 2>/dev/null
        done
        iptables -t mangle -D PREROUTING -i "$iface" -p udp -j MIHOMOMERLIN_UDP 2>/dev/null
        for api_port in "$API_PORT" "$APPLIED_API_PORT"; do
            iptables -t filter -D INPUT -i "$iface" -p tcp --dport "$api_port" -j ACCEPT 2>/dev/null
        done
    done
    iptables -t nat -F MIHOMOMERLIN 2>/dev/null
    iptables -t nat -X MIHOMOMERLIN 2>/dev/null
    iptables -t mangle -F MIHOMOMERLIN_UDP 2>/dev/null
    iptables -t mangle -X MIHOMOMERLIN_UDP 2>/dev/null
    ip rule del fwmark 1 table 100 2>/dev/null
    ip route flush table 100 2>/dev/null
}

add_controller_rule() {
    iptables -t filter -I INPUT -i "$LAN_IF" -p tcp --dport "$API_PORT" -j ACCEPT 2>/dev/null
}

add_firewall() {
    remove_firewall

    iptables -t nat -N MIHOMOMERLIN 2>/dev/null
    iptables -t nat -F MIHOMOMERLIN 2>/dev/null
    # Keep router/LAN/multicast destinations direct. This prevents the
    # transparent rule from looping traffic addressed to the router itself.
    for net in 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 \
        169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 \
        224.0.0.0/4 240.0.0.0/4; do
        iptables -t nat -A MIHOMOMERLIN -d "$net" -j RETURN 2>/dev/null
    done
    iptables -t nat -A MIHOMOMERLIN -p tcp -j REDIRECT --to-ports "$REDIR_PORT" 2>/dev/null
    iptables -t nat -I PREROUTING -i "$LAN_IF" -p tcp -j MIHOMOMERLIN 2>/dev/null
    iptables -t nat -I PREROUTING -i "$LAN_IF" -p udp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null
    iptables -t nat -I PREROUTING -i "$LAN_IF" -p tcp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null

    if [ "$(dbus get mihomomerlin_udp 2>/dev/null)" = "1" ]; then
        iptables -t mangle -N MIHOMOMERLIN_UDP 2>/dev/null
        iptables -t mangle -F MIHOMOMERLIN_UDP 2>/dev/null
        for net in 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 \
            169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 \
            224.0.0.0/4 240.0.0.0/4; do
            iptables -t mangle -A MIHOMOMERLIN_UDP -d "$net" -j RETURN 2>/dev/null
        done
        iptables -t mangle -A MIHOMOMERLIN_UDP -p udp -j TPROXY \
            --on-port "$TPROXY_PORT" --tproxy-mark 1 2>/dev/null
        if [ "$?" -eq 0 ]; then
            ip rule add fwmark 1 table 100 2>/dev/null
            ip route add local 0.0.0.0/0 dev lo table 100 2>/dev/null
            iptables -t mangle -I PREROUTING -i "$LAN_IF" -p udp -j MIHOMOMERLIN_UDP 2>/dev/null
        else
            log "内核不支持 TPROXY，继续使用 TCP/DNS 透明代理。"
            dbus set mihomomerlin_udp=0
            iptables -t mangle -F MIHOMOMERLIN_UDP 2>/dev/null
            iptables -t mangle -X MIHOMOMERLIN_UDP 2>/dev/null
        fi
    fi
    add_controller_rule
    dbus set mihomomerlin_applied_dns_port="$DNS_PORT"
    dbus set mihomomerlin_applied_api_port="$API_PORT"
}

stop_process() {
    pid=""
    [ -f "$PIDFILE" ] && pid=$(cat "$PIDFILE" 2>/dev/null)
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null
        i=0
        while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 20 ]; do
            sleep 1
            i=$((i + 1))
        done
        kill -9 "$pid" 2>/dev/null
    fi
    rm -f "$PIDFILE"
}

start_service() {
    if ! prepare_config; then
        return 1
    fi
    if ! extract_core; then
        return 1
    fi

    "$BIN" -t -d "$ROOT" -f "$CONFIG" > "$ROOT/run/validate.log" 2>&1
    if [ "$?" -ne 0 ]; then
        log "Mihomo 配置校验失败，请查看 $ROOT/run/validate.log。"
        cat "$ROOT/run/validate.log" >> "$PLUGIN_LOG"
        dbus set mihomomerlin_last_error="配置校验失败"
        return 1
    fi

    stop_process
    log "启动 Mihomo，配置文件为 $CONFIG。"
    export HOME="$ROOT"
    "$BIN" -d "$ROOT" -f "$CONFIG" >> "$CORE_LOG" 2>&1 &
    pid=$!
    echo "$pid" > "$PIDFILE"
    sleep 2
    if ! kill -0 "$pid" 2>/dev/null; then
        log "Mihomo 启动失败。"
        dbus set mihomomerlin_enable=0
        dbus set mihomomerlin_state=stopped
        error_tail=$(tail -n 5 "$CORE_LOG" 2>/dev/null | tr '\r\n' ' ')
        dbus set mihomomerlin_last_error="$error_tail"
        return 1
    fi
    dbus set mihomomerlin_enable=1
    add_firewall
    dbus set mihomomerlin_state=running
    dbus set mihomomerlin_pid="$pid"
    log "Mihomo 启动成功，PID $pid。"
    return 0
}

stop_service() {
    remove_firewall
    stop_process
    dbus set mihomomerlin_enable=0
    dbus set mihomomerlin_state=stopped
    dbus set mihomomerlin_pid=""
    log "Mihomo 已停止。"
}

download_service() {
    if ! /koolshare/scripts/mihomomerlin_download.sh; then
        return 1
    fi
    normalize_config "$RAW"
    if ! extract_core; then
        log "订阅已下载，但无法展开 Mihomo 内核。"
        return 1
    fi
    "$BIN" -t -d "$ROOT" -f "$CONFIG" > "$ROOT/run/validate.log" 2>&1
    if [ "$?" -ne 0 ]; then
        log "订阅已下载，但 Mihomo 校验失败，保留旧配置。"
        cat "$ROOT/run/validate.log" >> "$PLUGIN_LOG"
        [ -f "$CONFIG.bak" ] && cp -f "$CONFIG.bak" "$CONFIG"
        dbus set mihomomerlin_last_error="订阅配置校验失败"
        return 1
    fi
    log "订阅配置校验通过。"
    return 0
}

status_service() {
    /koolshare/scripts/mihomomerlin_status.sh >/dev/null 2>&1
}

ACTION=${1:-start}
case "$ACTION" in
    start)
        if [ "$(dbus get mihomomerlin_enable 2>/dev/null)" = "1" ]; then
            start_service
        else
            status_service
        fi
        ;;
    stop)
        stop_service
        ;;
    restart|reload)
        start_service
        ;;
    download|update)
        download_service
        ;;
    prepare)
        prepare_config
        ;;
    status)
        status_service
        ;;
    firewall|start_nat)
        add_firewall
        ;;
    stop_nat)
        remove_firewall
        ;;
    *)
        echo "usage: $0 {start|stop|restart|download|prepare|status|firewall|stop_nat}" >&2
        exit 2
        ;;
esac

exit $?
