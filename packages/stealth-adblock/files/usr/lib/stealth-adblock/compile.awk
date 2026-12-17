# Input records: priority action domain
# Same-domain precedence: temporary/local allow (5/10), local block (20),
# remote allow (30), remote block (40). More-specific domains are intentionally
# retained: dnsmasq's suffix matching makes a child rule override a parent rule.
{
        p = $1 + 0
        a = $2
        d = tolower($3)
        if (d == "" || (a != "A" && a != "B")) next
        if (!(d in priority) || p < priority[d]) {
                priority[d] = p
                action[d] = a
        }
}
END {
        for (d in priority)
                print priority[d], action[d], d
}
