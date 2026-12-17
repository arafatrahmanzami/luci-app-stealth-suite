# Normalize domain, hosts-file and basic AdBlock syntax.
# Input is untrusted. Only conservative, syntactically valid DNS names survive.
function trim(s) {
        sub(/^[ \t]+/, "", s)
        sub(/[ \t]+$/, "", s)
        return s
}
function is_ip(s) {
        return (s ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ || s == "::1" || s == "::" || s ~ /^[0-9a-fA-F:]+$/)
}
function valid_domain(d, n, a, i, label) {
        d = tolower(d)
        sub(/\.$/, "", d)
        if (length(d) < 3 || length(d) > 253) return 0
        if (d !~ /^[a-z0-9.-]+$/ || d !~ /\./ || d ~ /^[0-9.]+$/) return 0
        if (d ~ /\.\./ || d ~ /^\./ || d ~ /\.$/) return 0
        n = split(d, a, ".")
        if (n < 2) return 0
        for (i = 1; i <= n; i++) {
                label = a[i]
                if (length(label) < 1 || length(label) > 63) return 0
                if (label !~ /^[a-z0-9]/ || label !~ /[a-z0-9]$/) return 0
                if (label ~ /--$/) return 0
                if (label !~ /^[a-z0-9-]+$/) return 0
        }
        return 1
}
function emit(d, a) {
        d = tolower(d)
        sub(/\.$/, "", d)
        if (valid_domain(d)) {
                print a, d
                count++
        }
}
BEGIN {
        default_action = (default_action == "allow") ? "A" : "B"
        count = 0
}
{
        line = $0
        gsub(/\r/, "", line)
        line = trim(line)
        if (line == "" || line ~ /^#/ || line ~ /^!/) next
        if (line ~ /^\[/) next

        # Accept standard dnsmasq address/server source fragments as domain rules.
        if (line ~ /^address=\//) {
                source_action = "B"
                sub(/^address=\//, "", line)
                split(line, dns_fields, "/")
                emit(dns_fields[1], source_action)
                next
        }
        if (line ~ /^server=\//) {
                source_action = "A"
                sub(/^server=\//, "", line)
                split(line, dns_fields, "/")
                emit(dns_fields[1], source_action)
                next
        }

        action = default_action
        if (line ~ /^@@\|\|/) {
                action = (default_action == "B") ? "A" : "B"
                sub(/^@@\|\|/, "", line)
                sub(/[\^|$].*$/, "", line)
                emit(line, action)
                next
        }
        if (line ~ /^\|\|/) {
                sub(/^\|\|/, "", line)
                sub(/[\^|$].*$/, "", line)
                emit(line, action)
                next
        }

        # Hosts format or whitespace-separated domain list.
        sub(/[ \t]+[#;].*$/, "", line)
        n = split(line, fields, /[ \t]+/)
        if (n > 1 && is_ip(fields[1])) {
                for (i = 2; i <= n; i++) emit(fields[i], action)
                next
        }
        if (n == 1) {
                sub(/^\./, "", fields[1])
                emit(fields[1], action)
        }
}
END {
        # A caller validates the count against its configured minimum.
}
