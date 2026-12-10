#!/bin/bash
# Shared helpers for PrimeBridge's scripts. Source this file; do not run it.
#
# Compatibility: macOS /bin/bash 3.2. Keep to POSIX sh features plus bash 3.2
# arrays where they materially help. No associative arrays.

set -o pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export REPO_ROOT

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    C_RESET=$'\033[0m'
    C_BOLD=$'\033[1m'
    C_RED=$'\033[31m'
    C_GREEN=$'\033[32m'
    C_YELLOW=$'\033[33m'
    C_BLUE=$'\033[34m'
    C_DIM=$'\033[2m'
else
    C_RESET='' C_BOLD='' C_RED='' C_GREEN='' C_YELLOW='' C_BLUE='' C_DIM=''
fi

section() {
    printf '\n%s== %s ==%s\n' "$C_BOLD$C_BLUE" "$1" "$C_RESET"
}

ok()   { printf '%s[ OK ]%s %s\n'   "$C_GREEN"  "$C_RESET" "$*"; }
warn() { printf '%s[WARN]%s %s\n'   "$C_YELLOW" "$C_RESET" "$*"; }
fail() { printf '%s[FAIL]%s %s\n'   "$C_RED"    "$C_RESET" "$*"; }
info() { printf '%s[INFO]%s %s\n'   "$C_BLUE"   "$C_RESET" "$*"; }
note() { printf '%s%s%s\n'          "$C_DIM"    "$*"       "$C_RESET"; }

die() {
    printf '%serror:%s %s\n' "$C_RED" "$C_RESET" "$*" >&2
    exit 1
}

hr() { printf '%s\n' "----------------------------------------------------------------------"; }

# ---------------------------------------------------------------------------
# Small utilities
# ---------------------------------------------------------------------------
have() { command -v "$1" >/dev/null 2>&1; }

require_macos() {
    [ "$(uname -s)" = "Darwin" ] || die "this script only runs on macOS"
}

require_root() {
    [ "$(id -u)" -eq 0 ] || die "run this with sudo: sudo $0 $*"
}

# run command... : honour DRY_RUN and print the command when asked.
run() {
    if [ "${DRY_RUN:-0}" = "1" ]; then
        printf '%s    +%s ' "$C_DIM" "$C_RESET"
        printf '%q ' "$@"
        printf '\n'
        return 0
    fi
    if [ "${VERBOSE:-0}" = "1" ]; then
        printf '%s    +%s ' "$C_DIM" "$C_RESET"
        printf '%q ' "$@"
        printf '\n'
    fi
    "$@"
}

confirm() {
    local prompt="$1" reply=""
    if [ "${ASSUME_YES:-0}" = "1" ]; then
        return 0
    fi
    if [ -r /dev/tty ]; then
        printf '%s [y/N] ' "$prompt" > /dev/tty
        IFS= read -r reply < /dev/tty || reply=""
    elif [ -t 0 ]; then
        printf '%s [y/N] ' "$prompt"
        IFS= read -r reply || reply=""
    else
        die "no terminal for confirmation; pass --yes to run non-interactively"
    fi
    case "$reply" in
        y|Y|yes|YES) return 0 ;;
        *) return 1 ;;
    esac
}

# ---------------------------------------------------------------------------
# Kext helpers
# ---------------------------------------------------------------------------
md5_of() {
    if [ ! -e "$1" ]; then return 1; fi
    if have md5; then md5 -q "$1"; else md5sum "$1" | awk '{print $1}'; fi
}

kext_exec() {
    local k="$1" exe
    exe="$(plutil -extract CFBundleExecutable raw -o - "$k/Contents/Info.plist" 2>/dev/null || true)"
    [ -n "$exe" ] && [ -f "$k/Contents/MacOS/$exe" ] && printf '%s\n' "$k/Contents/MacOS/$exe"
}

kext_binary() {
    local k="$1" b
    b="$(kext_exec "$k" 2>/dev/null || true)"
    if [ -n "$b" ]; then printf '%s\n' "$b"; return 0; fi
    find "$k/Contents/MacOS" -maxdepth 1 -type f 2>/dev/null | head -1
}

kext_version() {
    plutil -extract CFBundleVersion raw -o - "$1/Contents/Info.plist" 2>/dev/null || true
}

kext_id() {
    plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist" 2>/dev/null || true
}

kext_is_patched() {
    local bin
    bin="$(kext_binary "$1" 2>/dev/null || true)"
    # grep -c, not grep -q: under `set -o pipefail`, grep -q exits as soon as it
    # matches and strings can then die with SIGPIPE, turning a match into a
    # failure (observed on the 436 KB NVRMFB binary).
    [ -n "$bin" ] && [ "$(LC_ALL=C strings "$bin" 2>/dev/null | grep -c 'nvfbforce')" -gt 0 ]
}

# Print the PCI vendor:device IDs of every display-class (0x030000) PCI device,
# one per line, lowercase hex. ioreg's IOName is "display" on this machine rather
# than "pci1002,1901", so the class code is the reliable selector.
pci_display_ids() {
    ioreg -rc IOPCIDevice -d1 -l -w0 2>/dev/null | awk '
        function le16(h) { gsub(/[<>]/, "", h); return substr(h, 3, 2) substr(h, 1, 2) }
        /^[| +-]*\+-o / {
            if (vendor != "" && device != "" && class == "00000300")
                print vendor ":" device
            vendor = ""; device = ""; class = ""
        }
        /"vendor-id"/ { if (match($0, /<[0-9a-fA-F]+>/)) vendor = le16(substr($0, RSTART, RLENGTH)) }
        /"device-id"/ { if (match($0, /<[0-9a-fA-F]+>/)) device = le16(substr($0, RSTART, RLENGTH)) }
        /"class-code"/ { if (match($0, /<[0-9a-fA-F]+>/)) { h = substr($0, RSTART, RLENGTH); gsub(/[<>]/, "", h); class = h } }
        END { if (vendor != "" && device != "" && class == "00000300") print vendor ":" device }
    ' | sort -u
}

loaded_kext_line() {
    kmutil showloaded 2>/dev/null | grep -m1 -E "[[:space:]]$1[[:space:]]" || true
}

boot_args() {
    nvram boot-args 2>/dev/null | sed -e 's/^boot-args[[:space:]]*//' || true
}

has_boot_arg() {
    case " $(boot_args) " in
        *" $1 "*) return 0 ;;
        *) return 1 ;;
    esac
}

efi_config_path() {
    local p="/Volumes/EFI/EFI/OC/config.plist"
    [ -f "$p" ] && printf '%s\n' "$p"
}

latest_nvrmfb_backup() {
    local dir="${1:-${BACKUP_DIR:-$REPO_ROOT/backups/nvrmfb}}"
    [ -d "$dir" ] || return 0
    ls -1d "$dir"/*.kext 2>/dev/null | sort | tail -1 || true
}

# Print a compact value from `ioreg -rc Class -d1` for a key.
ioreg_value() {
    local klass="$1" key="$2"
    ioreg -rc "$klass" -d1 -l 2>/dev/null \
        | grep -m1 "\"$key\"" \
        | sed -e 's/.*= //' -e 's/^"//' -e 's/"$//' || true
}

# Count live instances of an IORegistry class (lines beginning with "+-o").
ioreg_count() {
    ioreg -rc "$1" 2>/dev/null | grep -c '^[| +-]*+-o ' || true
}

# ---------------------------------------------------------------------------
# EFI/OpenCore helpers (read-only unless the caller explicitly writes)
# ---------------------------------------------------------------------------
efi_kext_enabled() {
    local cfg="$1" bundle="$2" i=0 path enabled
    [ -f "$cfg" ] || return 2
    while true; do
        path="$(/usr/libexec/PlistBuddy -c "Print :Kernel:Add:$i:BundlePath" "$cfg" 2>/dev/null || true)"
        [ -n "$path" ] || return 1
        if [ "$path" = "$bundle" ]; then
            enabled="$(/usr/libexec/PlistBuddy -c "Print :Kernel:Add:$i:Enabled" "$cfg" 2>/dev/null || true)"
            [ "$enabled" = "true" ] && return 0 || return 1
        fi
        i=$((i + 1))
    done
}

fixpat_enabled() {
    local cfg="$1" i=0 comment enabled
    [ -f "$cfg" ] || return 2
    # Scan every Kernel > Patch entry. More than one "Fix PAT" variant may exist,
    # and an enabled later entry must not be hidden by a disabled earlier one.
    while true; do
        comment="$(/usr/libexec/PlistBuddy -c "Print :Kernel:Patch:$i:Comment" "$cfg" 2>/dev/null || true)"
        [ -n "$comment" ] || return 1
        case "$comment" in
            *"Fix PAT"*)
                enabled="$(/usr/libexec/PlistBuddy -c "Print :Kernel:Patch:$i:Enabled" "$cfg" 2>/dev/null || true)"
                if [ "$enabled" = "true" ]; then return 0; fi
                ;;
        esac
        i=$((i + 1))
    done
}
