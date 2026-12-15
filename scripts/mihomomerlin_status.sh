#!/bin/sh

ROOT=/koolshare/mihomomerlin
PIDFILE="$ROOT/run/mihomo.pid"
CORE="$ROOT/run/mihomo"
CORE_LOG="$ROOT/logs/core.log"

pid=""
[ -f "$PIDFILE" ] && pid=$(cat "$PIDFILE" 2>/dev/null)

running=0
if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    running=1
elif command -v pidof >/dev/null 2>&1 && [ -n "$(pidof mihomo 2>/dev/null)" ]; then
    running=1
fi

if [ "$running" = "1" ]; then
    dbus set mihomomerlin_state=running
    [ -n "$pid" ] && dbus set mihomomerlin_pid="$pid"
else
    dbus set mihomomerlin_state=stopped
    dbus set mihomomerlin_pid=""
fi

if [ -x "$CORE" ]; then
    ver=$($CORE -v 2>/dev/null | head -n 1)
    [ -n "$ver" ] && dbus set mihomomerlin_core_version="$ver"
fi

if [ -f "$CORE_LOG" ]; then
    tail_line=$(tail -n 1 "$CORE_LOG" 2>/dev/null | tr '\r\n' '  ')
    [ -n "$tail_line" ] && dbus set mihomomerlin_last_log="$tail_line"
fi

exit 0
