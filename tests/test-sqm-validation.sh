#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
LUA=${LUA:-lua5.1}
command -v "$LUA" >/dev/null 2>&1 || { echo "Lua interpreter not found: $LUA" >&2; exit 1; }
LUA_PATH="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/?.lua;;" \
        "$LUA" "$ROOT/tests/test-sqm-validation.lua"
CONTROLLER="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/controller/stealth_suite.lua"
ACL="$ROOT/packages/luci-app-stealth-suite/root/usr/share/rpcd/acl.d/luci-app-stealth-suite.json"
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/sqm.lua"
grep -q 'local has_sqm = fs.access("/etc/config/sqm")' "$CONTROLLER"
grep -q 'cbi("stealth-suite/sqm")' "$CONTROLLER"
grep -q '"sqm"' "$ACL"
grep -q 'm:section(TypedSection, "queue"' "$PAGE"
if grep -Eq '/etc/init.d/sqm (start|stop|restart|reload)|sqm (start|stop|restart|reload)' "$PAGE"; then
        echo "SQM editor must not control the external SQM runtime service" >&2
        exit 1
fi
grep -F 'sys.exec("/usr/sbin/stealth-suite sqm status 2>&1")' "$PAGE" >/dev/null
grep -F 'Live qdisc / class / filter statistics (read-only)' "$PAGE" >/dev/null
grep -F 'DSCP classifier / SQM handling' "$PAGE" >/dev/null
grep -F 'validation.dscp_sqm_status(saved_queues, dscp_policies, dscp_groups)' "$PAGE" >/dev/null
grep -F 'Egress is configured best-effort' "$PAGE" >/dev/null
grep -F 'Ingress wash is configured' "$PAGE" >/dev/null
grep -F 'Egress wash is configured' "$PAGE" >/dev/null
grep -F 'PCC uplink / SQM queue mapping (read-only)' "$PAGE" >/dev/null
grep -F 'live netifd l3_device' "$PAGE" >/dev/null
PCC_PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/multiwan.lua"
grep -F 'CAKE ingress options (IFB / download)' "$PAGE" >/dev/null
grep -F 'CAKE egress options (upload)' "$PAGE" >/dev/null
grep -F 'iqdisc_opts' "$PAGE" >/dev/null
grep -F 'eqdisc_opts' "$PAGE" >/dev/null
VALIDATOR="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/stealth_suite/sqm_validate.lua"
grep -F 'M.cake_options(configured, option.label, option.direction, option.rate)' "$VALIDATOR" >/dev/null
grep -F 'values.qdisc_advanced == "1"' "$VALIDATOR" >/dev/null
grep -F 'PCC weight source' "$PCC_PAGE" >/dev/null
grep -F 'sqm_upload' "$PCC_PAGE" >/dev/null
grep -F 'sqm_download' "$PCC_PAGE" >/dev/null
printf 'SQM LuCI integration: PASS\n'
