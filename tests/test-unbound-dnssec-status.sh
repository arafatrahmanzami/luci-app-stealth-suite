#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin"
cat > "$TMP/bin/uci" <<'UCI'
#!/bin/sh
[ "${1:-}" = -q ] && shift
[ "${1:-}" = get ] && shift
case "${1:-}" in
  unbound.ub_main.validator|unbound.@unbound\[0\].validator)
    cat "$MOCK_VALIDATOR" 2>/dev/null || exit 1
    ;;
  *) exit 1 ;;
esac
UCI
chmod +x "$TMP/bin/uci"
export PATH="$TMP/bin:$PATH"
export MOCK_VALIDATOR="$TMP/validator"
export SA_UNBOUND_ACTIVE_CONF="$TMP/unbound.conf"
. "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-unbound.sh"

printf '0\n' > "$MOCK_VALIDATOR"
cat > "$SA_UNBOUND_ACTIVE_CONF" <<'CONF'
server:
  module-config: "iterator"
CONF
out=$(sa_unbound_dnssec_status)
printf '%s\n' "$out" | grep -F 'unbound_dnssec_uci=disabled' >/dev/null
printf '%s\n' "$out" | grep -F 'unbound_dnssec_configuration=disabled' >/dev/null

printf '1\n' > "$MOCK_VALIDATOR"
printf 'test-root-anchor\n' > "$TMP/root.key"
cat > "$SA_UNBOUND_ACTIVE_CONF" <<CONF
server:
  module-config: "validator iterator"
  auto-trust-anchor-file: "$TMP/root.key"
CONF
out=$(sa_unbound_dnssec_status)
printf '%s\n' "$out" | grep -F 'unbound_dnssec_validator_module=enabled' >/dev/null
printf '%s\n' "$out" | grep -F 'unbound_dnssec_trust_anchor=present' >/dev/null
printf '%s\n' "$out" | grep -F 'unbound_dnssec_configuration=configured-runtime-query-test-required' >/dev/null

rm -f "$TMP/root.key"
out=$(sa_unbound_dnssec_status)
printf '%s\n' "$out" | grep -F 'unbound_dnssec_trust_anchor=missing-or-empty' >/dev/null
printf '%s\n' "$out" | grep -F 'unbound_dnssec_configuration=not-verified' >/dev/null
printf 'Unbound DNSSEC configuration-status reporting: PASS\n'
