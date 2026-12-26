#!/bin/sh
set -eu

SMARTDNS_BIN=${STEALTH_ADBLOCK_REAL_SMARTDNS_BIN:-}
[ -n "$SMARTDNS_BIN" ] && [ -x "$SMARTDNS_BIN" ] || {
        echo "Set STEALTH_ADBLOCK_REAL_SMARTDNS_BIN to a built SmartDNS executable." >&2
        exit 2
}
TMP=$(mktemp -d)
pid=
upstream_pid=
cleanup() {
        if [ -n "$pid" ]; then
                kill -TERM "$pid" >/dev/null 2>&1 || :
                wait "$pid" >/dev/null 2>&1 || :
        fi
        if [ -n "$upstream_pid" ]; then
                kill -TERM "$upstream_pid" >/dev/null 2>&1 || :
                wait "$upstream_pid" >/dev/null 2>&1 || :
        fi
        rm -rf "$TMP"
}
trap cleanup EXIT HUP INT TERM

pick_port() {
        python3 - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
}
port=$(pick_port)
upstream_port=$(pick_port)
case "$port:$upstream_port" in *[!0-9:]*) echo "Could not allocate localhost test ports." >&2; exit 1;; esac
[ "$port" != "$upstream_port" ] || { echo "Local test ports collided." >&2; exit 1; }

# A deterministic local upstream makes pass-through behavior observable while
# ensuring the test never sends DNS traffic to the public Internet.
cat > "$TMP/upstream.py" <<'PY'
import ipaddress
import socket
import struct
import sys

port = int(sys.argv[1])
log_path = sys.argv[2]
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind(("127.0.0.1", port))
while True:
    packet, peer = sock.recvfrom(4096)
    if len(packet) < 17:
        continue
    offset = 12
    labels = []
    try:
        while True:
            size = packet[offset]
            offset += 1
            if size == 0:
                break
            if size & 0xC0:
                raise ValueError("compressed question name")
            labels.append(packet[offset:offset + size].decode("ascii"))
            offset += size
        qtype, qclass = struct.unpack("!HH", packet[offset:offset + 4])
        question = packet[12:offset + 4]
    except (IndexError, UnicodeDecodeError, ValueError, struct.error):
        continue
    name = ".".join(labels).lower()
    with open(log_path, "a", encoding="ascii") as log:
        log.write(name + " " + str(qtype) + "\n")
    answer = b""
    if qclass == 1 and qtype in (1, 28):
        address = "192.0.2.123" if qtype == 1 else "2001:db8::123"
        rdata = ipaddress.ip_address(address).packed
        answer = b"\xc0\x0c" + struct.pack("!HHIH", qtype, 1, 60, len(rdata)) + rdata
    header = struct.pack("!HHHHHH", struct.unpack("!H", packet[:2])[0], 0x8180, 1, 1 if answer else 0, 0, 0)
    sock.sendto(header + question + answer, peer)
PY
python3 "$TMP/upstream.py" "$upstream_port" "$TMP/upstream.log" &
upstream_pid=$!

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
server 127.0.0.1:$upstream_port
cache-size 0
speed-check-mode none
conf-file $TMP/custom.conf
CONF

"$SMARTDNS_BIN" -f -x -c "$TMP/smartdns.conf" -p - > "$TMP/smartdns.log" 2>&1 &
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

# Wait for the real resolver to answer, not merely for its process to exist.
ready=
for attempt in 1 2 3 4 5 6 7 8 9 10; do
        dig @127.0.0.1 -p "$port" ads.smartdns.test A +noall +comments +answer +authority +time=1 +tries=1 > "$TMP/ready.out" 2> "$TMP/ready.err" || :
        answer=$(cat "$TMP/ready.out")
        if printf '%s\n' "$answer" | grep -F 'status: NXDOMAIN' >/dev/null && printf '%s\n' "$answer" | grep -E '(^|[[:space:]])SOA([[:space:]]|$)' >/dev/null; then
                ready=1
                break
        fi
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.2
done
[ "$ready" = 1 ] || {
        echo "SmartDNS local A readiness query did not return the expected NXDOMAIN/SOA response for a dual-family block:" >&2
        cat "$TMP/ready.out" "$TMP/ready.err" >&2 2>/dev/null || :
        echo "SmartDNS process and socket diagnostics:" >&2
        ps -o pid,stat,args -p "$pid" >&2 2>/dev/null || :
        (ss -lunpt 2>/dev/null || netstat -lunt 2>/dev/null || :) >&2
        echo "SmartDNS log:" >&2
        cat "$TMP/smartdns.log" >&2
        echo "Deterministic upstream log:" >&2
        cat "$TMP/upstream.log" >&2 2>/dev/null || :
        exit 1
}

query() {
        dig "$@" +short +time=2 +tries=1
}
expect() {
        _name=$1 _type=$2 _transport=$3 _want=$4
        shift 4
        case "$_want" in
          SOA_NXDOMAIN) _rcode=NXDOMAIN;;
          SOA_NOERROR) _rcode=NOERROR;;
          *) _rcode=;;
        esac
        if [ -n "$_rcode" ]; then
                _got=$(dig "@127.0.0.1" -p "$port" "$_name" "$_type" +noall +comments +answer +authority +time=2 +tries=1)
                if ! printf '%s\n' "$_got" | grep -F "status: $_rcode" >/dev/null ||
                   ! printf '%s\n' "$_got" | grep -E '(^|[[:space:]])SOA([[:space:]]|$)' >/dev/null; then
                        printf 'SmartDNS %s %s over %s: expected %s/SOA block response, got:\n%s\n' "$_name" "$_type" "$_transport" "$_rcode" "$_got" >&2
                        cat "$TMP/smartdns.log" >&2
                        cat "$TMP/upstream.log" >&2 2>/dev/null || :
                        exit 1
                fi
        else
                _got=$(query "$@" "@127.0.0.1" -p "$port" "$_name" "$_type")
                [ "$_got" = "$_want" ] || {
                        printf 'SmartDNS %s %s over %s: expected <%s>, got <%s>\n' "$_name" "$_type" "$_transport" "$_want" "$_got" >&2
                        cat "$TMP/smartdns.log" >&2
                        cat "$TMP/upstream.log" >&2 2>/dev/null || :
                        exit 1
                }
        fi
}

# Full-family block rules return a local SOA response for both A and AAAA.
expect ads.smartdns.test A UDP SOA_NXDOMAIN
expect ads.smartdns.test AAAA UDP SOA_NXDOMAIN
# Family-specific blocks suppress only the selected record family.
expect ads4.smartdns.test A UDP SOA_NOERROR
expect ads4.smartdns.test AAAA UDP 2001:db8::123
expect ads6.smartdns.test AAAA UDP SOA_NOERROR
expect ads6.smartdns.test A UDP 192.0.2.123
# A local allow/pass-through rule must reach the deterministic upstream.
expect allowed.smartdns.test A UDP 192.0.2.123
expect allowed.smartdns.test AAAA UDP 2001:db8::123
# SmartDNS TCP listener must return the same local block answer.
tcp_answer=$(dig +tcp @127.0.0.1 -p "$port" ads.smartdns.test A +noall +comments +answer +authority +time=2 +tries=1)
if ! printf '%s\n' "$tcp_answer" | grep -F 'status: NXDOMAIN' >/dev/null ||
   ! printf '%s\n' "$tcp_answer" | grep -E '(^|[[:space:]])SOA([[:space:]]|$)' >/dev/null; then
        printf 'SmartDNS TCP listener did not return the expected NXDOMAIN/SOA response:\n%s\n' "$tcp_answer" >&2
        exit 1
fi

# Blocked names must never reach the upstream; family-specific pass-through
# and explicit allow rules must do so.
! grep -F 'ads.smartdns.test ' "$TMP/upstream.log" >/dev/null 2>&1
grep -F 'ads4.smartdns.test ' "$TMP/upstream.log" >/dev/null
grep -F 'ads6.smartdns.test ' "$TMP/upstream.log" >/dev/null
grep -F 'allowed.smartdns.test ' "$TMP/upstream.log" >/dev/null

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

printf 'real SmartDNS live loopback A/AAAA, family-scoped block/pass-through, upstream bypass and TCP listener: PASS\n'
