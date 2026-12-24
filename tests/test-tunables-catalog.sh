#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/proc/sys/kernel" "$TMP/proc/sys/vm" "$TMP/proc/sys/net/ipv4" \
  "$TMP/sys/module/nf_conntrack/parameters" "$TMP/sys/class/net/eth0/queues/rx-0" \
  "$TMP/sys/devices/system/cpu/cpu0/cpufreq" "$TMP/sys/devices/system/cpu/cpufreq/ondemand"
printf '0\n' > "$TMP/proc/sys/kernel/panic"
printf '60\n' > "$TMP/proc/sys/vm/swappiness"
printf '1\n' > "$TMP/proc/sys/net/ipv4/tcp_syncookies"
printf '1024\n' > "$TMP/sys/module/nf_conntrack/parameters/hashsize"
printf 'f\n' > "$TMP/sys/class/net/eth0/queues/rx-0/rps_cpus"
printf '580000\n' > "$TMP/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq"
printf '580000\n' > "$TMP/sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq"
printf '580000\n' > "$TMP/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq"
printf 'performance powersave\n' > "$TMP/sys/devices/system/cpu/cpu0/cpufreq/scaling_available_governors"
printf 'ondemand\n' > "$TMP/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"
printf '95\n' > "$TMP/sys/devices/system/cpu/cpufreq/ondemand/up_threshold"
printf 'console=ttyS0 root=/dev/ram0\n' > "$TMP/proc/cmdline"
: > "$TMP/mutations"
cat > "$TMP/bin/sysctl" <<'STUB'
#!/bin/sh
echo "sysctl unexpectedly called: $*" >> "$SS_TEST_MUTATIONS"
exit 90
STUB
chmod +x "$TMP/bin/sysctl"
export PATH="$TMP/bin:/usr/bin:/bin"
export SS_TEST_MUTATIONS="$TMP/mutations"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_CONFIG="$CORE/etc/config/stealth-suite"
export STEALTH_SUITE_SYSCTL_BIN=sysctl
export STEALTH_SUITE_PROC_ROOT="$TMP/proc"
export STEALTH_SUITE_SYS_ROOT="$TMP/sys"
CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}

run_cli tunables catalog all 20 > "$TMP/all.txt"
grep -F 'kernel.panic' "$TMP/all.txt" >/dev/null
grep -F 'vm.swappiness' "$TMP/all.txt" >/dev/null
grep -F 'net.ipv4.tcp_syncookies' "$TMP/all.txt" >/dev/null
grep -F 'module.nf_conntrack.parameters.hashsize' "$TMP/all.txt" >/dev/null
grep -F 'netdev.eth0.queues.rx-0.rps_cpus' "$TMP/all.txt" >/dev/null
grep -F 'kernel.command_line' "$TMP/all.txt" >/dev/null
grep -F 'cpu.cpu0.cpufreq.scaling_cur_freq' "$TMP/all.txt" >/dev/null
grep -F 'cpu.cpu0.cpufreq.scaling_available_governors' "$TMP/all.txt" >/dev/null
grep -F 'cpu.cpufreq.ondemand.up_threshold' "$TMP/all.txt" >/dev/null
grep -F 'cpu-frequency' "$TMP/all.txt" >/dev/null
grep -F 'CPUFreq policies, governors and driver values are observation-only' "$TMP/all.txt" >/dev/null
run_cli tunables catalog cpu 20 > "$TMP/cpu.txt"
grep -F 'cpu.cpu0.cpufreq.scaling_cur_freq' "$TMP/cpu.txt" >/dev/null
! grep -F 'kernel.panic' "$TMP/cpu.txt" >/dev/null
grep -F 'Discovery only: no values were written.' "$TMP/all.txt" >/dev/null
run_cli tunables catalog net.ipv4 20 > "$TMP/net-ipv4.txt"
grep -F 'net.ipv4.tcp_syncookies' "$TMP/net-ipv4.txt" >/dev/null
! grep -F 'kernel.panic' "$TMP/net-ipv4.txt" >/dev/null
if run_cli tunables catalog cpu 20 >/dev/null 2>&1; then
  echo 'CPU-only catalogue unexpectedly failed' >&2; exit 1
fi
if run_cli tunables catalog invalid 20 >/dev/null 2>&1; then
  echo 'invalid catalogue prefix was accepted' >&2; exit 1
fi
if run_cli tunables catalog all 10 >/dev/null 2>&1; then
  echo 'out-of-range catalogue limit was accepted' >&2; exit 1
fi
[ ! -s "$TMP/mutations" ] || { cat "$TMP/mutations" >&2; exit 1; }
[ "$(cat "$TMP/proc/sys/net/ipv4/tcp_syncookies")" = 1 ]
[ "$(cat "$TMP/sys/module/nf_conntrack/parameters/hashsize")" = 1024 ]
[ "$(cat "$TMP/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq")" = 580000 ]
[ "$(cat "$TMP/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor")" = ondemand ]
[ "$(cat "$TMP/sys/devices/system/cpu/cpufreq/ondemand/up_threshold")" = 95 ]
printf 'dynamic tunables catalogue, scope filtering, bounds and read-only guarantees: PASS\n'
