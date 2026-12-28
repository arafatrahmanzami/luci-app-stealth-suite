#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
export STEALTH_SUITE_CROWDSEC_CONFIG="$TMP/bouncer.yaml"
export STEALTH_SUITE_CROWDSEC_NFT_BIN="$TMP/nft"
export STEALTH_SUITE_CROWDSEC_CLI_BIN="$TMP/cscli"
export SS_TEST_NFT_LOG="$TMP/nft.log"
export SS_TEST_CLI_LOG="$TMP/cscli.log"
export SS_TEST_TMP="$TMP"
mkdir -p "$TMP/bin"
export STEALTH_SUITE_CROWDSEC_JSONFILTER_BIN="$TMP/bin/jsonfilter"

cat > "$STEALTH_SUITE_CROWDSEC_CONFIG" <<'YAML'
mode: nftables
blacklists_ipv4: crowdsec-blacklists
blacklists_ipv6: crowdsec6-blacklists
api_key: deliberately-not-emitted-test-value
nftables:
  ipv4:
    enabled: true
    set-only: true
    table: crowdsec
    chain: crowdsec-chain
  ipv6:
    enabled: true
    set-only: false
    table: crowdsec6
    chain: crowdsec6-chain
YAML

cat > "$TMP/registry.txt" <<'REGISTRY'
-------------------------------------------------------------------------------------------
 NAME                          IP ADDRESS  VALID  LAST API PULL              TYPE  VERSION
-------------------------------------------------------------------------------------------
 fw-edge                       192.0.2.10  ✔️     2026-12-26T11:20:00Z       crowdsec-firewall-bouncer  v0.0.34
 web-edge                      192.0.2.11  ✔️     2026-12-26T11:22:00Z       crowdsec-nginx-bouncer     v1.2.0
-------------------------------------------------------------------------------------------
REGISTRY


cat > "$TMP/bouncer-metrics.json" <<'JSON'
{
  "bouncers": {
    "fw-edge": {
      "": {"processed": {"byte": 10000, "packet": 100}},
      "CAPI": {"dropped": {"byte": 8, "packet": 3}},
      "crowdsec": {"dropped": {"byte": 5, "packet": 2}}
    },
    "web-edge": {
      "": {"processed": {"byte": 99999, "packet": 999}},
      "crowdsec": {"dropped": {"byte": 700, "packet": 70}}
    }
  }
}
JSON

cat > "$TMP/lapi-bouncer-metrics.txt" <<'LAPI'

╭─────────────────────────────────────────────────────────╮
│ Local API Bouncers Metrics                              │
├───────────────────────────────┬──────────────────────┬────────┬──────┤
│ Bouncer                       │ Route                │ Method │ Hits │
├───────────────────────────────┼──────────────────────┼────────┼──────┤
│ private-edge-name             │ /v1/decisions/stream │ GET    │ 25   │
│ private-edge-name             │ /v1/decisions/stream │ HEAD   │ 4    │
│ private-edge-name             │ /v1/heartbeat        │ GET    │ 8    │
╰───────────────────────────────┴──────────────────────┴────────┴──────╯
LAPI

cat > "$TMP/decisions.json" <<'DECISIONS'
[
  {
    "id": 34,
    "decisions": [
      {"scope":"Ip","type":"ban","value":"198.51.100.10","scenario":"crowdsecurity/ssh-bf"},
      {"scope":"range","type":"ban","value":"203.0.113.0/24","scenario":"crowdsecurity/http-probing"},
      {"scope":"ip","type":"captcha","value":"198.51.100.11","scenario":"crowdsecurity/http-bad-user-agent"}
    ]
  },
  {
    "id": 35,
    "decisions": [
      {"scope":"username","type":"ban","value":"private-user"},
      {"scope":"IP","type":"enforce_mfa","value":"private-user"}
    ]
  }
]
DECISIONS


cat > "$STEALTH_SUITE_CROWDSEC_JSONFILTER_BIN" <<'JSONFILTER'
#!/bin/sh
expression=
while [ "$#" -gt 0 ]; do
        case "$1" in
                -i) shift 2 ;;
                -e) expression=$2; shift 2 ;;
                *) shift ;;
        esac
done
case "$expression" in
        '@.bouncers["fw-edge"].*.dropped.byte') printf '8\n5\n' ;;
        '@.bouncers["fw-edge"].*.dropped.packet') printf '3\n2\n' ;;
        '@[*].decisions[*].scope')
                if [ -n "$SS_TEST_CROWDSEC_SCOPE_MISMATCH" ]; then
                        printf 'Ip\nrange\nIp\nusername\n'
                elif [ -n "$SS_TEST_CROWDSEC_EMPTY_DECISIONS" ]; then
                        :
                else
                        printf 'Ip\nrange\nip\nusername\nIP\n'
                fi
                ;;
        '@[*].decisions[*].type')
                if [ -n "$SS_TEST_CROWDSEC_EMPTY_DECISIONS" ]; then
                        :
                else
                        printf 'ban\nban\ncaptcha\nban\nenforce_mfa\n'
                fi
                ;;
        '@[*].id')
                if [ -n "$SS_TEST_CROWDSEC_EMPTY_DECISIONS" ]; then
                        :
                else
                        printf '34\n35\n'
                fi
                ;;
        *) exit 1 ;;
esac
JSONFILTER
chmod 755 "$STEALTH_SUITE_CROWDSEC_JSONFILTER_BIN"

cat > "$STEALTH_SUITE_CROWDSEC_NFT_BIN" <<'NFT'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_NFT_LOG"
case "$*" in
        "list table ip crowdsec"|"list set ip crowdsec crowdsec-blacklists"|"list table ip6 crowdsec6"|"list set ip6 crowdsec6 crowdsec6-blacklists")
                exit 0 ;;
        "list chain ip crowdsec crowdsec-chain")
                if [ -n "$SS_TEST_CROWDSEC_PREFIX_SET_ONLY" ]; then
                        printf 'ip saddr @crowdsec-blacklists-extra counter packets 900 bytes 9000 drop\n'
                elif [ -n "$SS_TEST_CROWDSEC_NO_DROP" ]; then
                        printf 'ip saddr @crowdsec-blacklists counter packets 7 bytes 700 accept\n'
                elif [ -n "$SS_TEST_CROWDSEC_NO_COUNTERS" ]; then
                        printf 'ip saddr @crowdsec-blacklists drop\n'
                else
                        printf 'ip saddr @crowdsec-blacklists counter packets 7 bytes 700 drop comment "managed by CrowdSec"\n'
                        printf 'ip saddr @crowdsec-blacklists counter packets 2 bytes 100 drop\n'
                        printf 'ip saddr @crowdsec-blacklists counter packets 8 bytes 800 accept\n'
                        printf 'ip saddr @crowdsec-blacklists-extra counter packets 999 bytes 9999 drop\n'
                        printf 'ip saddr @unrelated-blacklist counter packets 999 bytes 9999 drop\n'
                fi
                exit 0 ;;
        "list chain ip6 crowdsec6 crowdsec6-chain")
                if [ -n "$SS_TEST_CROWDSEC_PREFIX_SET_ONLY" ]; then
                        printf 'ip6 saddr @crowdsec6-blacklists-extra counter packets 900 bytes 9000 drop\n'
                elif [ -n "$SS_TEST_CROWDSEC_NO_DROP" ]; then
                        printf 'ip6 saddr @crowdsec6-blacklists counter packets 3 bytes 300 accept\n'
                elif [ -n "$SS_TEST_CROWDSEC_NO_COUNTERS" ]; then
                        printf 'ip6 saddr @crowdsec6-blacklists drop\n'
                else
                        printf 'ip6 saddr @crowdsec6-blacklists counter packets 3 bytes 300 drop comment "CrowdSec"\n'
                fi
                exit 0 ;;
        *) exit 2 ;;
esac
NFT
chmod 755 "$STEALTH_SUITE_CROWDSEC_NFT_BIN"

cat > "$STEALTH_SUITE_CROWDSEC_CLI_BIN" <<'CSCLI'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_CLI_LOG"
case "$*" in
        "bouncers list --output human") cat "$SS_TEST_TMP/registry.txt" ;;
        "metrics show bouncers --no-unit --output json") cat "$SS_TEST_TMP/bouncer-metrics.json" ;;
        "metrics show lapi-bouncer --no-unit --output human") cat "$SS_TEST_TMP/lapi-bouncer-metrics.txt" ;;
        "decisions list --no-simu --limit 1000 --output json")
                if [ -n "$SS_TEST_CROWDSEC_DECISION_QUERY_FAIL" ]; then exit 1; fi
                if [ -n "$SS_TEST_CROWDSEC_EMPTY_DECISIONS" ]; then printf '[]\n'; else cat "$SS_TEST_TMP/decisions.json"; fi
                ;;
        *) exit 2 ;;
esac
CSCLI
chmod 755 "$STEALTH_SUITE_CROWDSEC_CLI_BIN"

. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/lib.sh"
. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/capabilities.sh"

ss_package_installed() {
        test_packages=$(env | sed -n 's/^SS_TEST_PACKAGES=//p')
        [ -n "$test_packages" ] || test_packages='crowdsec crowdsec-firewall-bouncer-nftables'
        case " $test_packages " in *" $1 "*) return 0 ;; *) return 1 ;; esac
}
ss_crowdsec_process_state() { printf 'running\n'; }

output=$(ss_crowdsec_inspect)
printf '%s\n' "$output" | grep -Fx 'crowdsec_bouncer_registry=queried' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_firewall_bouncer_registered=1' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_firewall_bouncer_valid_marked=1' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_firewall_bouncer_pull_evidence=timestamp_recorded' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_firewall_bouncer_last_api_pull=2026-12-26T11:20:00Z' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_policy_activity=not_verified' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv4_chain_set_reference=references_configured_set' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv4_drop_counter_status=available' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv4_drop_packets=9' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv4_drop_bytes=800' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv6_drop_counter_status=available' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv6_drop_packets=3' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv6_drop_bytes=300' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_firewall_bouncer_metrics_status=available' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_firewall_bouncer_dropped_bytes=13' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_firewall_bouncer_dropped_packets=5' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_decision_stream_metrics_status=available' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_decision_stream_get_requests=25' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_decision_stream_head_requests=4' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_status=available' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_count=5' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_scope_ip=3' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_scope_range=1' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_scope_other=1' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_type_ban=3' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_type_captcha=1' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_type_throttle=0' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_type_other=1' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_alerts_examined=2' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_alert_limit=1000' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_truncation=below_alert_limit' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_values_emitted=0' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_persisted=0' >/dev/null
! printf '%s\n' "$output" | grep -E '198[.]51[.]100[.]10|203[.]0[.]113|private-user|crowdsecurity/' >/dev/null
! printf '%s\n' "$output" | grep -E 'fw-edge|web-edge|private-edge-name|192[.]0[.]2[.]10' >/dev/null
grep -Fx 'metrics show bouncers --no-unit --output json' "$SS_TEST_CLI_LOG" >/dev/null
grep -Fx 'metrics show lapi-bouncer --no-unit --output human' "$SS_TEST_CLI_LOG" >/dev/null
grep -Fx 'decisions list --no-simu --limit 1000 --output json' "$SS_TEST_CLI_LOG" >/dev/null
! printf '%s\n' "$output" | grep -E 'fw-edge|192\.0\.2\.10|deliberately-not-emitted-test-value|api-key' >/dev/null
grep -Fx 'bouncers list --output human' "$SS_TEST_CLI_LOG" >/dev/null

SS_TEST_CROWDSEC_NO_COUNTERS=1
export SS_TEST_CROWDSEC_NO_COUNTERS
output=$(ss_crowdsec_inspect)
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv4_drop_counter_status=not_instrumented' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv4_drop_packets=unknown' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv6_drop_counter_status=not_instrumented' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv6_drop_bytes=unknown' >/dev/null
unset SS_TEST_CROWDSEC_NO_COUNTERS

SS_TEST_CROWDSEC_NO_DROP=1
export SS_TEST_CROWDSEC_NO_DROP
output=$(ss_crowdsec_inspect)
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv4_drop_counter_status=no_drop_rule' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv4_drop_packets=unknown' >/dev/null
unset SS_TEST_CROWDSEC_NO_DROP

SS_TEST_CROWDSEC_PREFIX_SET_ONLY=1
export SS_TEST_CROWDSEC_PREFIX_SET_ONLY
output=$(ss_crowdsec_inspect)
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv4_chain_set_reference=no_configured_set_reference' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_ipv4_drop_counter_status=no_configured_set_reference' >/dev/null
unset SS_TEST_CROWDSEC_PREFIX_SET_ONLY
SS_TEST_CROWDSEC_EMPTY_DECISIONS=1
export SS_TEST_CROWDSEC_EMPTY_DECISIONS
output=$(ss_crowdsec_inspect)
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_status=available' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_count=0' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_scope_ip=0' >/dev/null
unset SS_TEST_CROWDSEC_EMPTY_DECISIONS
SS_TEST_CROWDSEC_SCOPE_MISMATCH=1
export SS_TEST_CROWDSEC_SCOPE_MISMATCH
output=$(ss_crowdsec_inspect)
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_status=invalid_response_schema' >/dev/null
unset SS_TEST_CROWDSEC_SCOPE_MISMATCH
! grep -E '^(add|delete|flush|insert|replace|destroy|reset) ' "$SS_TEST_NFT_LOG" >/dev/null

SS_CROWDSEC_CLI="$STEALTH_SUITE_CROWDSEC_CLI_BIN"
SS_CROWDSEC_JSONFILTER="$TMP/not-installed-jsonfilter"
output=$(ss_crowdsec_inspect)
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_status=unavailable_no_jsonfilter' >/dev/null
SS_CROWDSEC_JSONFILTER="$STEALTH_SUITE_CROWDSEC_JSONFILTER_BIN"

SS_CROWDSEC_CLI="$TMP/not-installed"
output=$(ss_crowdsec_inspect)
printf '%s\n' "$output" | grep -Fx 'crowdsec_bouncer_registry=unavailable_no_cscli' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_firewall_bouncer_registered=unknown' >/dev/null

cat > "$STEALTH_SUITE_CROWDSEC_CLI_BIN" <<'FAIL'
#!/bin/sh
exit 1
FAIL
chmod 755 "$STEALTH_SUITE_CROWDSEC_CLI_BIN"
SS_CROWDSEC_CLI="$STEALTH_SUITE_CROWDSEC_CLI_BIN"
output=$(ss_crowdsec_inspect)
printf '%s\n' "$output" | grep -Fx 'crowdsec_bouncer_registry=query_failed' >/dev/null
printf '%s\n' "$output" | grep -Fx 'crowdsec_lapi_decisions_status=query_failed' >/dev/null

# Keep this control-plane page strictly diagnostic and read-only.
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/crowdsec.lua"
CONTROLLER="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/controller/stealth_suite.lua"
grep -F 'stealth-suite crowdsec inspect' "$PAGE" >/dev/null
grep -F 'cbi("stealth-suite/crowdsec")' "$CONTROLLER" >/dev/null
grep -F 'No CrowdSec configuration, API credentials, decisions or firewall objects are modified.' "$PAGE" >/dev/null
! grep -E '^(decisions (add|delete|import)|bouncers (add|delete))' "$SS_TEST_CLI_LOG" >/dev/null

printf 'CrowdSec read-only registry, decision summary and LuCI status page: PASS\n'
