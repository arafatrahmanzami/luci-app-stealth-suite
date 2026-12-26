# Recovered development checkpoint — 2026-12-20

The source tree in this commit is restored from the Library artifact
`luci-app-stealth-suite-dev-20261220.zip` (ZIP archive comment:
`752372b296fb4f974cd7e965198985f122a46667`). The archive contains the project
source files but no `.git` directory or commit objects.

The recoverable Git history available alongside it ended at
`c73c6c584b771bf20b979d48e51701bf4b07d0f9`. The archive's source tree was
applied over that recovered history and recorded as a new local checkpoint
commit; this preserves the source snapshot without inventing missing parent
commits or claiming that the archive comment is a restorable Git object.

The restored source includes the DNS baseline, shared core, firewall transaction
engine, tunables catalogue, routing diagnostics and static named interface
-groups. At this checkpoint the firewall renderer is still IPv4-only; IPv6
firewall selectors and ICMP type/code matching are not present in these files.

This is a local recovery record only. It does not publish to GitHub, change
`main`, alter OpenLink, or install anything on a router.
