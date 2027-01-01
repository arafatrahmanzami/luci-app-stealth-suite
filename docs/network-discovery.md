# Network and WAN discovery

Stealth Suite performs discovery when the administrator opens the Network & Interface Inventory page or runs `stealth-suite interfaces` / `stealth-suite wan discover`. There is no polling daemon, no hotplug writer and no configuration mutation in the discovery path.

## Evidence sources

1. **Linux netdev/sysfs:** interface name, ifindex/iflink, operational state, carrier, MTU, MAC, master, lower-device relation, bridge ports, driver, physical switch-port metadata, device-bus path and wireless metadata.
2. **iproute2:** detailed link kind, 802.1Q VLAN ID/parent hints, IPv4/IPv6 default routes, policy-routing tables and current kernel link state. When BusyBox lacks `ip -d -o link`, explicitly configured netifd device types (macvlan/ipvlan/802.1Q/802.1ad) provide only a classification hint; sysfs ifindex/iflink must independently identify a unique live parent.
3. **netifd and UCI:** live `ubus network.interface dump` plus selected non-secret network UCI fields (logical interface protocol/device, bridge/device type, ports, VLAN ID, switch VLAN sections, bridge STP, IGMP/MLD snooping/querier, VLAN filtering, and per-bridge-VLAN multicast flags). The configured request is reported separately from the live sysfs state, so a mismatch or unavailable runtime attribute is not mistaken for a successfully applied setting.
4. **Bridge runtime controls:** bounded sysfs reads for bridge STP state, VLAN filtering, multicast snooping (the Linux bridge IGMP/MLD snooping switch), multicast querier, and per-port forwarding state, hairpin, isolation, learning, BPDU guard, root guard and multicast flags. The result is the kernel-applied runtime state, not the saved UCI request.
5. **Topology-specific tools:** `bridge vlan show`, `bridge mdb show` (current multicast group-to-port entries), `swconfig list` plus a read-only `swconfig dev <switch> show` for each discovered legacy switch, `iw dev`, and `batctl if` when installed. The bounded USB sysfs scan also inventories vendor/product IDs, sanitized manufacturer/product strings, interface-driver names and cdc-wdm/ttyUSB/ttyACM modem nodes; it never reads serial numbers, IMEI or SIM data. Missing tools are reported, not treated as proof that a technology is absent.

## Interface families inspected

The inventory separately inspects USB hardware/control nodes so a modem can be identified before a WWAN netdev appears. It classifies physical Ethernet/USB netdevs, DSA switch ports, bridge devices and bridge ports, 802.1Q/802.1ad (QinQ) VLAN netdevs and bridge VLAN membership, macvlan/ipvlan, PPP, bonds, veth, tun/tap, WireGuard, VXLAN, Geneve, GRE/GRETAP, IPIP, SIT, ERSPAN, VRF, MACsec, IFB, wireless AP/client/mesh, batman-adv and modem-related QMI/MBIM/NCM/RNDIS links. Driver and device-bus hints are shown separately from the classification so administrators can distinguish a detected type from a heuristic. 802.1Q and 802.1ad VLAN links receive distinct classifications while retaining their parent device and VID. DSA switch ports take precedence over generic bridge-port labels; ordinary enslaved physical devices are classified as bridge ports before generic driver classification.

OpenWrt logical interfaces (such as `wan`, `wan6`, `lte` or `wwan`) are not physical links. They are listed separately with selected non-secret UCI fields and are not collapsed into Linux netdev names.

## WAN candidate logic

- An active IPv4 or IPv6 default route is the strongest current-uplink evidence. The main routing table, alternate routing tables and policy-rule hints are displayed separately.
- Logical interfaces using PPPoE, QMI, MBIM, NCM, 3G or WWAN protocols are candidate uplinks.
- WAN/uplink/LTE/WWAN/cellular/modem-like interface names and USB/RNDIS-style device paths are lower-confidence hints, not automatic selections.
- Existing mwan3/mwan4/PBR configuration is reported separately. The inventory does not choose a manager, change mark masks, generate routing rules, or change a service's UCI file.

A candidate list is advisory: a modem may be disconnected, a route may be a VPN tunnel, a default route may be policy-routed, and a logical network may be intentionally unused. Confirm the gateway, route metric, modem state, provider metering, failback behavior and return path before assigning a link to a WAN policy.

## Resource and safety limits

The scan is on-demand and read-only. It caps sysfs enumeration at 128 netdevs, bridge discovery at 32 bridges and 64 bridge ports per bridge, validates switch identifiers before querying them and limits topology command output. It avoids full UCI dumps that could expose PPP credentials and does not write `/etc/config/network`, `/etc/config/firewall`, switch settings, PBR, mwan3 or mwan4. A missing or unreadable sysfs flag is reported as `unknown`, never silently treated as disabled. The inventory does not configure STP, VLAN filtering, IGMP/MLD snooping, port isolation or multicast router behavior. No link is brought up/down. The LuCI pages rescan on page load; there is no background polling.

Classification depends on the kernel, driver and installed utilities. Unsupported driver metadata or unavailable commands are reported as unknown/unavailable. The result is not hardware certification and does not prove that a detected link is suitable as a WAN.


## DSA / bridge VLAN preflight

Run `stealth-suite bridge-network preflight` or use the read-only action on Bridge Network Controls. It reports bridge `vlan_filtering`, default PVID, STP and multicast state; enumerates bridge members and any complete `phys_port_name` / `phys_switch_id` DSA identity; shows the current kernel `bridge vlan show` output; and lists only the selected fields of configured netifd `bridge-vlan` sections.

The command is read-only: it does not write UCI, alter bridge attributes, change PVIDs, reload netifd, or infer a switch CPU port. For legacy `swconfig`, it reports switch names, per-port PVID/link state, VLAN IDs and port membership alongside selected netifd `switch`/`switch_vlan` UCI fields. If the firmware lacks the `swconfig` utility, the preflight still prints the selected `switch`/`switch_vlan` UCI intent but explicitly reports runtime as unavailable and never marks a VLAN set as matching; this is important on the supplied MIR3 X-WRT image, which exposes software 802.1Q netdevs and switch UCI sections but no `swconfig` command. The read-only check now compares each runtime VLAN ID, VID and order-independent port set with its matching `switch_vlan` UCI section, reporting match, mismatch, missing or ambiguous rows. It also requires one matching `config switch` section with `enable_vlan=1` before reporting consistency as a match. Runtime/UCI disagreement is evidence requiring review, not an instruction to overwrite either source. A matching DSA switch ID is evidence of a common switch identity, not proof of an acceptable trunk/access plan. Missing identity attributes, multiple switch IDs, disabled VLAN filtering or unknown topology must be resolved against the target board before VLAN changes are designed. The supplied MIR3 report confirms `switch0`, CPU uplink port 6 tagged on VLANs 1/2/3, LAN port 4 untagged on VLAN 1, WAN port 0 untagged on VLAN 2, and Voucher port 1 untagged on VLAN 3; the preflight now exposes live evidence for comparison. The Imou LC-HX3001 report confirms the three DSA LAN netdevs and live VLAN 1 membership, but does not include the sysfs DSA identity or VLAN-filtering values needed to certify VLAN apply.
