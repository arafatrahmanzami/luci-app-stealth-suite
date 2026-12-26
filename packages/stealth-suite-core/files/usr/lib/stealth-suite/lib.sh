#!/bin/sh
# Shared POSIX-shell helpers. No shell evaluation of UCI/feed/device data.

SS_LIB_DIR=${STEALTH_SUITE_LIB_DIR:-/usr/lib/stealth-suite}
SS_CONFIG=${STEALTH_SUITE_CONFIG:-/etc/config/stealth-suite}
SS_SYSCTL_BIN=${STEALTH_SUITE_SYSCTL_BIN:-sysctl}
SS_APK_BIN=${STEALTH_SUITE_APK_BIN:-apk}
SS_OPKG_BIN=${STEALTH_SUITE_OPKG_BIN:-opkg}

ss_has() { command -v "$1" >/dev/null 2>&1; }

ss_uci_get() {
        key=$1
        default=${2:-}
        if ss_has uci && [ -r "$SS_CONFIG" ]; then
                value=$(uci -q get "$key" 2>/dev/null) || value=
                [ -n "$value" ] && { printf '%s\n' "$value"; return 0; }
        fi
        printf '%s\n' "$default"
}

ss_package_installed() {
        pkg=$1
        if ss_has "$SS_APK_BIN"; then
                "$SS_APK_BIN" info -e "$pkg" >/dev/null 2>&1 && return 0
        fi
        if ss_has "$SS_OPKG_BIN"; then
                "$SS_OPKG_BIN" status "$pkg" 2>/dev/null | grep -q '^Status:.*installed' && return 0
        fi
        return 1
}

ss_package_version() {
        pkg=$1
        if ss_has "$SS_APK_BIN"; then
                value=$("$SS_APK_BIN" info -v "$pkg" 2>/dev/null | sed -n '1p')
                [ -n "$value" ] && { printf '%s\n' "$value"; return 0; }
        fi
        if ss_has "$SS_OPKG_BIN"; then
                value=$("$SS_OPKG_BIN" status "$pkg" 2>/dev/null | sed -n 's/^Version: //p' | sed -n '1p')
                [ -n "$value" ] && { printf '%s\n' "$value"; return 0; }
        fi
        printf 'unknown\n'
}

ss_service_enabled() {
        svc=$1
        [ -x "/etc/init.d/$svc" ] || return 1
        "/etc/init.d/$svc" enabled >/dev/null 2>&1
}

ss_bool() { [ "$1" = "1" ] && printf 'true' || printf 'false'; }

ss_sysctl_value() {
        name=$1
        if ss_has "$SS_SYSCTL_BIN"; then
                "$SS_SYSCTL_BIN" -n "$name" 2>/dev/null && return 0
        fi
        path=$(printf '%s' "$name" | tr '.' '/')
        [ -r "/proc/sys/$path" ] && { cat "/proc/sys/$path" 2>/dev/null; return $?; }
        return 1
}

ss_banner() {
        printf 'Stealth Suite core %s\n' '0.3.0-dev'
        printf 'Mode: capability discovery and diagnostics; policy writes are limited to explicit, validated module actions.\n'
}
