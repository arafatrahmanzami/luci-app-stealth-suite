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

cat > "$STEALTH_SUITE_CROWDSEC_NFT_BIN" <<'NFT'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_NFT_LOG"
case "$*" in
        "list table ip crowdsec"|"list set ip crowdsec crowdsec-blacklists"|
        "list table ip6 crowdsec6"|"list set ip6 crowdsec6 crowdsec6-blacklists")
                exit 0 ;;
        "list chain ip crowdsec crowdsec-chain")
                printf 'ip saddr @crowdsec-blacklists drop\n'
                exit 0 ;;
        "list chain ip6 crowdsec6 crowdsec6-chain")
                printf 'ip6 saddr @crowdsec6-blacklists drop\n'
                exit 0 ;;
        *) exit 2 ;;
esac
NFT
chmod 755 "$STEALTH_SUITE_CROWDSEC_NFT_BIN"

cat > "$STEALTH_SUITE_CROWDSEC_CLI_BIN" <<'CSCLI'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_CLI_LOG"
[ "$*" = "bouncers list --output human" ] || exit 2
cat "$SS_TEST_TMP/registry.txt"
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
! printf '%s\n' "$output" | grep -E 'fw-edge|192\.0\.2\.10|deliberately-not-emitted-test-value|api-key' >/dev/null
grep -Fx 'bouncers list --output human' "$SS_TEST_CLI_LOG" >/dev/null
! grep -E '^(add|delete|flush|insert|replace|destroy|reset) ' "$SS_TEST_NFT_LOG" >/dev/null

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

printf 'CrowdSec read-only registry and last-pull evidence: PASS\n'
