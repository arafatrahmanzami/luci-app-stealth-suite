main() {
        cmd="$1"; shift || :
        case "$cmd:${1:-}" in
                backup:validate) : ;; # Validation stages under its private temporary workspace only.
                *) sa_mkdirs || { sa_err 'Cannot initialize state directories'; return 1; } ;;
        esac
        case "$cmd" in
                help|-h|--help|'') sa_usage ;;
                detect) sa_detect_dnsmasq ;;
                status) sa_cmd_status ;;
                history) sa_cmd_history "${1:-}" ;;
                stats)
                        case "${1:-}" in
                                snapshot) sa_cmd_stats_snapshot ;;
                                '') sa_cmd_stats ;;
                                *) sa_err 'stats accepts only the optional "snapshot" argument'; return 2 ;;
                        esac
                        ;;
                refresh) sa_cmd_refresh ;;
                apply) sa_cmd_apply ;;
                enable) sa_cmd_enable ;;
                disable) sa_cmd_disable ;;
                pause) sa_cmd_toggle 1 ;;
                resume) sa_cmd_toggle 0 ;;
                rollback) sa_cmd_rollback ;;
                explain) sa_cmd_explain "${1:-}" ;;
                network-policy)
                        case "${1:-}" in inspect) sa_cmd_network_policy_inspect;; *) sa_err 'network-policy requires inspect'; return 2;; esac
                        ;;
                backup)
                        case "${1:-}" in
                                create) sa_cmd_backup_create "${2:-}" ;;
                                validate) [ -n "${2:-}" ] || { sa_err 'backup validate requires an archive path'; return 2; }; sa_cmd_backup_validate "$2" ;;
                                restore) [ -n "${2:-}" ] || { sa_err 'backup restore requires an archive path'; return 2; }; sa_cmd_backup_restore "$2" ;;
                                *) sa_err 'backup requires create, validate or restore'; return 2 ;;
                        esac
                        ;;
                schedule)
                        case "$1" in update) sa_schedule_update;; remove) sa_schedule_remove;; *) sa_err 'schedule requires update or remove'; return 2;; esac
                        ;;
                rule)
                        sub="$1"; type="$2"; domain="$3"; ttl="$4"
                        if [ "$sub" = list ]; then
                                printf '[allow]\n'; cat "$SA_LOCAL_ALLOW" 2>/dev/null
                                printf '[temporary allow]\n'; cat "$SA_TEMP_ALLOW" 2>/dev/null
                                printf '[block]\n'; cat "$SA_LOCAL_BLOCK" 2>/dev/null
                        else sa_cmd_rule "$sub" "$type" "$domain" "$ttl"; fi
                        ;;
                *) sa_usage >&2; return 2 ;;
        esac
}

main "$@"
exit $?
