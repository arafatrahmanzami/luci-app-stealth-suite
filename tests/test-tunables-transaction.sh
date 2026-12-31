#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/sysctl.d" "$TMP/state" "$TMP/tmp"
printf 'net.ipv4.tcp_syncookies=1\nnet.ipv4.tcp_fin_timeout=60\nnet.ipv4.tcp_keepalive_time=7200\nnet.ipv4.tcp_keepalive_intvl=75\nnet.ipv4.tcp_keepalive_probes=9\nnet.ipv4.conf.all.accept_redirects=0\nnet.ipv6.conf.all.accept_redirects=0\nnet.ipv4.icmp_ratelimit=1000\nnet.core.rmem_max=212992\nnet.core.wmem_max=212992\nnet.netfilter.nf_conntrack_max=16384\nnet.netfilter.nf_conntrack_tcp_timeout_established=432000\nnet.netfilter.nf_conntrack_udp_timeout=30\nnet.netfilter.nf_conntrack_udp_timeout_stream=300\n' > "$TMP/sysctl.values"
cat > "$TMP/bin/uci" <<'STUB'
#!/bin/sh
[ "$1" = '-q' ] || exit 2
case "$2" in
  show)
    [ "$3" = stealth-suite ] || exit 2
    exit 0 ;;
  get)
    case "$3" in
      stealth-suite.tunables.enabled) printf '%s\n' "${SS_TEST_MODULE:-1}" ;;
      stealth-suite.tcp_syncookies.enabled) printf '%s\n' "${SS_TEST_SYNC_ENABLED:-1}" ;;
      stealth-suite.tcp_syncookies.value) printf '%s\n' "${SS_TEST_SYNC_VALUE:-0}" ;;
      stealth-suite.tcp_fin_timeout.enabled) printf '%s\n' "${SS_TEST_FIN_TIMEOUT_ENABLED:-0}" ;;
      stealth-suite.tcp_fin_timeout.value) printf '%s\n' "${SS_TEST_FIN_TIMEOUT_VALUE:-60}" ;;
      stealth-suite.tcp_keepalive_time.enabled) printf '%s\n' "${SS_TEST_KEEPALIVE_TIME_ENABLED:-0}" ;;
      stealth-suite.tcp_keepalive_time.value) printf '%s\n' "${SS_TEST_KEEPALIVE_TIME_VALUE:-7200}" ;;
      stealth-suite.tcp_keepalive_intvl.enabled) printf '%s\n' "${SS_TEST_KEEPALIVE_INTVL_ENABLED:-0}" ;;
      stealth-suite.tcp_keepalive_intvl.value) printf '%s\n' "${SS_TEST_KEEPALIVE_INTVL_VALUE:-75}" ;;
      stealth-suite.tcp_keepalive_probes.enabled) printf '%s\n' "${SS_TEST_KEEPALIVE_PROBES_ENABLED:-0}" ;;
      stealth-suite.tcp_keepalive_probes.value) printf '%s\n' "${SS_TEST_KEEPALIVE_PROBES_VALUE:-9}" ;;
      stealth-suite.ipv4_redirects.enabled) printf '%s\n' "${SS_TEST_IPV4_ENABLED:-0}" ;;
      stealth-suite.ipv4_redirects.value) printf '%s\n' "${SS_TEST_IPV4_VALUE:-1}" ;;
      stealth-suite.conntrack_max.enabled) printf '%s\n' "${SS_TEST_CONNTRACK_ENABLED:-0}" ;;
      stealth-suite.conntrack_max.value) printf '%s\n' "${SS_TEST_CONNTRACK_VALUE:-8192}" ;;
      stealth-suite.conntrack_tcp_established.enabled) echo 0 ;;
      stealth-suite.conntrack_tcp_established.value) echo 86400 ;;
      stealth-suite.conntrack_udp_timeout.enabled) echo 0 ;;
      stealth-suite.conntrack_udp_timeout.value) echo 60 ;;
      stealth-suite.conntrack_udp_stream.enabled) echo 0 ;;
      stealth-suite.conntrack_udp_stream.value) echo 300 ;;
      stealth-suite.*.enabled) echo 0 ;;
      stealth-suite.*.value) echo 0 ;;
      *) exit 1 ;;
    esac ;;
  changes) exit 0 ;;
  set|commit|revert) exit 0 ;;
  *) exit 2 ;;
esac
STUB
cat > "$TMP/bin/sysctl" <<'STUB'
#!/bin/sh
file=$SS_TEST_SYSCTL_VALUES
case "$1" in
  -n)
    awk -F= -v k="$2" '$1==k {print $2; found=1; exit} END {if (!found) exit 1}' "$file" ;;
  -w)
    pair=$2; key=${pair%%=*}; value=${pair#*=}
    [ "${SS_TEST_FAIL_KEY:-}" != "$key" ] || exit 1
    tmp="$file.$$"
    awk -F= -v k="$key" -v v="$value" 'BEGIN{done=0} $1==k {print k "=" v; done=1; next} {print} END{if(!done) print k "=" v}' "$file" > "$tmp"
    mv "$tmp" "$file"
    printf '%s\n' "$pair" ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$TMP/bin/uci" "$TMP/bin/sysctl"
export PATH="$TMP/bin:/usr/bin:/bin"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_CONFIG="$CORE/etc/config/stealth-suite"
export STEALTH_SUITE_SYSCTL_BIN=sysctl
export STEALTH_SUITE_TUNABLE_STATE="$TMP/state/tunables.state"
export STEALTH_SUITE_TUNABLE_CONF="$TMP/sysctl.d/99-stealth-suite-managed.conf"
export STEALTH_SUITE_TUNABLE_TMP="$TMP/tmp"
export STEALTH_SUITE_TUNABLE_LOCK="$TMP/tunables.lock"
export SS_TEST_SYSCTL_VALUES="$TMP/sysctl.values"
CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}

run_cli tunables apply > "$TMP/apply.log"
grep -F 'net.ipv4.tcp_syncookies=0' "$TMP/sysctl.values" >/dev/null
grep -F 'net.ipv4.tcp_syncookies|1|0' "$STEALTH_SUITE_TUNABLE_STATE" >/dev/null
grep -F 'net.ipv4.tcp_syncookies=0' "$STEALTH_SUITE_TUNABLE_CONF" >/dev/null

# An administrator-changed value is never overwritten by a disable/restore.
SS_TEST_SYNC_ENABLED=0
SS_TEST_MODULE=1
export SS_TEST_SYNC_ENABLED SS_TEST_MODULE
run_cli tunables apply > "$TMP/disable.log" 2>&1
unset SS_TEST_SYNC_ENABLED SS_TEST_MODULE
[ "$(awk -F= '$1=="net.ipv4.tcp_syncookies" {print $2}' "$TMP/sysctl.values")" = 1 ]
[ ! -s "$STEALTH_SUITE_TUNABLE_STATE" ]
! grep -F 'net.ipv4.tcp_syncookies=' "$STEALTH_SUITE_TUNABLE_CONF" >/dev/null

# A later sysctl failure rolls back earlier runtime writes and persists no partial state.
SS_TEST_SYNC_ENABLED=1
SS_TEST_MODULE=1
SS_TEST_IPV4_ENABLED=1
SS_TEST_FAIL_KEY=net.ipv4.conf.all.accept_redirects
export SS_TEST_SYNC_ENABLED SS_TEST_MODULE SS_TEST_IPV4_ENABLED SS_TEST_FAIL_KEY
run_cli tunables apply > "$TMP/failure.log" 2>&1 && {
    echo 'sysctl transaction unexpectedly succeeded after injected failure' >&2
    exit 1
  }
unset SS_TEST_SYNC_ENABLED SS_TEST_MODULE SS_TEST_IPV4_ENABLED SS_TEST_FAIL_KEY
[ "$(awk -F= '$1=="net.ipv4.tcp_syncookies" {print $2}' "$TMP/sysctl.values")" = 1 ]
[ ! -s "$STEALTH_SUITE_TUNABLE_STATE" ]

# A foreign sysctl file is not replaced.
printf 'administrator-owned\n' > "$STEALTH_SUITE_TUNABLE_CONF"
if run_cli tunables apply >/dev/null 2>&1; then
  echo 'foreign sysctl file was unexpectedly accepted' >&2
  exit 1
fi
grep -Fx 'administrator-owned' "$STEALTH_SUITE_TUNABLE_CONF" >/dev/null

# A bad value and a symlink lock path are rejected before any runtime write.
rm -f "$STEALTH_SUITE_TUNABLE_CONF"
SS_TEST_SYNC_ENABLED=1
SS_TEST_MODULE=1
SS_TEST_SYNC_VALUE=2
export SS_TEST_SYNC_ENABLED SS_TEST_MODULE SS_TEST_SYNC_VALUE
run_cli tunables apply > "$TMP/invalid.log" 2>&1 && {
  echo 'invalid boolean sysctl value was unexpectedly accepted' >&2
  exit 1
}
unset SS_TEST_SYNC_ENABLED SS_TEST_MODULE SS_TEST_SYNC_VALUE
[ "$(awk -F= '$1=="net.ipv4.tcp_syncookies" {print $2}' "$TMP/sysctl.values")" = 1 ]
mkdir -p "$TMP/lock-target"
ln -s "$TMP/lock-target" "$STEALTH_SUITE_TUNABLE_LOCK"
run_cli tunables apply > "$TMP/symlink-lock.log" 2>&1 && {
  echo 'symlink lock path was unexpectedly accepted' >&2
  exit 1
}
[ -d "$TMP/lock-target" ]
[ ! -e "$TMP/lock-target/pid" ]
rm -f "$STEALTH_SUITE_TUNABLE_LOCK"

# Optional conntrack sysctls use the same ownership transaction and bounded validation.
SS_TEST_CONNTRACK_ENABLED=1
export SS_TEST_CONNTRACK_ENABLED
run_cli tunables apply > "$TMP/conntrack.log"
unset SS_TEST_CONNTRACK_ENABLED
[ "$(awk -F= '$1=="net.netfilter.nf_conntrack_max" {print $2}' "$TMP/sysctl.values")" = 8192 ]
grep -F 'net.netfilter.nf_conntrack_max|16384|8192' "$STEALTH_SUITE_TUNABLE_STATE" >/dev/null

# The connection-table maximum is deliberately bounded for low-memory routers.
SS_TEST_CONNTRACK_ENABLED=1
SS_TEST_CONNTRACK_VALUE=65536
export SS_TEST_CONNTRACK_ENABLED SS_TEST_CONNTRACK_VALUE
run_cli tunables apply > "$TMP/conntrack-invalid.log" 2>&1 && {
  echo 'unsafe conntrack maximum unexpectedly accepted' >&2
  exit 1
}
unset SS_TEST_CONNTRACK_ENABLED SS_TEST_CONNTRACK_VALUE

printf 'sysctl tunables allowlist, ownership tracking, restoration, rollback, optional conntrack tuning and collision tests: PASS\n'
# Additional TCP lifecycle controls share the allowlist, ownership journal and rollback path.
SS_TEST_FIN_TIMEOUT_ENABLED=1 SS_TEST_KEEPALIVE_TIME_ENABLED=1 SS_TEST_KEEPALIVE_INTVL_ENABLED=1 SS_TEST_KEEPALIVE_PROBES_ENABLED=1
SS_TEST_FIN_TIMEOUT_VALUE=60 SS_TEST_KEEPALIVE_TIME_VALUE=3600 SS_TEST_KEEPALIVE_INTVL_VALUE=45 SS_TEST_KEEPALIVE_PROBES_VALUE=5
export SS_TEST_FIN_TIMEOUT_ENABLED SS_TEST_KEEPALIVE_TIME_ENABLED SS_TEST_KEEPALIVE_INTVL_ENABLED SS_TEST_KEEPALIVE_PROBES_ENABLED
export SS_TEST_FIN_TIMEOUT_VALUE SS_TEST_KEEPALIVE_TIME_VALUE SS_TEST_KEEPALIVE_INTVL_VALUE SS_TEST_KEEPALIVE_PROBES_VALUE
run_cli tunables apply > "$TMP/tcp-lifecycle.log"
grep -F 'net.ipv4.tcp_fin_timeout=60' "$TMP/sysctl.values" >/dev/null
grep -F 'net.ipv4.tcp_keepalive_time=3600' "$TMP/sysctl.values" >/dev/null
grep -F 'net.ipv4.tcp_keepalive_intvl=45' "$TMP/sysctl.values" >/dev/null
grep -F 'net.ipv4.tcp_keepalive_probes=5' "$TMP/sysctl.values" >/dev/null
grep -F 'net.ipv4.tcp_keepalive_time|7200|3600' "$STEALTH_SUITE_TUNABLE_STATE" >/dev/null
SS_TEST_FIN_TIMEOUT_VALUE=5
export SS_TEST_FIN_TIMEOUT_VALUE
if run_cli tunables apply > "$TMP/tcp-lifecycle-invalid.log" 2>&1; then
  echo 'unsafe TCP FIN timeout unexpectedly accepted' >&2; exit 1
fi
grep -F 'Invalid value for net.ipv4.tcp_fin_timeout' "$TMP/tcp-lifecycle-invalid.log" >/dev/null
unset SS_TEST_FIN_TIMEOUT_ENABLED SS_TEST_KEEPALIVE_TIME_ENABLED SS_TEST_KEEPALIVE_INTVL_ENABLED SS_TEST_KEEPALIVE_PROBES_ENABLED
unset SS_TEST_FIN_TIMEOUT_VALUE SS_TEST_KEEPALIVE_TIME_VALUE SS_TEST_KEEPALIVE_INTVL_VALUE SS_TEST_KEEPALIVE_PROBES_VALUE

