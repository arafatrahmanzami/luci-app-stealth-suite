#!/bin/sh
set -eux
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/state"
cat > "$TMP/bin/uci" <<'UCI'
#!/bin/sh
[ "$1" = "-q" ] && shift
command=$1
shift
case "$command" in
  show)
    case "$1" in
      stealth-suite)
        if [ "$TEST_MANY_GROUPS" = 1 ]; then
          i=1
          while [ "$i" -le 33 ]; do
            printf 'stealth-suite.group%s=presence_anchor\n' "$i"
            i=$((i + 1))
          done
        else
          printf '%s\n' 'stealth-suite.home=presence_anchor' 'stealth-suite.allhome=presence_anchor' 'stealth-suite.observed=presence_anchor'
        fi
        ;;
      stealth-suite.home)
        if [ "$TEST_MANY_MEMBERS" = 1 ]; then
          i=1
          while [ "$i" -le 65 ]; do
            printf "stealth-suite.home.members='aa:bb:cc:dd:ee:%02d'\n" "$i"
            i=$((i + 1))
          done
        else
          printf '%s\n' "stealth-suite.home.members='aa:bb:cc:dd:ee:01'"
        fi
        ;;
      stealth-suite.allhome)
        printf '%s\n' "stealth-suite.allhome.members='aa:bb:cc:dd:ee:01'" "stealth-suite.allhome.members='bb:cc:dd:ee:ff:02'"
        ;;
      stealth-suite.observed)
        printf '%s\n' "stealth-suite.observed.members='cc:dd:ee:ff:00:03'"
        ;;
      *) exit 2 ;;
    esac
    ;;
  get)
    case "$1" in
      stealth-suite.home.enabled) echo 1 ;;
      stealth-suite.home.name) echo 'Home devices' ;;
      stealth-suite.home.match) echo any ;;
      stealth-suite.home.confidence) echo wifi ;;
      stealth-suite.home.grace_seconds) echo 60 ;;
      stealth-suite.home.schedule_enabled) echo "$TEST_HOME_SCHEDULE" ;;
      stealth-suite.home.schedule_start) echo "$TEST_HOME_START" ;;
      stealth-suite.home.schedule_end) echo "$TEST_HOME_END" ;;
      stealth-suite.home.override) echo "$TEST_HOME_OVERRIDE" ;;
      stealth-suite.allhome.enabled) echo 1 ;;
      stealth-suite.allhome.name) echo 'All home devices' ;;
      stealth-suite.allhome.match) echo all ;;
      stealth-suite.allhome.confidence) echo wifi ;;
      stealth-suite.allhome.grace_seconds) echo 60 ;;
      stealth-suite.allhome.schedule_enabled) echo 0 ;;
      stealth-suite.allhome.override) echo auto ;;
      stealth-suite.observed.enabled) echo 1 ;;
      stealth-suite.observed.name) echo 'Observed device' ;;
      stealth-suite.observed.match) echo any ;;
      stealth-suite.observed.confidence) echo observed ;;
      stealth-suite.observed.grace_seconds) echo 0 ;;
      stealth-suite.observed.schedule_enabled) echo 0 ;;
      stealth-suite.observed.override) echo auto ;;
      *) exit 2 ;;
    esac
    ;;
  *) exit 2 ;;
esac
UCI
chmod 755 "$TMP/bin/uci"
export PATH="$TMP/bin:$PATH"
export SS_PRESENCE_UCI_BIN="$TMP/bin/uci"
export SS_PRESENCE_STATE_DIR="$TMP/state"
export TEST_HOME_OVERRIDE=auto
export TEST_HOME_SCHEDULE=0
export TEST_HOME_START=13:00
export TEST_HOME_END=14:00
export TEST_NOW=1000
export TEST_LOCAL=12:00
export TEST_DEVICES_FILE="$TMP/devices.tsv"

. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/presence.sh"

ss_devices() { cat "$TEST_DEVICES_FILE"; }
ss_presence_now_epoch() { printf '%s\n' "$TEST_NOW"; }
ss_presence_local_time() { printf '%s\n' "$TEST_LOCAL"; }

cat > "$TEST_DEVICES_FILE" <<'DEVICES'
MAC	IP addresses	Hostnames	Administrator label	Interfaces	Observed via	Presence confidence	Neighbor states
aa:bb:cc:dd:ee:01	192.0.2.10	phone	Family phone	wlan0	wifi-associated	associated (Wi-Fi)	ASSOCIATED
bb:cc:dd:ee:ff:02	192.0.2.20	tablet	Family tablet	wlan0	wifi-associated	associated (Wi-Fi)	ASSOCIATED
cc:dd:ee:ff:00:03	192.0.2.30	printer	Office printer	br-lan	neighbor-cache	observed; online state unconfirmed	REACHABLE
DEVICES

out=$(ss_presence_evaluate)
printf '%s\n' "$out" | grep -F 'Home devices [home]: present (1/1 members' >/dev/null
printf '%s\n' "$out" | grep -F 'All home devices [allhome]: present (2/2 members' >/dev/null
printf '%s\n' "$out" | grep -F 'Observed device [observed]: present (1/1 members' >/dev/null

# A member missing from an all-expression enters the configured grace state.
TEST_NOW=1010
export TEST_NOW
cat > "$TEST_DEVICES_FILE" <<'DEVICES'
MAC	IP addresses	Hostnames	Administrator label	Interfaces	Observed via	Presence confidence	Neighbor states
aa:bb:cc:dd:ee:01	192.0.2.10	phone	Family phone	wlan0	wifi-associated	associated (Wi-Fi)	ASSOCIATED
DEVICES
out=$(ss_presence_evaluate)
printf '%s\n' "$out" | grep -F 'All home devices [allhome]: grace (1/2 members' >/dev/null
printf '%s\n' "$out" | grep -F 'Home devices [home]: present (1/1 members' >/dev/null

# When Wi-Fi evidence disappears, grace is bounded by last observation time.
TEST_NOW=1020
export TEST_NOW
: > "$TEST_DEVICES_FILE"
out=$(ss_presence_evaluate)
printf '%s\n' "$out" | grep -F 'Home devices [home]: grace (0/1 members' >/dev/null

# Manual overrides are explicit and do not fabricate an observed member count.
TEST_HOME_OVERRIDE=force_absent
export TEST_HOME_OVERRIDE
TEST_NOW=1030
export TEST_NOW
out=$(ss_presence_evaluate)
printf '%s\n' "$out" | grep -F 'Home devices [home]: absent (0/1 members' >/dev/null
printf '%s\n' "$out" | grep -F 'reason=manual_force_absent' >/dev/null

TEST_HOME_OVERRIDE=force_present
export TEST_HOME_OVERRIDE
TEST_NOW=1040
export TEST_NOW
out=$(ss_presence_evaluate)
printf '%s\n' "$out" | grep -F 'Home devices [home]: present (0/1 members' >/dev/null
printf '%s\n' "$out" | grep -F 'reason=manual_force_present' >/dev/null

# Invalid schedule syntax is reported as configuration error, not merely outside-window.
TEST_HOME_OVERRIDE=auto
TEST_HOME_SCHEDULE=1
TEST_HOME_START=25:00
export TEST_HOME_OVERRIDE TEST_HOME_SCHEDULE TEST_HOME_START
out=$(ss_presence_evaluate)
printf '%s\n' "$out" | grep -F 'Home devices [home]: invalid' >/dev/null
TEST_HOME_START=13:00
export TEST_HOME_START

# Outside the local schedule window, schedule state takes precedence over override.
TEST_HOME_SCHEDULE=1
export TEST_HOME_SCHEDULE
out=$(ss_presence_evaluate)
printf '%s\n' "$out" | grep -F 'Home devices [home]: scheduled_outside' >/dev/null

# CPU/memory bounds fail clearly rather than partially overwriting prior state.
TEST_MANY_MEMBERS=1
export TEST_MANY_MEMBERS
out=$(ss_presence_evaluate)
printf '%s\n' "$out" | grep -F 'Home devices [home]: invalid' >/dev/null
TEST_MANY_MEMBERS=0
TEST_MANY_GROUPS=1
export TEST_MANY_MEMBERS TEST_MANY_GROUPS
if ss_presence_evaluate >/dev/null 2>&1; then
  echo "Presence evaluator accepted more than 32 anchor groups" >&2
  exit 1
fi
TEST_MANY_GROUPS=0
export TEST_MANY_GROUPS

history=$(ss_presence_history)
printf '%s\n' "$history" | grep -F 'manual_force_present' >/dev/null
printf '%s\n' "$history" | grep -F 'outside_schedule' >/dev/null
[ "$(wc -l < "$SS_PRESENCE_STATE_DIR/events.log")" -le 128 ]

echo "presence any/all, confidence, grace, schedule, override and bounded history: PASS"
