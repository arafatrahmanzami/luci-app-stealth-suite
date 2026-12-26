#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/init.d" "$tmp/etc/smartdns" "$tmp/etc/config" "$tmp/var/etc/smartdns" "$tmp/data" "$tmp/cache" "$tmp/run" "$tmp/crontabs"
: > "$tmp/etc/config/dhcp"
cat > "$tmp/etc/smartdns/custom.conf" <<'USER_CONF'
# administrator-owned SmartDNS settings; must survive every operation
speed-check-mode none
log-level error
USER_CONF

# The adapter intentionally recognizes this OpenWrt init integration rather
# than every SmartDNS binary or arbitrary config layout.
cat > "$tmp/init.d/smartdns" <<'SMARTDNS_INIT'
#!/bin/sh
# SMARTDNS_CONF_DIR="/etc/smartdns"
# SMARTDNS_VAR_CONF_DIR="/var/etc/smartdns"
# CUSTOM_CONF="$SMARTDNS_CONF_DIR/custom.conf"
# echo "conf-file $CUSTOM_CONF"
case "$1" in
  enabled) exit 0;;
  restart)
    [ ! -f "$TEST_FAIL_SMARTDNS_RESTART" ] || exit 1
    [ -f "$TEST_SMARTDNS_CUSTOM" ] || exit 1
    {
      printf 'server-name stealth-test\n'
      printf 'conf-file %s\n' "$TEST_SMARTDNS_CUSTOM"
    } > "$TEST_SMARTDNS_ACTIVE_CONF" || exit 1
    exit 0
    ;;
  *) exit 0;;
esac
SMARTDNS_INIT
chmod +x "$tmp/init.d/smartdns"

cat > "$tmp/bin/smartdns" <<'SMARTDNS_BIN'
#!/bin/sh
case "$1" in -v) printf 'smartdns test build\n';; esac
SMARTDNS_BIN
chmod +x "$tmp/bin/smartdns"

cat > "$tmp/bin/uci" <<'MOCK_UCI'
#!/bin/sh
case "$*" in
  "-q get stealth-adblock.main.resolver") cat "$TEST_RESOLVER_FILE" 2>/dev/null || printf 'smartdns\n';;
  "-q get stealth-adblock.main.enabled") cat "$TEST_ENABLED_FILE" 2>/dev/null || printf '0\n';;
  "-q get stealth-adblock.main.paused") printf '0\n';;
  "-q get stealth-adblock.main.refresh_interval") printf '28800\n';;
  "-q get stealth-adblock.main.refresh_on_boot") printf '1\n';;
  "-q get stealth-adblock.main.boot_delay") printf '20\n';;
  "-q get stealth-adblock.main.timeout") printf '30\n';;
  "-q get stealth-adblock.main.retries") printf '1\n';;
  "-q get stealth-adblock.main.max_sources") printf '32\n';;
  "-q get stealth-adblock.main.max_source_bytes") printf '4194304\n';;
  "-q get stealth-adblock.main.max_total_bytes") printf '8388608\n';;
  "-q get stealth-adblock.main.max_entries") printf '250000\n';;
  "-q get stealth-adblock.main.min_valid_entries") printf '1\n';;
  "-q get stealth-adblock.main.block_ipv6") cat "$TEST_BLOCK_IPV6_FILE" 2>/dev/null || printf '1\n';;
  "-q get stealth-adblock.main.require_wan") printf '0\n';;
  "-q show smartdns") printf 'smartdns.@smartdns[0]=smartdns\n';;
  "-q get smartdns.@smartdns[0].enabled") printf '1\n';;
  "-q get smartdns.@smartdns[0].port") printf '53\n';;
  "-q get smartdns.@smartdns[0].auto_set_dnsmasq") printf '1\n';;
  "-q get smartdns.@smartdns[0].ipv6_server")
    if [ -f "$TEST_SMARTDNS_IPV6_DISABLED_FILE" ]; then printf '0\n'; else printf '1\n'; fi;;
  "-q get dhcp.@dnsmasq[0].port") printf '0\n';;
  "-q get dhcp.lan.ra")
    if [ -f "$TEST_ODHCPD_RELAY_FILE" ]; then printf 'relay\n';
    elif [ -f "$TEST_ODHCPD_IPV6_OFF_FILE" ]; then printf 'disabled\n';
    else printf 'server\n'; fi;;
  "-q get dhcp.lan.ra_dns") printf '1\n';;
  "-q get dhcp.lan.dhcpv6") if [ -f "$TEST_ODHCPD_IPV6_OFF_FILE" ]; then printf 'disabled\n'; else printf 'server\n'; fi;;
  "-q get dhcp.lan.dns_service") printf '1\n';;
  "-q get dhcp.lan.dns") cat "$TEST_DHCP_IPV6_DNS_FILE" 2>/dev/null || :;;
  "-q get network.lan.ipaddr") printf '192.168.11.1\n';;
  "-q get dhcp.lan.dhcp_option") cat "$TEST_DHCP_DNS_OPTION_FILE" 2>/dev/null || :;;
  "-q show dhcp") printf 'dhcp.@dnsmasq[0]=dnsmasq\n';;
  "-q set stealth-adblock.main.enabled=1") printf '1\n' > "$TEST_ENABLED_FILE";;
  "-q set stealth-adblock.main.enabled=0") printf '0\n' > "$TEST_ENABLED_FILE";;
  "-q set stealth-adblock.main.paused=0"|"-q set stealth-adblock.main.paused=1") :;;
  "-q commit stealth-adblock") :;;
  *) echo "unexpected uci invocation: $*" >&2; exit 2;;
esac
MOCK_UCI
chmod +x "$tmp/bin/uci"

cat > "$tmp/bin/pidof" <<'PIDOF'
#!/bin/sh
[ "$1" = smartdns ] && { printf '123\n'; exit 0; }
exit 1
PIDOF
chmod +x "$tmp/bin/pidof"

cat > "$tmp/bin/curl" <<'MOCK_CURL'
#!/bin/sh
out=''
while [ "$#" -gt 0 ]; do
  case "$1" in -o) shift; out=$1;; esac
  shift
done
[ -n "$out" ] || exit 2
cp "$TEST_FEED_FILE" "$out"
MOCK_CURL
chmod +x "$tmp/bin/curl"

cat > "$tmp/lib-functions.sh" <<'MOCK_UCI_FUNCTIONS'
config_load() { return 0; }
config_foreach() { "$1" source_test; }
config_get() {
  var=$1; section=$2; option=$3; default=$4
  case "$option" in
    name) value='Mock feed';;
    url) value='https://feed.invalid/mock.txt';;
    action) value=block;;
    enabled) value=1;;
    timeout|retries|sha256) value='';;
    *) value=$default;;
  esac
  eval "$var=\$value"
}
MOCK_UCI_FUNCTIONS

export PATH="$tmp/bin:$PATH"
export TEST_ENABLED_FILE="$tmp/enabled"
export TEST_RESOLVER_FILE="$tmp/resolver"
export TEST_DHCP_DNS_OPTION_FILE="$tmp/dhcp-option"
export TEST_DHCP_IPV6_DNS_FILE="$tmp/dhcp-ipv6-dns"
export TEST_SMARTDNS_IPV6_DISABLED_FILE="$tmp/smartdns-ipv6-disabled"
export TEST_ODHCPD_RELAY_FILE="$tmp/odhcpd-relay"
export TEST_ODHCPD_IPV6_OFF_FILE="$tmp/odhcpd-ipv6-off"
export TEST_BLOCK_IPV6_FILE="$tmp/block-ipv6"
export TEST_FAIL_SMARTDNS_RESTART="$tmp/fail-smartdns-restart"
export TEST_SMARTDNS_CUSTOM="$tmp/etc/smartdns/custom.conf"
export TEST_SMARTDNS_ACTIVE_CONF="$tmp/var/etc/smartdns/smartdns.conf"
export TEST_FEED_FILE="$tmp/feed.txt"
export STEALTH_ADBLOCK_DATA_DIR="$tmp/data"
export STEALTH_ADBLOCK_DHCP_CONFIG="$tmp/etc/config/dhcp"
export STEALTH_ADBLOCK_CACHE_DIR="$tmp/cache"
export STEALTH_ADBLOCK_RUNTIME_DIR="$tmp/run"
export STEALTH_ADBLOCK_CRONTAB="$tmp/crontabs/root"
export STEALTH_ADBLOCK_LIB_DIR="$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock"
export STEALTH_ADBLOCK_UCI_FUNCTIONS="$tmp/lib-functions.sh"
export STEALTH_ADBLOCK_SMARTDNS_INIT="$tmp/init.d/smartdns"
export STEALTH_ADBLOCK_SMARTDNS_BIN="$tmp/bin/smartdns"
export STEALTH_ADBLOCK_SMARTDNS_ETC="$tmp/etc/smartdns"
export STEALTH_ADBLOCK_SMARTDNS_CUSTOM="$tmp/etc/smartdns/custom.conf"
export STEALTH_ADBLOCK_SMARTDNS_ACTIVE_CONF="$tmp/var/etc/smartdns/smartdns.conf"
printf '0\n' > "$TEST_ENABLED_FILE"
printf 'smartdns\n' > "$TEST_RESOLVER_FILE"
printf '6,192.168.11.1\n' > "$TEST_DHCP_DNS_OPTION_FILE"
printf '1\n' > "$TEST_BLOCK_IPV6_FILE"
printf 'ads.smartdns.test\ntracker.smartdns.test\nparent.smartdns.test\n' > "$TEST_FEED_FILE"
# A normalized cache lets enable exercise the apply path without a download.
printf 'B ads.smartdns.test\nB tracker.smartdns.test\nB parent.smartdns.test\n' > "$tmp/cache/source_test.rules"
chmod 600 "$tmp/cache/source_test.rules"
printf 'server-name stealth-test\nconf-file %s\n' "$TEST_SMARTDNS_CUSTOM" > "$TEST_SMARTDNS_ACTIVE_CONF"

CLI="$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock"
run_cli() { if [ -n "${TEST_SHELL:-}" ]; then $TEST_SHELL "$CLI" "$@"; else "$CLI" "$@"; fi; }

# Auto mode may select the supported SmartDNS path only after verifying the
# package integration has handed client DNS to SmartDNS through DHCP.
printf 'auto\n' > "$TEST_RESOLVER_FILE"
run_cli status > "$tmp/auto-status.out"
grep -Fx 'resolver_detected=smartdns' "$tmp/auto-status.out" >/dev/null
grep -Fx 'smartdns_ipv6_handoff=verified' "$tmp/auto-status.out" >/dev/null
grep -Fx 'cname_target_filtering=not-implemented' "$tmp/auto-status.out" >/dev/null
grep -Fx 'cname_target_verification=not-supported-by-current-adapter' "$tmp/auto-status.out" >/dev/null
grep -F 'does not verify inline upstream CNAME targets' "$tmp/auto-status.out" >/dev/null
run_cli detect > "$tmp/detect.out"
grep -Fx 'smartdns_adapter=available' "$tmp/detect.out" >/dev/null
grep -Fx 'smartdns_runtime=running' "$tmp/detect.out" >/dev/null
grep -Fx 'smartdns_ipv6_handoff=verified' "$tmp/detect.out" >/dev/null
# A process name may be supplied as an absolute executable path; pidof must
# still receive the process basename. Also refuse custom IPv6 DNS servers
# that could cause RA/DHCPv6 clients to bypass the filtering resolver.
printf '2001:4860:4860::8888\n' > "$TEST_DHCP_IPV6_DNS_FILE"
run_cli status > "$tmp/custom-ipv6-dns.out" 2>&1
if grep -Fx 'resolver_detected=smartdns' "$tmp/custom-ipv6-dns.out" >/dev/null; then
  echo 'SmartDNS auto mode incorrectly accepted explicit custom IPv6 DNS servers' >&2
  exit 1
fi
: > "$TEST_DHCP_IPV6_DNS_FILE"
# Refuse an IPv6 DNS handoff when SmartDNS itself is configured not to listen on IPv6.
touch "$TEST_SMARTDNS_IPV6_DISABLED_FILE"
run_cli status > "$tmp/ipv6-disabled.out" 2>&1
if grep -Fx 'resolver_detected=smartdns' "$tmp/ipv6-disabled.out" >/dev/null; then
  echo 'SmartDNS auto mode incorrectly accepted advertised IPv6 DNS while SmartDNS IPv6 listening is disabled' >&2
  exit 1
fi
rm -f "$TEST_SMARTDNS_IPV6_DISABLED_FILE"
# Relay-mode odhcpd may hand out upstream IPv6 DNS and is not accepted as a
# verified SmartDNS network-wide handoff.
touch "$TEST_ODHCPD_RELAY_FILE"
run_cli status > "$tmp/ipv6-relay.out" 2>&1
if grep -Fx 'resolver_detected=smartdns' "$tmp/ipv6-relay.out" >/dev/null; then
  echo 'SmartDNS auto mode incorrectly accepted odhcpd relay mode' >&2
  exit 1
fi
rm -f "$TEST_ODHCPD_RELAY_FILE"
# An IPv4-only handoff remains usable, but status must not claim that IPv6
# clients receive the router resolver when neither RA nor DHCPv6 DNS is active.
touch "$TEST_ODHCPD_IPV6_OFF_FILE"
run_cli status > "$tmp/ipv6-not-advertised.out"
grep -Fx 'resolver_detected=smartdns' "$tmp/ipv6-not-advertised.out" >/dev/null
grep -Fx 'smartdns_ipv6_handoff=not-advertised' "$tmp/ipv6-not-advertised.out" >/dev/null
rm -f "$TEST_ODHCPD_IPV6_OFF_FILE"
# Refuse a SmartDNS instance that is not actually advertised by the standard
# OpenWrt DHCP integration.
: > "$TEST_DHCP_DNS_OPTION_FILE"
run_cli status > "$tmp/no-dhcp-status.out" 2>&1
if grep -Fx 'resolver_detected=smartdns' "$tmp/no-dhcp-status.out" >/dev/null; then
  echo 'SmartDNS auto mode incorrectly accepted missing DHCP DNS advertisement' >&2
  exit 1
fi
grep -Fx 'resolver_detected=unsupported-or-ambiguous' "$tmp/no-dhcp-status.out" >/dev/null
printf '6,192.168.11.1\n' > "$TEST_DHCP_DNS_OPTION_FILE"
printf 'smartdns\n' > "$TEST_RESOLVER_FILE"
run_cli enable > "$tmp/enable.out"
[ "$(cat "$TEST_ENABLED_FILE")" = 1 ]
grep -Fx 'address /ads.smartdns.test/#' "$TEST_SMARTDNS_CUSTOM" >/dev/null
grep -Fx 'address /tracker.smartdns.test/#' "$TEST_SMARTDNS_CUSTOM" >/dev/null
grep -F 'speed-check-mode none' "$TEST_SMARTDNS_CUSTOM" >/dev/null
# SmartDNS's #4 form leaves AAAA resolution untouched when IPv6 blocking is off.
printf '0\n' > "$TEST_BLOCK_IPV6_FILE"
run_cli apply > "$tmp/ipv4-only.out"
grep -Fx 'address /ads.smartdns.test/#4' "$TEST_SMARTDNS_CUSTOM" >/dev/null
printf '1\n' > "$TEST_BLOCK_IPV6_FILE"
run_cli apply > "$tmp/dual-stack.out"
grep -Fx 'address /ads.smartdns.test/#' "$TEST_SMARTDNS_CUSTOM" >/dev/null
grep -Fx '# BEGIN STEALTH-ADBLOCK MANAGED' "$TEST_SMARTDNS_CUSTOM" >/dev/null
grep -Fx '# END STEALTH-ADBLOCK MANAGED' "$TEST_SMARTDNS_CUSTOM" >/dev/null
grep -Fx "conf-file $TEST_SMARTDNS_CUSTOM" "$TEST_SMARTDNS_ACTIVE_CONF" >/dev/null

# Allow entries compile to SmartDNS's documented '-' pass-through rule.
run_cli rule add allow ads.smartdns.test >/dev/null
grep -Fx 'address /ads.smartdns.test/-' "$TEST_SMARTDNS_CUSTOM" >/dev/null
[ "$(cat "$tmp/data/previous-kind")" = smartdns ]
cp "$TEST_SMARTDNS_CUSTOM" "$tmp/after-allow.conf"
run_cli rollback > "$tmp/rollback.out"
grep -Fx 'address /ads.smartdns.test/#' "$TEST_SMARTDNS_CUSTOM" >/dev/null
! grep -Fx 'address /ads.smartdns.test/-' "$TEST_SMARTDNS_CUSTOM" >/dev/null

# SmartDNS's suffix ignore flag can mask a more-specific block. Reject that
# unrepresentable allow-parent/block-child policy instead of silently allowing it.
run_cli rule add allow parent.smartdns.test >/dev/null
cp "$TEST_SMARTDNS_CUSTOM" "$tmp/before-nested.conf"
if run_cli rule add block child.parent.smartdns.test > "$tmp/nested.out" 2>&1; then
  echo 'SmartDNS unexpectedly accepted allow-parent/block-child policy with ambiguous suffix semantics' >&2
  exit 1
fi
cmp -s "$TEST_SMARTDNS_CUSTOM" "$tmp/before-nested.conf"
grep -F 'cannot safely represent an allowed parent domain' "$tmp/nested.out" >/dev/null
run_cli rule remove allow parent.smartdns.test >/dev/null
# A more-specific allow below a blocked parent is representable and should
# produce the native SmartDNS pass-through rule for that child.
run_cli rule add allow child.parent.smartdns.test >/dev/null
grep -Fx 'address /child.parent.smartdns.test/-' "$TEST_SMARTDNS_CUSTOM" >/dev/null
run_cli rule remove allow child.parent.smartdns.test >/dev/null

# A failed SmartDNS restart must restore the previous custom.conf and local rules.
cp "$TEST_SMARTDNS_CUSTOM" "$tmp/pre-failure.conf"
cp "$tmp/data/local.block" "$tmp/local-block-before-failure"
touch "$TEST_FAIL_SMARTDNS_RESTART"
if run_cli rule add block failed.smartdns.test > "$tmp/failure.out" 2>&1; then
  echo 'rule update unexpectedly succeeded despite SmartDNS restart failure' >&2
  exit 1
fi
cmp -s "$TEST_SMARTDNS_CUSTOM" "$tmp/pre-failure.conf"
cmp -s "$tmp/data/local.block" "$tmp/local-block-before-failure"
rm -f "$TEST_FAIL_SMARTDNS_RESTART"

# Disabling removes only the marked block and leaves administrator-owned rules.
run_cli disable > "$tmp/disable.out"
[ "$(cat "$TEST_ENABLED_FILE")" = 0 ]
! grep -F '# BEGIN STEALTH-ADBLOCK MANAGED' "$TEST_SMARTDNS_CUSTOM" >/dev/null
grep -F 'speed-check-mode none' "$TEST_SMARTDNS_CUSTOM" >/dev/null
grep -F 'log-level error' "$TEST_SMARTDNS_CUSTOM" >/dev/null
[ ! -f "$tmp/data/active-resolver" ]

# Re-enable, then ensure malformed/duplicate managed markers are not edited.
run_cli enable > "$tmp/re-enable.out"
cp "$TEST_SMARTDNS_CUSTOM" "$tmp/clean-active.conf"
cat >> "$TEST_SMARTDNS_CUSTOM" <<'BAD_MARKERS'
# BEGIN STEALTH-ADBLOCK MANAGED
# BEGIN STEALTH-ADBLOCK MANAGED
# END STEALTH-ADBLOCK MANAGED
BAD_MARKERS
cp "$TEST_SMARTDNS_CUSTOM" "$tmp/malformed.conf"
if run_cli disable > "$tmp/malformed.out" 2>&1; then
  echo 'disable unexpectedly accepted malformed SmartDNS markers' >&2
  exit 1
fi
cmp -s "$TEST_SMARTDNS_CUSTOM" "$tmp/malformed.conf"

# A failed disable restart restores the exact active file and leaves the UCI
# enabled state unchanged.
cp "$tmp/clean-active.conf" "$TEST_SMARTDNS_CUSTOM"
touch "$TEST_FAIL_SMARTDNS_RESTART"
if run_cli disable > "$tmp/failed-disable.out" 2>&1; then
  echo 'SmartDNS disable unexpectedly succeeded despite restart failure' >&2
  exit 1
fi
cmp -s "$TEST_SMARTDNS_CUSTOM" "$tmp/clean-active.conf"
[ "$(cat "$TEST_ENABLED_FILE")" = 1 ]
rm -f "$TEST_FAIL_SMARTDNS_RESTART"
run_cli disable > "$tmp/final-disable.out"
[ "$(cat "$TEST_ENABLED_FILE")" = 0 ]
! grep -F '# BEGIN STEALTH-ADBLOCK MANAGED' "$TEST_SMARTDNS_CUSTOM" >/dev/null

printf 'SmartDNS adapter lifecycle, feed rules, exception handling, rollback and disable: PASS\n'
