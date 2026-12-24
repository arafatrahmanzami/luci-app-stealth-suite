#!/bin/sh
set -eu

SMARTDNS_BIN=${STEALTH_ADBLOCK_REAL_SMARTDNS_BIN:-}
[ -n "$SMARTDNS_BIN" ] && [ -x "$SMARTDNS_BIN" ] || {
        echo "Set STEALTH_ADBLOCK_REAL_SMARTDNS_BIN to a built SmartDNS executable." >&2
        exit 2
}
TMP=$(mktemp -d)
pid=
cleanup() {
        if [ -n "$pid" ]; then
                kill -TERM "$pid" >/dev/null 2>&1 || :
                wait "$pid" >/dev/null 2>&1 || :
        fi
        rm -rf "$TMP"
}
trap cleanup EXIT HUP INT TERM

port=$(python3 - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
)
case "$port" in ''|*[!0-9]*) echo "Could not allocate a localhost test port." >&2; exit 1;; esac

# These are the exact SmartDNS address-rule forms emitted by the adapter:
# full-family block, IPv4-only/IPv6-only blocks, and allow/pass-through.
cat > "$TMP/custom.conf" <<'CONF'
# BEGIN STEALTH-ADBLOCK MANAGED
address /ads.smartdns.test/#
address /ads4.smartdns.test/#4
address /ads6.smartdns.test/#6
address /allowed.smartdns.test/-
# END STEALTH-ADBLOCK MANAGED
CONF

cat > "$TMP/smartdns.conf" <<CONF
server-name stealth-suite-parser-test
bind 127.0.0.1:$port
bind-tcp 127.0.0.1:$port
cache-size 0
speed-check-mode none
conf-file $TMP/custom.conf
CONF

"$SMARTDNS_BIN" -f -c "$TMP/smartdns.conf" -p - > "$TMP/smartdns.log" 2>&1 &
pid=$!
sleep 1
if ! kill -0 "$pid" 2>/dev/null; then
        set +e
        wait "$pid"
        status=$?
        set -e
        pid=
        cat "$TMP/smartdns.log" >&2
        echo "SmartDNS exited during parser/startup validation (status $status)." >&2
        exit 1
fi

# Confirm the process accepted the included rules and remained active. The
# test intentionally sends no external DNS queries and contacts no upstream.
kill -TERM "$pid" >/dev/null 2>&1 || :
set +e
wait "$pid"
status=$?
set -e
pid=
case "$status" in
        0|143) ;;
        *)
                cat "$TMP/smartdns.log" >&2
                echo "SmartDNS failed during clean shutdown (status $status)." >&2
                exit 1
                ;;
esac

printf 'real SmartDNS parser/startup: full-family, IPv4-only, IPv6-only and pass-through address rules: PASS\\n'
