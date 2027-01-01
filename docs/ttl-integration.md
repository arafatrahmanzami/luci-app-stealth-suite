# TTL / IPv6 Hop Limit rewriting

Stealth Suite implements packet hop-count rewriting as an optional part of the Suite-owned firewall policy. It is not a separate daemon, and it does not take ownership of the router's shared `ip` or `ip6` mangle/NAT tables.

## Controls

The LuCI **Firewall & NAT** page exposes `ttl_rule` sections. Each disabled-by-default rule selects:

- **Family and field:** IPv4 TTL (`ip ttl`) or IPv6 Hop Limit (`ip6 hoplimit`).
- **Value:** a whole number from 1 through 255.
- **Hook:** `prerouting`, `input`, `forward`, `output`, or `postrouting`.
- **Interface scope:** an explicit Linux input/output device or an existing input/output interface group. At least one selector is required.
- **Additional typed matches:** source/destination address or address-list, protocol, source/destination port, and optional incoming TTL/Hop Limit equality match (1–255).
- **Order and counter:** rules are rendered in configured order and each rewrite rule gets a counter.

Hook direction is validated: `prerouting` and `input` accept input-device selectors only; `output` accepts output-device selectors only; `forward` and `postrouting` can use input and/or output selectors. Invalid direction/family/value combinations are rejected before `nft` is asked to validate the rendered file.

## Runtime ownership and safety

The renderer places TTL/Hop Limit rules in the Suite-owned `inet stealth_suite` table at nftables mangle priority (`-150`). DSCP/MSS actions run at the next priority step (`-149`). The normal firewall transaction performs ownership checks, `nft -c` validation, a timed Apply/Confirm operation, and token-bound rollback. The rules are not enabled by default.

This differs intentionally from simpler TTL add-ons that flush or recreate shared `ip mangle` / `ip6 mangle` tables. The modemfeed `luci-app-ttl` reviewed for this integration also has a proxy-redirection mode; Stealth Suite does not silently add a transparent proxy feature to TTL rewriting. The Suite implementation is scoped to explicit packet rewriting and uses its existing transactional firewall.

## Verification

The host regression `tests/test-firewall-transaction.sh` checks IPv4 TTL and IPv6 Hop Limit rendering at selected interfaces and hooks, optional incoming-value matching, mangle-priority ordering, invalid values (including zero, values above 255 and non-canonical values), and rejection of output selectors in the prerouting hook. Native nftables syntax/capability and POSIX/Lua/feed regression gates are part of exact-head host CI.

## Important boundaries

TTL rewriting changes a packet field; it does not authenticate the sender, identify who is tethering, prevent a user from constructing a tunnel, or universally identify VPN/HTTPS DoH payloads. A MAC address is also not authenticated identity. Treat this as a scoped network-policy/deterrence feature and test the actual upstream/downstream packet path on each firmware before relying on it. It is not a substitute for authenticated access control, VLAN/bridge isolation, or per-device hierarchical QoS.
