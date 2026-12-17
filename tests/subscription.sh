#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export ROOT="$work" BIN="$work/core" CONFIG="$work/config.yaml" RAW="$work/raw.yaml"
export CANDIDATE="$work/new.yaml" STAGED="$work/staged.yaml" VALIDATION="$work/validate.log" PIDFILE="$work/pid"
echo 123 > "$PIDFILE"
sed -n '/^ensure_secret()/,/^delete_rule()/p; /^resume_previous()/,/^start_service()/p' scripts/mihomomerlin_config.sh |
    sed '/^delete_rule()/d; /^start_service()/d; s@/koolshare/scripts/mihomomerlin_download.sh@mock_download@' > "$work/functions"
. "$work/functions"
MIXED_PORT=7890 REDIR_PORT=7891 TPROXY_PORT=7892 DNS_PORT=1053 API_PORT=9090 API_SECRET=test
dbus() { case "$2" in mihomomerlin_config_mtime=*) touch "$work/time";; esac; }
mock_download() { echo 'mixed-port: 1234' > "$STAGED"; }
log() { echo "$*"; }
core_alive() { test -f "$work/live"; }
stop_process() { rm "$work/live"; }
launch_core() { grep -q '^old$' "$CONFIG" && touch "$work/live"; }
cat > "$BIN" <<'CORE'
#!/bin/sh
if [ "$low" = 1 ] && [ -f "$ROOT/live" ]; then echo 'fatal error: runtime: out of memory'; exit 1; fi
test "$accept" = 1 && grep -q '^mixed-port: 7890' "$5"
CORE
chmod +x "$BIN"
export low accept
for low in 0 1; do
 for accept in 0 1; do
    echo old > "$CONFIG"
    echo oldraw > "$RAW"
    touch "$work/live"
    rm -f "$work/time"
    resume_core=0
    if prepare_config download; then
        test "$accept" = 1
        grep -q 1234 "$RAW"
        grep -q 7890 "$CONFIG"
        test -f "$work/time"
    else
        test "$accept" = 0
        grep -qx old "$CONFIG"
        grep -qx oldraw "$RAW"
        test ! -f "$work/time"
    fi
    core_alive
 done
done
echo 'subscription tests passed'
