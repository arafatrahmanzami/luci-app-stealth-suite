#!/bin/sh
set -eux
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
BIN="$TMP/bin"
mkdir -p "$BIN" "$TMP/state" "$TMP/runtime"
cat > "$TMP/firewall" <<'UCI'
firewall.lan=zone
firewall.lan.name='lan'
firewall.lan.network='lan'
firewall.lan.input='ACCEPT'
firewall.lan.output='ACCEPT'
firewall.lan.forward='ACCEPT'
firewall.wan=zone
firewall.wan.name='wan'
firewall.wan.network='wan'
firewall.wan.input='REJECT'
firewall.wan.output='ACCEPT'
firewall.wan.forward='REJECT'
firewall.@defaults[0]=defaults
firewall.@defaults[0].flow_offloading='0'
firewall.@defaults[0].flow_offloading_hw='0'
firewall.@zone[0]=zone
firewall.@zone[0].name='guest'
firewall.@zone[0].network='guest'
firewall.@zone[0].input='DROP'
firewall.@zone[0].output='ACCEPT'
firewall.@zone[0].forward='DROP'
UCI
cat > "$BIN/uci" <<'UCI_STUB'
#!/bin/sh
[ "${1:-}" = -q ] && shift
cmd=${1:-}; shift || :
case "$cmd" in
 show) [ "${1:-}" = firewall ] || exit 2; cat "$SS_TEST_FIREWALL" ;;
 get)
  key=$1
  awk -v key="$key" 'index($0,key"=")==1 { v=substr($0,length(key)+2); gsub(/^\047|\047$/,"",v); print v; found=1; exit } END { if (!found) exit 1 }' "$SS_TEST_FIREWALL"
  ;;
 set)
  assignment=$1; key=${assignment%%=*}; value=${assignment#*=}
  awk -v key="$key" 'index($0,key"=")!=1 { print }' "$SS_TEST_FIREWALL" > "$SS_TEST_FIREWALL.tmp"
  case "$key" in firewall.*) case "$value" in zone|forwarding|rule|redirect|nat|include) :;; *) value="'$value'";; esac;; esac
  printf '%s=%s\n' "$key" "$value" >> "$SS_TEST_FIREWALL.tmp"
  mv "$SS_TEST_FIREWALL.tmp" "$SS_TEST_FIREWALL"
  ;;
 add_list)
  assignment=$1; key=${assignment%%=*}; value=${assignment#*=}
  printf "%s='%s'\n" "$key" "$value" >> "$SS_TEST_FIREWALL"
  ;;
 delete)
  key=$1
  awk -v key="$key" 'index($0,key"=")!=1 && index($0,key".")!=1 { print }' "$SS_TEST_FIREWALL" > "$SS_TEST_FIREWALL.tmp"
  mv "$SS_TEST_FIREWALL.tmp" "$SS_TEST_FIREWALL"
  ;;
 changes) [ "${1:-}" = firewall ] || exit 2 ;;
 commit|revert) : ;;
 *) exit 2 ;;
esac
UCI_STUB
cat > "$BIN/fw4" <<'FW4_STUB'
#!/bin/sh
case "$1" in
 check) [ "${SS_TEST_FAIL_CHECK:-0}" = 0 ] ;;
 reload) [ "${SS_TEST_FAIL_RELOAD:-0}" = 0 ] ;;
 *) exit 2 ;;
esac
FW4_STUB
chmod 755 "$BIN/uci" "$BIN/fw4"
export PATH="$BIN:$PATH"
export SS_TEST_FIREWALL="$TMP/firewall"
export STEALTH_SUITE_FW4_MANAGER_UCI_BIN="$BIN/uci"
export STEALTH_SUITE_FW4_MANAGER_FW4_BIN="$BIN/fw4"
export STEALTH_SUITE_FW4_MANAGER_CONFIG="$TMP/firewall"
export STEALTH_SUITE_FW4_MANAGER_STATE_DIR="$TMP/state"
export STEALTH_SUITE_FW4_MANAGER_BACKUP="$TMP/state/firewall.pending.original"
export STEALTH_SUITE_FW4_MANAGER_ACTIVE_BACKUP="$TMP/state/firewall.confirmed.original"
export STEALTH_SUITE_FW4_MANAGER_TMP="$TMP/runtime"
export STEALTH_SUITE_FW4_MANAGER_LOCK="$TMP/lock"
export STEALTH_SUITE_FM_DISABLE_WATCHDOG=1
. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager.sh"
. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager-nat.sh"
. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager-rule.sh"
before=$(cksum "$TMP/firewall")
ss_fm_valid_zone_name guest
! ss_fm_valid_zone_name 'bad.name'
! ss_fm_valid_network_csv 'lan,,wan'
! ss_fm_valid_network_csv 'lan,lan'
ss_fm_valid_network_csv 'lan.10,wwan'
! ss_fm_valid_policy ACCEPTED
! ss_fm_valid_bool yes
# Existing unnamed UCI zone sections such as @zone[0] must remain addressable.
[ "$(ss_fm_zone_section guest)" = '@zone[0]' ]
# Network ownership prevents stealing lan from its existing zone.
! ss_fm_apply zone set guest network=lan >/dev/null 2>&1
# Zone updates are typed, scoped, preflighted and reversible.
ss_fm_apply zone set guest input=REJECT network=guest >/dev/null
[ "$(uci -q get "firewall.@zone[0].input")" = REJECT ]
[ -s "$SS_FM_PENDING" ]
ss_fm_rollback ''
[ "$(uci -q get firewall.@zone[0].input)" = DROP ]
[ "$(cksum "$TMP/firewall")" = "$before" ]
# Zone delete protects built-in zones and can restore a deleted custom zone.
! ss_fm_apply zone delete lan >/dev/null 2>&1
ss_fm_apply zone delete guest >/dev/null
! ss_fm_zone_exists guest
ss_fm_rollback ''
ss_fm_zone_exists guest
# Invalid input and preflight failure must preserve a prior confirmed restore point.
ss_fm_apply zone set guest input=REJECT >/dev/null
ss_fm_confirm ''
active_record_before=$(cksum "$SS_FM_ACTIVE")
active_backup_before=$(cksum "$SS_FM_ACTIVE_BACKUP")
! ss_fm_apply zone set guest unexpected=value >/dev/null 2>&1
[ "$(cksum "$SS_FM_ACTIVE")" = "$active_record_before" ]
[ "$(cksum "$SS_FM_ACTIVE_BACKUP")" = "$active_backup_before" ]
export SS_TEST_FAIL_CHECK=1
! ss_fm_apply zone set guest input=DROP >/dev/null 2>&1
export SS_TEST_FAIL_CHECK=0
[ "$(cksum "$SS_FM_ACTIVE")" = "$active_record_before" ]
[ "$(cksum "$SS_FM_ACTIVE_BACKUP")" = "$active_backup_before" ]
ss_fm_restore ''
# A named forwarding accepts only distinct existing zones.
ss_fm_apply forwarding create guest_to_wan src=guest dest=wan >/dev/null
ss_fm_section_exists ssf_guest_to_wan forwarding
ss_fm_confirm ''
ss_fm_restore ''
! ss_fm_section_exists ssf_guest_to_wan forwarding
# Validation and fw4 failures do not leave partial UCI changes.
before=$(cksum "$TMP/firewall")
! ss_fm_apply zone set guest invalid=value >/dev/null 2>&1
[ "$(cksum "$TMP/firewall")" = "$before" ]
export SS_TEST_FAIL_CHECK=1
! ss_fm_apply zone set guest input=REJECT >/dev/null 2>&1
export SS_TEST_FAIL_CHECK=0
[ "$(cksum "$TMP/firewall")" = "$before" ]
# A failed reload followed by a failed restore reload keeps a retryable journal.
export SS_TEST_FAIL_RELOAD=1
! ss_fm_apply zone set guest input=REJECT >/dev/null 2>&1
export SS_TEST_FAIL_RELOAD=0
[ -s "$SS_FM_PENDING" ] && [ -s "$SS_FM_BACKUP" ]
ss_fm_rollback ''
[ ! -e "$SS_FM_PENDING" ] && [ ! -e "$SS_FM_BACKUP" ]
# A failed reload after restoring the file retains a retryable pending snapshot.
export SS_TEST_FAIL_RELOAD=1
! ss_fm_apply zone set guest input=REJECT >/dev/null 2>&1
export SS_TEST_FAIL_RELOAD=0
[ -s "$SS_FM_PENDING" ] && [ -s "$SS_FM_BACKUP" ]
ss_fm_rollback ''
[ ! -e "$SS_FM_PENDING" ] && [ ! -e "$SS_FM_BACKUP" ]

# Confirmed snapshot remains intact when a later request is invalid or fails preflight.
ss_fm_apply zone set guest input=REJECT >/dev/null
ss_fm_confirm ''
active_record_before=$(cksum "$SS_FM_ACTIVE")
active_backup_before=$(cksum "$SS_FM_ACTIVE_BACKUP")
[ ! -e "$SS_FM_BACKUP" ]
! ss_fm_apply zone set guest unexpected=value >/dev/null 2>&1
[ "$(cksum "$SS_FM_ACTIVE")" = "$active_record_before" ]
[ "$(cksum "$SS_FM_ACTIVE_BACKUP")" = "$active_backup_before" ]
export SS_TEST_FAIL_CHECK=1
! ss_fm_apply zone set guest input=DROP >/dev/null 2>&1
export SS_TEST_FAIL_CHECK=0
[ "$(cksum "$SS_FM_ACTIVE")" = "$active_record_before" ]
[ "$(cksum "$SS_FM_ACTIVE_BACKUP")" = "$active_backup_before" ]
ss_fm_restore ''
[ ! -e "$SS_FM_ACTIVE" ] && [ ! -e "$SS_FM_ACTIVE_BACKUP" ]

# A named forwarding accepts only distinct existing zones and has rollback.
ss_fm_apply forwarding create guest_to_wan src=guest dest=wan >/dev/null
ss_fm_section_exists ssf_guest_to_wan forwarding
ss_fm_confirm ''
ss_fm_apply forwarding set guest_to_wan src=lan dest=wan >/dev/null
[ "$(uci -q get firewall.ssf_guest_to_wan.src)" = lan ]
ss_fm_rollback ''
[ "$(uci -q get firewall.ssf_guest_to_wan.src)" = guest ]
ss_fm_apply forwarding delete guest_to_wan >/dev/null
ss_fm_confirm ''
ss_fm_restore ''
ss_fm_section_exists ssf_guest_to_wan forwarding
ss_fm_apply forwarding delete guest_to_wan >/dev/null
ss_fm_confirm ''

# fw4 DNAT redirect CRUD uses supported redirect keys and strict port/IP validation.
ss_fmn_valid_ipv4 '192.0.2.10'
ss_fmn_valid_ipv6 '2001:db8::10'
ss_fmn_valid_ipv6 '::1'
! ss_fmn_valid_ipv6 '2001:::1'
! ss_fmn_valid_port '70000'
! ss_fmn_valid_port '9000-8000'
ss_fm_apply redirect create web src=wan dest=lan proto=tcp src_dport=443 dest_ip=192.168.1.10 dest_port=8443 reflection=0 >/dev/null
ss_fm_section_exists ssr_web redirect
[ "$(uci -q get firewall.ssr_web.target)" = dnat ]
[ "$(uci -q get firewall.ssr_web.src_dport)" = 443 ]
[ "$(uci -q get firewall.ssr_web.dest_ip)" = 192.168.1.10 ]
ss_fm_confirm ''
active_record_before=$(cksum "$SS_FM_ACTIVE")
active_backup_before=$(cksum "$SS_FM_ACTIVE_BACKUP")
! ss_fm_apply redirect set web src_dport=bad >/dev/null 2>&1
[ "$(cksum "$SS_FM_ACTIVE")" = "$active_record_before" ]
[ "$(cksum "$SS_FM_ACTIVE_BACKUP")" = "$active_backup_before" ]
ss_fm_apply redirect set web src_dport=444 dest_ip=192.168.1.11 >/dev/null
[ "$(uci -q get firewall.ssr_web.src_dport)" = 444 ]
ss_fm_rollback ''
[ "$(uci -q get firewall.ssr_web.src_dport)" = 443 ]
! ss_fm_apply redirect create invalid src=wan proto=icmp src_dport=443 dest_ip=192.168.1.10 >/dev/null 2>&1
! ss_fm_apply redirect create invalid_ip src=wan src_dport=443 dest_ip=999.1.1.1 >/dev/null 2>&1
ss_fm_apply redirect delete web >/dev/null
ss_fm_confirm ''
ss_fm_restore ''
ss_fm_section_exists ssr_web redirect
ss_fm_apply redirect delete web >/dev/null
ss_fm_confirm ''

# fw4 config nat supports per-zone masquerade and fixed SNAT with address/port matches.
ss_fm_apply nat create masquerade src=lan target=masquerade proto=all >/dev/null
ss_fm_section_exists ssn_masquerade nat
[ "$(uci -q get firewall.ssn_masquerade.target)" = masquerade ]
ss_fm_confirm ''
ss_fm_restore ''
! ss_fm_section_exists ssn_masquerade nat
ss_fm_apply nat create fixed src=lan target=snat proto=tcpudp family=4 src_ip=192.168.1.0/24 dest_ip=198.51.100.0/24 src_port=1000-2000 snat_ip=203.0.113.10 snat_port=3000-4000 >/dev/null
ss_fm_section_exists ssn_fixed nat
[ "$(uci -q get firewall.ssn_fixed.snat_ip)" = 203.0.113.10 ]
ss_fm_confirm ''
[ "$(uci -q get firewall.ssn_fixed.snat_port)" = 3000-4000 ]
! ss_fm_apply nat create invalid_snat_port src=lan target=snat proto=tcpudp snat_ip=203.0.113.10 snat_port=70000 >/dev/null 2>&1
active_record_before=$(cksum "$SS_FM_ACTIVE")
active_backup_before=$(cksum "$SS_FM_ACTIVE_BACKUP")
! ss_fm_apply nat set fixed target=masquerade >/dev/null 2>&1
[ "$(cksum "$SS_FM_ACTIVE")" = "$active_record_before" ]
[ "$(cksum "$SS_FM_ACTIVE_BACKUP")" = "$active_backup_before" ]
ss_fm_apply nat set fixed snat_ip=203.0.113.11 >/dev/null
[ "$(uci -q get firewall.ssn_fixed.snat_ip)" = 203.0.113.11 ]
ss_fm_rollback ''
[ "$(uci -q get firewall.ssn_fixed.snat_ip)" = 203.0.113.10 ]
! ss_fm_apply nat create invalid src=lan target=snat proto=tcpudp >/dev/null 2>&1
! ss_fm_apply nat create invalid_port src=lan target=masquerade proto=icmp src_port=53 >/dev/null 2>&1
ss_fm_apply nat delete fixed >/dev/null
ss_fm_confirm ''
ss_fm_restore ''
ss_fm_section_exists ssn_fixed nat
ss_fm_apply nat delete fixed >/dev/null
ss_fm_confirm ''

# fw4 filter rules expose only standard ACCEPT/REJECT/DROP targets and typed selectors.
ss_fm_apply rule create allow_dns src=lan "dest=*" proto=tcpudp dest_port=53 target=ACCEPT >/dev/null
ss_fm_section_exists ssrule_allow_dns rule
[ "$(uci -q get firewall.ssrule_allow_dns.target)" = ACCEPT ]
[ "$(uci -q get firewall.ssrule_allow_dns.proto)" = tcpudp ]
ss_fm_confirm ''
active_record_before=$(cksum "$SS_FM_ACTIVE")
active_backup_before=$(cksum "$SS_FM_ACTIVE_BACKUP")
! ss_fm_apply rule set allow_dns target=MARK set_mark=1 >/dev/null 2>&1
[ "$(cksum "$SS_FM_ACTIVE")" = "$active_record_before" ]
[ "$(cksum "$SS_FM_ACTIVE_BACKUP")" = "$active_backup_before" ]
! ss_fm_apply rule set allow_dns proto=icmp dest_port=53 >/dev/null 2>&1
! ss_fm_apply rule create invalid_port src=lan proto=icmp dest_port=53 target=DROP >/dev/null 2>&1
! ss_fm_apply rule create invalid_family src=lan family=4 proto=udp dest_ip=2001:db8::1 target=DROP >/dev/null 2>&1
! ss_fm_apply rule create invalid_zone src=missing proto=tcp target=DROP >/dev/null 2>&1
ss_fm_apply rule set allow_dns target=DROP dest_port=5353 >/dev/null
[ "$(uci -q get firewall.ssrule_allow_dns.target)" = DROP ]
[ "$(uci -q get firewall.ssrule_allow_dns.dest_port)" = 5353 ]
ss_fm_rollback ''
[ "$(uci -q get firewall.ssrule_allow_dns.target)" = ACCEPT ]
[ "$(uci -q get firewall.ssrule_allow_dns.dest_port)" = 53 ]
ss_fm_apply rule delete allow_dns >/dev/null
! ss_fm_section_exists ssrule_allow_dns rule
ss_fm_rollback ''
ss_fm_section_exists ssrule_allow_dns rule
ss_fm_apply rule delete allow_dns >/dev/null
ss_fm_confirm ''
ss_fm_restore ''
ss_fm_section_exists ssrule_allow_dns rule

ss_fm_apply rule create icmp_reject src=wan family=4 proto=icmp icmp_type=3/3 target=REJECT >/dev/null
ss_fm_section_exists ssrule_icmp_reject rule
[ "$(uci -q get firewall.ssrule_icmp_reject.icmp_type)" = 3/3 ]
ss_fm_rollback ''
! ss_fm_section_exists ssrule_icmp_reject rule

# Flow-offload settings use only the unique fw4 defaults section and share
# the existing snapshot, validation, confirmation, rollback and restore path.
[ "$(ss_fm_defaults_section)" = '@defaults[0]' ]
[ "$(ss_fm_offload_get '@defaults[0]' flow_offloading)" = 0 ]
[ "$(ss_fm_offload_get '@defaults[0]' flow_offloading_hw)" = 0 ]
before=$(cksum "$TMP/firewall")
cp -p "$TMP/firewall" "$TMP/firewall.unique-defaults"
printf 'firewall.extra_defaults=defaults\n' >> "$TMP/firewall"
! ss_fm_apply offload set defaults software=1 >/dev/null 2>&1
mv "$TMP/firewall.unique-defaults" "$TMP/firewall"
! ss_fm_apply offload set defaults hardware=1 >/dev/null 2>&1
! ss_fm_apply offload set defaults software=2 >/dev/null 2>&1
! ss_fm_apply offload set defaults software=1 software=0 >/dev/null 2>&1
! ss_fm_apply offload set defaults arbitrary=1 >/dev/null 2>&1
[ "$(cksum "$TMP/firewall")" = "$before" ]
ss_fm_apply offload set defaults software=1 hardware=0 >/dev/null
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading')" = 1 ]
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading_hw')" = 0 ]
[ -s "$SS_FM_PENDING" ]
ss_fm_rollback ''
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading')" = 0 ]
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading_hw')" = 0 ]
ss_fm_apply offload set defaults software=1 hardware=0 >/dev/null
ss_fm_confirm ''
ss_fm_apply offload set defaults hardware=1 >/dev/null
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading')" = 1 ]
ss_fm_status | grep -F 'Flow offload UCI request: software=1 hardware=1' >/dev/null
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading_hw')" = 1 ]
ss_fm_offload_status | grep -F 'software=1 hardware=1' >/dev/null
ss_fm_rollback ''
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading')" = 1 ]
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading_hw')" = 0 ]
ss_fm_apply offload set defaults hardware=1 >/dev/null
ss_fm_confirm ''
before=$(cksum "$TMP/firewall")
! ss_fm_apply offload set defaults software=0 >/dev/null 2>&1
[ "$(cksum "$TMP/firewall")" = "$before" ]
ss_fm_apply offload set defaults software=0 hardware=0 >/dev/null
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading')" = 0 ]
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading_hw')" = 0 ]
ss_fm_rollback ''
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading')" = 1 ]
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading_hw')" = 1 ]
ss_fm_restore ''
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading')" = 1 ]
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading_hw')" = 0 ]
# Exercise the public subcommand dispatcher, not just its internal apply function.
# The dispatcher must remove only its own subcommand and preserve action/ID/fields.
ss_fm_dispatch offload set defaults software=0 hardware=0 >/dev/null
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading')" = 0 ]
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading_hw')" = 0 ]
! ss_fm_dispatch confirm definitely-wrong-token >/dev/null 2>&1
[ -s "$SS_FM_PENDING" ]
ss_fm_dispatch rollback >/dev/null
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading')" = 1 ]
[ "$(uci -q get 'firewall.@defaults[0].flow_offloading_hw')" = 0 ]
# An administrator edit after apply is preserved; the rollback journal remains.
ss_fm_apply zone set guest input=REJECT >/dev/null
printf "firewall.admin_note='manual-change'\n" >> "$SS_TEST_FIREWALL"
! ss_fm_rollback '' >/dev/null 2>&1
grep -F "firewall.admin_note='manual-change'" "$SS_TEST_FIREWALL" >/dev/null
[ -s "$SS_FM_PENDING" ] && [ -s "$SS_FM_BACKUP" ]

echo 'fw4 manager zones, forwardings, DNAT redirects, SNAT/masquerade, validation, rollback and drift tests: PASS'
