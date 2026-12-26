# Input records: priority action domain [source-id]
# Same-domain precedence: temporary/local allow (5/10), local block (20),
# remote allow (30), remote block (40). More-specific domains are intentionally
# retained: dnsmasq suffix matching makes a child rule override a parent rule.
function add_source(d, source) {
        if (source == "") return
        if (index("|" sources[d] "|", "|" source "|") == 0) {
                if (sources[d] == "") sources[d] = source
                else sources[d] = sources[d] "," source
        }
}
{
        p = $1 + 0
        a = $2
        d = tolower($3)
        source = $4
        if (d == "" || (a != "A" && a != "B")) next
        if (!(d in priority) || p < priority[d]) {
                priority[d] = p
                action[d] = a
                sources[d] = ""
                add_source(d, source)
        } else if (p == priority[d] && a == action[d]) {
                add_source(d, source)
        }
}
END {
        for (d in priority)
                print priority[d], action[d], d, (sources[d] == "" ? "unknown" : sources[d])
}
