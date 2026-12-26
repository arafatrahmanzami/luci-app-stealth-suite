# Contributing

- Do not modify or import OpenLink source.
- Keep changes on a development branch; `main` is reserved for reviewed releases.
- Keep the runtime POSIX-shell/BusyBox-compatible unless an optional adapter explicitly documents its dependency.
- Add tests for parser, policy precedence, resolver integration and rollback changes.
- Do not add a hard dependency on a cloud service, custom dnsmasq patch, browser extension, Python, Node.js or Go for core blocking.
- Do not add a feed without documenting its upstream, format, license/terms, attribution and review date.
- Never include real device credentials, logs containing personal DNS history, or router backups in commits.
- Verify changes with `./tests/run.sh`; test package scripts in an actual target SDK before claiming OpenWrt compatibility.
