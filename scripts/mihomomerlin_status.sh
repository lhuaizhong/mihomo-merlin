#!/bin/sh

ROOT=/koolshare/mihomomerlin
PIDFILE="$ROOT/run/mihomo.pid"
CORE="$ROOT/bin32/mihomo"
PLUGIN_LOG="$ROOT/logs/plugin.log"

owner=
lock=/tmp/mihomomerlin-task.lock
[ ! -r "$lock/pid" ] || read -r owner < "$lock/pid"
case "$owner" in
    ''|*[!0-9]*) dbus set mihomomerlin_task="" ;;
    *)
        if ! kill -0 "$owner" 2>/dev/null || ! grep -qE 'mihomomerlin_config[.]sh|[SN]99mihomomerlin[.]sh' "/proc/$owner/cmdline"; then
            dbus set mihomomerlin_task=""
        fi ;;
esac

pid=""
[ ! -s "$PIDFILE" ] || read -r pid < "$PIDFILE"
case "$pid" in ''|*[!0-9]*|0|1) pid="" ;; esac

running=0
if [ -n "$pid" ] && [ "/proc/$pid/exe" -ef "$CORE" ] && kill -0 "$pid" 2>/dev/null; then
    running=1
fi

if [ "$running" = "1" ]; then
    dbus set mihomomerlin_state=running
    [ -n "$pid" ] && dbus set mihomomerlin_pid="$pid"
else
    dbus set mihomomerlin_state=stopped
    dbus set mihomomerlin_pid=""
fi

summary=$(grep '^\[[0-9]' "$PLUGIN_LOG" | tail -n 1 | tr -d '\042\134\r\n' | cut -c 1-180)
dbus set mihomomerlin_last_log="$summary"
exit 0
