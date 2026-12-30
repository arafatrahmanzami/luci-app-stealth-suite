#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
LUA=${LUA:-lua5.1}
command -v "$LUA" >/dev/null 2>&1 || { echo "Lua interpreter not found: $LUA" >&2; exit 1; }
LUA_PATH="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/?.lua;;" \
        "$LUA" "$ROOT/tests/test-mwan3-validation.lua"
printf "mwan3 Lua validator: PASS\\n"
CONTROLLER="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/controller/stealth_suite.lua"
ACL="$ROOT/packages/luci-app-stealth-suite/root/usr/share/rpcd/acl.d/luci-app-stealth-suite.json"
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/mwan3.lua"
grep -q 'local has_mwan3 = fs.access("/etc/config/mwan3")' "$CONTROLLER"
grep -q 'if has_mwan3 and not has_mwan4 then' "$CONTROLLER"
grep -q 'cbi("stealth-suite/mwan3")' "$CONTROLLER"
grep -q '"mwan3"' "$ACL"
grep -q 'm:section(TypedSection, "interface"' "$PAGE"
grep -q 'm:section(TypedSection, "member"' "$PAGE"
grep -q 'm:section(TypedSection, "policy"' "$PAGE"
grep -q 'm:section(TypedSection, "rule"' "$PAGE"
grep -q 'rules:option(Flag, "enabled"' "$PAGE"
grep -q 'rules:option(Value, "ipset_src"' "$PAGE"
grep -q 'rules:option(Value, "fwmark"' "$PAGE"
grep -q 'rules:option(Value, "fwmask"' "$PAGE"
grep -q 'fs.readfile("/lib/mwan3/mwan3.sh")' "$PAGE"
grep -q 'fs.access("/usr/bin/mwan3ipcheck")' "$PAGE"
grep -q 'has_mwan3_extended_rule_selectors' "$PAGE"
grep -F 'Stealth Suite rejects overlap with the detected mwan3 MMX_MASK and PBR fw_mask' "$PAGE" >/dev/null
grep -F 'intro.description .. "\n\n"' "$PAGE" >/dev/null
grep -q 'has_mwan3_address_lists' "$PAGE"
grep -q 'or translate("Existing destination IP set")' "$PAGE"
grep -q 'Destination nftables set (inet mwan3)' "$PAGE"
grep -q 'extended_rule_selectors = has_mwan3_extended_rule_selectors' "$PAGE"
grep -q 'validation.mark_values_overlap(values.fwmask' "$PAGE"
grep -q 'mwan3 internal MMX_MASK' "$PAGE"
grep -q 'PBR fw_mask' "$PAGE"
grep -q '"ipset_src", "fwmark", "fwmask"' "$PAGE"
grep -q 'flush_conntrack:value("ifup"' "$PAGE"
grep -q 'flush_conntrack:value("ifdown"' "$PAGE"
grep -q 'keep_failure_interval' "$PAGE"
grep -q 'check_quality' "$PAGE"
grep -q 'failure_latency' "$PAGE"
grep -q 'recovery_latency' "$PAGE"
grep -q 'failure_loss' "$PAGE"
grep -q 'recovery_loss' "$PAGE"
grep -q 'flush_conntrack = true' "$PAGE"
grep -q 'validation.masks_overlap(value, pbr_mask)' "$PAGE"
if grep -Eq 'sys.exec|/etc/init.d/mwan3 (start|stop|restart|reload)|mwan3 (start|stop|restart|reload)' "$PAGE"; then
        echo "mwan3 editor must not control the external runtime service" >&2
        exit 1
fi
printf 'mwan3 LuCI integration: PASS\n'

grep -q 'rules.filter = function(self, section)' "$PAGE"
grep -q 'm.uci:get("mwan3", section, "isp_split")' "$PAGE"
grep -q 'return nil' "$PAGE"
grep -q 'return section' "$PAGE"
grep -q 'manage those only with isp-split' "$PAGE"
printf 'mwan3 editor preserves ISP-Split-owned first-match rules: PASS\\n'
