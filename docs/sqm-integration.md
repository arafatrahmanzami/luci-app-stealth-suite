# SQM / CAKE integration

Stealth Suite treats upstream `sqm-scripts` as the owner of shaping, qdiscs and the `sqm` service. The LuCI page edits only the existing `/etc/config/sqm` queue sections and exposes read-only qdisc/class/filter counters; it never invokes `/etc/init.d/sqm start|stop|restart|reload`.

## Existing queue controls

The SQM editor validates each queue's enabled state, known non-loopback Linux interface, upload/download rates, installed `.qos` script, qdisc, link layer, overhead, MTU, ECN and verbosity. Only one enabled queue can shape a given interface. The read-only report correlates PCC logical WANs to the exact runtime netifd `l3_device`; missing or duplicate matches fail closed. PCC weights can optionally derive from the exact enabled queue rates, but manual weights remain the default and Suite never changes a rate or qdisc.

## CAKE advanced options (r71 verified)

Upstream OpenWrt SQM uses the `iqdisc_opts` and `eqdisc_opts` UCI strings to pass extra CAKE arguments to the ingress/IFB (download) and egress (upload) qdisc commands. The r71 candidate exposes those fields only when:

1. the selected qdisc is `cake`; and
2. **Enable supported SQM advanced options** is enabled.

The editor accepts a space-separated token string but checks every token against a fixed allowlist. It supports at most seven options, with at most one choice in each mutually exclusive category:

| Option category | Supported values |
|---|---|
| DiffServ preset | `besteffort`, `precedence`, `diffserv3`, `diffserv4`, `diffserv8` |
| Flow/host isolation | `flowblind`, `srchost`, `dsthost`, `hosts`, `dual-srchost`, `dual-dsthost`, `triple-isolate` |
| NAT awareness | `nat`, `nonat` |
| DSCP wash | `wash`, `nowash` |
| ACK filter | `ack-filter`, `ack-filter-aggressive` |
| GSO | `split-gso`, `no-split-gso` |
| Ingress autorate | `autorate-ingress` (ingress only; requires a non-zero download rate) |

Use the ingress field for the download/IFB shaping direction and the egress field for upload. For example, `dual-dsthost nat diffserv4 wash` selects NAT-aware download-side destination-host isolation, a DiffServ4 tin mode and DSCP washing. `dual-srchost nat diffserv4` selects NAT-aware source-host isolation for upload. Choose the host-isolation strategy that matches the traffic topology; Suite does not infer that one CAKE mode is universally best.

The validator rejects unrecognised tokens, shell punctuation, duplicate tokens, conflicting modes, invalid direction/rate use of `autorate-ingress`, and CAKE options on a non-CAKE qdisc. It deliberately does not expose CAKE `fwmark` because skb mark bits may be reserved by the Suite PCC allocator or external PBR/mwan managers. Numeric CAKE tuning arguments such as `rtt`, `memlimit`, `overhead` and `mpu` remain controlled through their existing typed SQM fields where available or are not exposed by this editor; arbitrary trailing text is not accepted.

When the advanced editor is disabled, existing out-of-band `iqdisc_opts` / `eqdisc_opts` values are left unchanged and are not rewritten. Enabling the editor validates the configured tokens before accepting the queue. The qdisc and service still remain under upstream SQM ownership.

**Verification:** the CAKE editor was introduced in LuCI `0.1.0-r71`; its allowlist and regression coverage pass current host run [52336395818](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52336395818), and current LuCI `0.1.0-r75` builds in both MT7620 SDK variants in run [52336395787](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52336395787). Current APK artifact: `18066279542`; IPK artifact: `18068545844`. These are OpenWrt MT7620 builds; X-WRT/MIR3 and live latency/fairness behavior are not certified.

## Boundaries

CAKE host-isolation options select how CAKE divides traffic among flows/hosts on the shaped interface. They do not establish authenticated device identity, bridge/VLAN isolation, or a Suite-owned per-client firewall identity. Hierarchical shaping, authenticated per-device policy, queue-aware rule generation, counter-triggered QoS actions and live target-router latency/fairness acceptance remain outside this integration.
