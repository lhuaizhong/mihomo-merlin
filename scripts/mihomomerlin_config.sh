#!/bin/sh

# Main service script. It is usable from the software-center API as well as
# from the S/N init.d symlinks created by install.sh.

request_id=
case "${1:-}" in
    ''|*[!0-9]*) ;;
    *)
        . /koolshare/scripts/base.sh
        request_id=$1
        ;;
esac
PATH=/koolshare/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH
export PATH
set -u

# Bound Go heap growth on 32-bit routers and release reclaimed pages promptly.
export GOMEMLIMIT=64MiB GOGC=25 GOMAXPROCS=2 GODEBUG=madvdontneed=1
ROOT=/koolshare/mihomomerlin
BIN="$ROOT/bin32/mihomo"
CONFIG="$ROOT/config.yaml"
RAW="$ROOT/config.raw.yaml"
STAGED="$ROOT/run/subscription.new.yaml"
CANDIDATE="$ROOT/run/config.new.yaml"
VALIDATION="$ROOT/run/validate.log"
resume_core=0
PIDFILE="$ROOT/run/mihomo.pid"
PLUGIN_LOG="$ROOT/logs/plugin.log"
CORE_LOG="$ROOT/logs/core.log"
LAN_IF=$(nvram get lan_ifname 2>/dev/null)
[ -n "$LAN_IF" ] || LAN_IF=br0

mkdir -p "$ROOT/run" "$ROOT/logs" "$ROOT/providers" "$ROOT/ruleset"
touch "$PLUGIN_LOG" "$CORE_LOG"
ln -sf "$PLUGIN_LOG" /tmp/upload/mihomomerlin.log
ln -sf "$CORE_LOG" /tmp/upload/mihomomerlin_core.log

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

# Entries are comma-separated IPv4:policy pairs. Only validated addresses reach iptables.
access_rules() {
    acl=$(dbus get mihomomerlin_acl)
    [ -n "$acl" ] || return 0
    printf '%s\n' "$acl" | awk -F, '
        { for (i=1; i<=NF; i++) {
            if (split($i, pair, ":") != 2 || pair[2] !~ /^(direct|proxy)$/) exit 1
            if (split(pair[1], octet, /[.]/) != 4 || seen[pair[1]]++) exit 1
            for (j=1; j<=4; j++)
                if (octet[j] !~ /^(0|[1-9][0-9]?[0-9]?)$/ || octet[j]+0 > 255) exit 1
            print pair[1], pair[2]
        } }
    '
}

apply_access_rules() {
    entries=$(access_rules) || return 1
    group=$(dbus get mihomomerlin_proxy_group)
    group=${group:-自动选择}
    case "$group" in
        DIRECT|REJECT|PASS|COMPATIBLE|*','*|*'"'*|*'\'*|*':'*|*'#'*|*'{'*|*'}'*) return 1 ;;
    esac
    [ "$(printf '%s' "$group" | tr -d '[:cntrl:]')" = "$group" ] || return 1
    entries=$(printf '%s' "$entries" | tr '\n' ',')
    awk -v entries="$entries" -v group="$group" '
        BEGIN {
            n=split(entries, rows, ",")
            for(i=1;i<=n;i++){
                split(rows[i], pair, " ")
                if(pair[2]=="proxy") ip[++count]=pair[1]
            }
        }
        /# mihomomerlin-acl$/ { next }
        /^mode:/ && count { print "mode: rule"; next }
        /^rules:[[:space:]]*(#.*)?$/ && count {
            print
            pending=1
            next
        }
        pending && /^[^[:space:]#-]/ { exit 1 }
        pending && /^[[:space:]]*-/ {
            match($0,/^[[:space:]]*/)
            indent=substr($0,1,RLENGTH)
            for(i=1;i<=count;i++)
                print indent "- \"SRC-IP-CIDR," ip[i] "/32," group "\" # mihomomerlin-acl"
            pending=0
            inserted=1
        }
        { print }
        END { if(count && !inserted) exit 1 }
    ' "$1" > "$2"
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

    if ! apply_access_rules "$temp2" "$temp3"; then
        dbus set mihomomerlin_last_error="请检查访问控制 IP、代理组和订阅 rules 列表"
        rm -f "$temp1" "$temp2" "$temp3"
        return 1
    fi
    mv -f "$temp3" "$temp2" || return 1
    rm -f "$temp1"
    mv -f "$temp2" "$CANDIDATE" && chmod 600 "$CANDIDATE"
}

commit_config() {
    if [ -s "$CONFIG" ]; then
        cp -f "$CONFIG" "$CONFIG.bak" || return 1
    fi
    mv -f "$CANDIDATE" "$CONFIG" || return 1
    if [ -s "$STAGED" ] && ! mv -f "$STAGED" "$RAW"; then
        if [ -s "$CONFIG.bak" ]; then
            mv -f "$CONFIG.bak" "$CONFIG"
        else
            rm -f "$CONFIG"
        fi
        return 1
    fi
    dbus set mihomomerlin_config_mtime="$(date '+%Y-%m-%d %H:%M:%S')"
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
        iptables -t nat -D PREROUTING -i "$iface" -j MIHOMOMERLIN 2>/dev/null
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
    if [ "$(dbus get mihomomerlin_udp_active)" = 1 ]; then
        ip rule del fwmark 1 table 100 2>/dev/null
        ip route del local 0.0.0.0/0 dev lo table 100 2>/dev/null
        dbus remove mihomomerlin_udp_active
    fi
}

add_controller_rule() {
    iptables -t filter -I INPUT -i "$LAN_IF" -p tcp --dport "$API_PORT" -j ACCEPT 2>/dev/null
}

add_firewall() {
    entries=$(access_rules) || return 1
    remove_firewall
    iptables -t nat -N MIHOMOMERLIN 2>/dev/null || return 1
    printf '%s\n' "$entries" | while read -r ip policy; do
        if [ "$policy" = direct ]; then
            iptables -t nat -A MIHOMOMERLIN -s "$ip/32" -j RETURN || exit 1
        fi
    done || return 1
    for proto in tcp udp; do
        iptables -t nat -A MIHOMOMERLIN -p "$proto" --dport 53 -j REDIRECT --to-ports "$DNS_PORT" || return 1
    done
    # Keep router/LAN/multicast destinations direct. This prevents the
    # transparent rule from looping traffic addressed to the router itself.
    for net in 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 \
        169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 \
        224.0.0.0/4 240.0.0.0/4; do
        iptables -t nat -A MIHOMOMERLIN -d "$net" -j RETURN 2>/dev/null
    done
    iptables -t nat -A MIHOMOMERLIN -p tcp -j REDIRECT --to-ports "$REDIR_PORT" 2>/dev/null
    iptables -t nat -I PREROUTING -i "$LAN_IF" -j MIHOMOMERLIN || return 1

    if [ "$(dbus get mihomomerlin_udp 2>/dev/null)" = "1" ]; then
        iptables -t mangle -N MIHOMOMERLIN_UDP 2>/dev/null
        iptables -t mangle -F MIHOMOMERLIN_UDP 2>/dev/null
        printf '%s\n' "$entries" | while read -r ip policy; do
            if [ "$policy" = direct ]; then
                iptables -t mangle -A MIHOMOMERLIN_UDP -s "$ip/32" -j RETURN || exit 1
            fi
        done || return 1
        iptables -t mangle -A MIHOMOMERLIN_UDP -p udp --dport 53 -j RETURN || return 1
        for net in 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 \
            169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 \
            224.0.0.0/4 240.0.0.0/4; do
            iptables -t mangle -A MIHOMOMERLIN_UDP -d "$net" -j RETURN 2>/dev/null
        done
        iptables -t mangle -A MIHOMOMERLIN_UDP -p udp -j TPROXY \
            --on-port "$TPROXY_PORT" --tproxy-mark 1 2>/dev/null
        if [ "$?" -eq 0 ]; then
            dbus set mihomomerlin_udp_active=1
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

core_alive() {
    case "$pid" in ''|*[!0-9]*|0|1) return 1 ;; esac
    [ "/proc/$pid/exe" -ef "$BIN" ] && kill -0 "$pid" 2>/dev/null
}

stop_process() {
    pid=
    if [ -s "$PIDFILE" ]; then
        read -r pid < "$PIDFILE"
    fi
    if core_alive; then
        kill -TERM "$pid" 2>/dev/null
        i=0
        while core_alive && [ "$i" -lt 8 ]; do
            sleep 1
            i=$((i + 1))
        done
        if core_alive; then
            kill -KILL "$pid" 2>/dev/null
            sleep 1
        fi
        if core_alive; then
            dbus set mihomomerlin_last_error="内核仍在运行，请重试停止"
            return 1
        fi
    fi
    rm -f "$PIDFILE"
}

# Keep existing firewall rules during a short validation pause.
# Restart the previous configuration before publishing a pending update.
resume_previous() {
    [ "$resume_core" = 1 ] || return 0
    resume_core=0
    if ! launch_core; then
        remove_firewall
        dbus set mihomomerlin_last_error="原服务恢复失败，请查看内核日志"
        return 1
    fi
}

test_candidate() {
    GOMAXPROCS=1 GOMEMLIMIT=32MiB GOGC=15 "$BIN" -t -d "$ROOT" -f "$CANDIDATE" > "$VALIDATION" 2>&1
}

memory_error() {
    grep -qiE 'out of memory|cannot allocate memory|failed to allocate' "$VALIDATION"
}

prepare_config() {
    umask 077
    rm -f "$STAGED" "$CANDIDATE" || return 1
    if [ "$1" = download ] || { [ ! -s "$RAW" ] && [ ! -s "$CONFIG" ]; }; then
        /koolshare/scripts/mihomomerlin_download.sh --stage || return 1
        normalize_config "$STAGED" || return 1
    elif [ -s "$RAW" ]; then
        normalize_config "$RAW" || return 1
    else
        normalize_config "$CONFIG" || return 1
    fi
    [ -x "$BIN" ] && [ -s "$CANDIDATE" ] || return 1
    valid=0
    if test_candidate; then
        valid=1
    elif memory_error && [ -s "$PIDFILE" ] && [ -s "$CONFIG" ]; then
        read -r pid < "$PIDFILE"
        if core_alive; then
            log "并行校验内存不足，暂停本插件内核后重试。"
            stop_process || return 1
            resume_core=1
            if test_candidate; then valid=1; fi
        fi
    fi
    if [ "$valid" != 1 ]; then
        resume_previous || return 1
        reason="配置校验失败"
        if memory_error; then reason="配置校验内存不足"; fi
        log "${reason}，未替换配置。"
        dbus set mihomomerlin_last_error="$reason"
        return 1
    fi
    if [ "$1" != start ]; then resume_previous || return 1; fi
    commit_config || return 1
}

start_service() {
    prepare_config start || return 1
    stop_process || return 1
    resume_core=0
    launch_core || return 1
    dbus set mihomomerlin_enable=1
    if ! add_firewall; then
        remove_firewall
        dbus set mihomomerlin_last_error="访问控制加载失败，请检查防火墙"
        return 1
    fi
}

launch_core() {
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
        dbus set mihomomerlin_last_error="内核启动失败，请查看内核日志"
        return 1
    fi
    dbus set mihomomerlin_state=running
    dbus set mihomomerlin_pid="$pid"
    log "Mihomo 启动成功，PID $pid。"
    return 0
}

stop_service() {
    dbus set mihomomerlin_enable=0 || return 1
    stop_process || return 1
    remove_firewall
    dbus set mihomomerlin_state=stopped
    dbus set mihomomerlin_pid=""
    log "Mihomo 已停止。"
}

download_service() {
    prepare_config download || return 1
    log "订阅配置校验通过，已保存。"
}

status_service() {
    /koolshare/scripts/mihomomerlin_status.sh >/dev/null 2>&1
}

# The task name is persistent in dbus, but its owner only lives for this boot.
lock=/tmp/mihomomerlin-task.lock
acquire_task() {
    if ! mkdir "$lock" 2>/dev/null; then
        owner=
        if [ -r "$lock/pid" ]; then
            read -r owner < "$lock/pid"
        else
            sleep 1
            [ ! -r "$lock/pid" ] || return 1
        fi
        case "$owner" in
            ''|*[!0-9]*) ;;
            *) if kill -0 "$owner" 2>/dev/null && grep -qE 'mihomomerlin_config[.]sh|[SN]99mihomomerlin[.]sh' "/proc/$owner/cmdline"; then
                   return 1
               fi ;;
        esac
        rm -f "$lock/pid"
        rmdir "$lock" 2>/dev/null && mkdir "$lock" 2>/dev/null || return 1
    fi
    echo "$$" > "$lock/pid" || return 1
    trap 'resume_previous; rm -f "$STAGED" "$CANDIDATE"; dbus set mihomomerlin_task=""; rm -f "$lock/pid"; rmdir "$lock"' EXIT
    trap 'exit 1' HUP INT TERM
}

# httpdb passes the request ID first and the UI operation second.
if [ -n "$request_id" ]; then
    operation=${2:-}
    case "$operation" in
        status|probe) status_service; http_response "$request_id"; exit 0 ;;
        start|restart|stop|download) ;;
        *) http_response "invalid"; exit 2 ;;
    esac
    if ! acquire_task; then
        http_response "busy"
        exit 1
    fi
    if [ "$operation" = stop ]; then
        dbus set mihomomerlin_enable=0 || exit 1
    fi
    dbus set mihomomerlin_task="$operation"
    dbus set mihomomerlin_last_error=""
    http_response "$request_id"
    exec >/dev/null 2>> "$PLUGIN_LOG"
    case "$operation" in
        start|restart) start_service ;;
        stop) stop_service ;;
        download) download_service ;;
    esac
    result=$?
    if [ "$result" -ne 0 ] && [ -z "$(dbus get mihomomerlin_last_error)" ]; then
        dbus set mihomomerlin_last_error="操作失败，请查看插件日志"
    fi
    status_service
    exit "$result"
fi

ACTION=${1:-start}
case "$ACTION" in
    start|stop|restart|reload|download|update|prepare)
        acquire_task || exit 1
        dbus set mihomomerlin_task="$ACTION"
        if [ "$ACTION" = start ] && [ -s "$PIDFILE" ]; then
            read -r pid < "$PIDFILE"
            if core_alive; then
                status_service
                exit 0
            fi
        fi
        ;;
esac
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
        prepare_config prepare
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
