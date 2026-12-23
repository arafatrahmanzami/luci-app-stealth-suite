# Presence anchor evaluation

## Scope and execution

Presence anchors are an on-demand, read-only interpretation of the existing joined device inventory. The CLI command is `stealth-suite presence evaluate`; the Presence & Trusted Devices LuCI page invokes the same evaluation when opened. There is no polling daemon, scheduled background job, DHCP change, firewall mutation, routing change or access-control enforcement.

The evaluator is bounded to 32 anchor groups and 64 member entries per group. More than 32 groups causes evaluation to stop before the previous state file is replaced; a group containing more than 64 member entries is marked invalid. The UI rejects duplicate MAC entries and enforces the 64-member limit.

## Observation confidence

Each anchor lists one or more MAC addresses and chooses an expression:

- `any`: present when at least one configured member matches the selected observation class.
- `all`: present only when every configured member matches.

The `wifi` confidence class matches a current associated Wi-Fi station. `observed` matches any inventory row other than a label-only entry, including current DHCP lease and neighbor-cache observations. DHCP/neighbor observations may be stale or incomplete; neither class authenticates a device. A randomized or spoofed MAC can change or imitate an observed address.

## Grace, schedule and override precedence

A positive observation records the current epoch as last-seen. When no member matches, the last positive result remains `grace` for the configured 0–86400 seconds, after which the result becomes `absent`. A clock that moves backwards does not extend the grace interval.

Optional schedule times use the router's local timezone and 24-hour `HH:MM` notation. A normal range includes its start and excludes its end; overnight ranges are supported. Equal start/end means all day. Invalid times produce an invalid configuration result. A schedule outside its window produces `scheduled_outside` and takes precedence over manual overrides.

Manual override values are `auto`, `force_present` and `force_absent`. Overrides affect the displayed advisory state only; they do not fabricate a live observation or modify the last-seen timestamp.

## State and history

The evaluator retains the last-seen timestamp and current state in `/tmp/stealth-suite-presence/state.tsv`. State and event history are volatile and reset on reboot. The event log stores state/reason transitions only and is trimmed to the latest 128 entries. It is not an audit log and should not be used as proof of client identity or activity.

## Verification

The anchor evaluator, UCI-independent shell behavior, LuCI validators, resource caps, history handling and BusyBox compatibility are covered by the host suite. Host run [51402007752](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51402007752) and both SDK builds in run [51402007755](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51402007755) passed on source commit `1776fc13d50d7593e510e1f37d1ce0d18f72d9b8`. This is not a live router or Wi-Fi-driver acceptance test.

## Deliberate boundaries

Presence anchors are informational. They do not authorize, block, disconnect, rate-limit or isolate a device. Static MAC groups in the separate firewall policy page can match routed forward-chain traffic, but they are not authentication and do not see same-bridge switching. Bridge/VLAN/port isolation and identity-aware access policy require separately designed, tested controls.
