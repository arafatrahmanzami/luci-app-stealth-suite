#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin"
cat > "$TMP/bin/uci" <<'STUB'
#!/bin/sh
case "$*" in
  "-q get stealth-suite.tunables.enabled") printf '%s\n' "${SS_TEST_MODULE_ENABLED:-0}" ;;
  "-q show stealth-suite")
    for section in ${SS_TEST_SECTIONS:-}; do printf 'stealth-suite.%s=interface_tunable\n' "$section"; done
    ;;
  "-q get stealth-suite.lan_rp.enabled") printf '%s\n' "${SS_TEST_ROW_ENABLED:-0}" ;;
  *) exit 2 ;;
esac
STUB
cat > "$TMP/bin/stealth-suite" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_CALLS"
STUB
chmod +x "$TMP/bin/uci" "$TMP/bin/stealth-suite"
export PATH="$TMP/bin:/usr/bin:/bin"
export STEALTH_SUITE_TUNABLE_HOTPLUG_CLI="$TMP/bin/stealth-suite"
export SS_TEST_CALLS="$TMP/calls"

HOOK="$ROOT/packages/stealth-suite-core/files/etc/hotplug.d/iface/96-stealth-suite-tunables"
run_hook() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$HOOK"; else "$HOOK"; fi
}
wait_for_call() {
  n=0
  while [ "$n" -lt 10 ]; do
    [ -s "$SS_TEST_CALLS" ] && return 0
    n=$((n + 1))
    sleep 1
  done
  return 1
}

STEALTH_SUITE_TUNABLE_STATE="$TMP/tunables.state"
export STEALTH_SUITE_TUNABLE_STATE
ACTION=ifdown; export ACTION
run_hook
[ ! -e "$SS_TEST_CALLS" ]

ACTION=ifup
SS_TEST_MODULE_ENABLED=0
SS_TEST_SECTIONS=lan_rp
SS_TEST_ROW_ENABLED=1
export ACTION SS_TEST_MODULE_ENABLED SS_TEST_SECTIONS SS_TEST_ROW_ENABLED
run_hook
[ ! -e "$SS_TEST_CALLS" ]

SS_TEST_MODULE_ENABLED=1
export SS_TEST_MODULE_ENABLED
SS_TEST_SECTIONS=
export SS_TEST_SECTIONS
run_hook
[ ! -e "$SS_TEST_CALLS" ]

SS_TEST_SECTIONS=lan_rp
SS_TEST_ROW_ENABLED=0
export SS_TEST_SECTIONS SS_TEST_ROW_ENABLED
run_hook
[ ! -e "$SS_TEST_CALLS" ]

SS_TEST_ROW_ENABLED=1
export SS_TEST_ROW_ENABLED
run_hook
wait_for_call
grep -Fx 'tunables apply-runtime' "$SS_TEST_CALLS" >/dev/null

: > "$SS_TEST_CALLS"
ACTION=ifupdate
export ACTION
run_hook
wait_for_call
[ "$(wc -l < "$SS_TEST_CALLS")" -eq 1 ]

# A restore can leave an original-value record only when an interface has
# disappeared. The module and rows are disabled, but ifup must still retire
# that deferred record safely when the device returns.
: > "$SS_TEST_CALLS"
printf 'net/ipv4/conf/br-lan/rp_filter|0|1\n' > "$STEALTH_SUITE_TUNABLE_STATE"
SS_TEST_MODULE_ENABLED=0
SS_TEST_SECTIONS=
SS_TEST_ROW_ENABLED=0
export SS_TEST_MODULE_ENABLED SS_TEST_SECTIONS SS_TEST_ROW_ENABLED
ACTION=ifup
export ACTION
run_hook
wait_for_call
grep -Fx 'tunables apply-runtime' "$SS_TEST_CALLS" >/dev/null
rm -f "$STEALTH_SUITE_TUNABLE_STATE"

printf 'per-interface tunables hotplug is event-driven, opt-in and retires deferred restore state: PASS\n'
