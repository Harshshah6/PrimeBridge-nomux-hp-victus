#!/bin/bash
# Uninstall PrimeBridge: restore a stock NVRMFB and optionally disable the
# PrimeBridge kext in OpenCore.
#
# Usage:
#   sudo ./scripts/uninstall.sh [--restore PATH] [--efi] [--dry-run] [--yes]
#   ./scripts/uninstall.sh --list-backups
#
# Default behaviour (no --efi): restore the newest stock NVRMFB backup and
# rebuild the auxiliary kernel collection. EFI is not touched.
#
# --efi additionally:
#   * backs up EFI/OC/config.plist,
#   * sets the PrimeBridge.kext Kernel > Add entry to Enabled=false,
#   * moves EFI/OC/Kexts/PrimeBridge.kext into backups/efi/.
# It does not remove the entry or edit boot-args.
#
# This script does not reboot.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

BACKUP_DIR="${BACKUP_DIR:-$REPO_ROOT/backups/nvrmfb}"
RESTORE=""
DO_EFI=0
LIST_BACKUPS=0
DRY_RUN=0
ASSUME_YES=0
VERBOSE=0

usage() {
    cat <<'EOF'
Restore stock NVRMFB and optionally disable PrimeBridge in OpenCore.

Options:
  --restore PATH    Stock NVRMFB.kext to install (default: newest stock backup)
  --efi             Also disable PrimeBridge.kext in the mounted EFI
  --list-backups    List NVRMFB backups and exit
  --backup-dir DIR  Backup directory (default: <repo>/backups/nvrmfb)
  --dry-run         Print the actions without changing anything
  --yes             Do not ask for confirmation
  --verbose         Print each command
  -h, --help        This help

The script does not reboot. After it finishes, reboot and verify that the
stock NVRMFB loads. See docs/UNINSTALL.md.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --restore) [ $# -ge 2 ] || die "--restore needs a path"; RESTORE="$2"; shift 2 ;;
        --restore=*) RESTORE="${1#*=}"; shift ;;
        --efi) DO_EFI=1; shift ;;
        --list-backups) LIST_BACKUPS=1; shift ;;
        --backup-dir) [ $# -ge 2 ] || die "--backup-dir needs a path"; BACKUP_DIR="$2"; shift 2 ;;
        --backup-dir=*) BACKUP_DIR="${1#*=}"; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        --yes|-y) ASSUME_YES=1; shift ;;
        --verbose|-v) VERBOSE=1; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) die "unknown option: $1 (try --help)" ;;
        *) die "unexpected argument: $1" ;;
    esac
done

require_macos

if [ "$LIST_BACKUPS" = "1" ]; then
    if [ -d "$BACKUP_DIR" ]; then
        for k in "$BACKUP_DIR"/*.kext; do
            [ -d "$k" ] || continue
            ver="$(kext_version "$k")"
            if kext_is_patched "$k"; then pat="patched"; else pat="stock"; fi
            printf '%-60s %-8s %s\n' "$(basename "$k")" "${ver:-?}" "$pat"
        done
    else
        echo "no backups in $BACKUP_DIR"
    fi
    exit 0
fi

if [ -n "$RESTORE" ]; then
    [ -d "$RESTORE" ] || die "not a directory: $RESTORE"
else
    # Prefer the newest backup that is actually stock (and matches loaded NVRM if known).
    if [ -d "$BACKUP_DIR" ]; then
        NVRM_VER_CUR="$(loaded_kext_line com.nullmoth.NVRM | sed -n 's/.*(\([^)]*\)).*/\1/p')"
        while IFS= read -r k; do
            [ -d "$k" ] || continue
            if ! kext_is_patched "$k"; then
                if [ -z "$NVRM_VER_CUR" ] || [ "$(kext_version "$k")" = "$NVRM_VER_CUR" ]; then
                    RESTORE="$k"; break
                fi
                [ -n "$RESTORE" ] || RESTORE="$k"
            fi
        done <<EOF
$(ls -1d "$BACKUP_DIR"/*.kext 2>/dev/null | sort -r || true)
EOF
    fi
fi

if [ -z "$RESTORE" ]; then
    # Never silently use the legacy 2.6.6 root backup with NullMoth 3.4.1.
    if [ -d "$REPO_ROOT/NVRMFB-orig.kext" ]; then
        v="$(kext_version "$REPO_ROOT/NVRMFB-orig.kext")"
        if [ "$v" = "3.4.1" ]; then
            RESTORE="$REPO_ROOT/NVRMFB-orig.kext"
        else
            warn "$REPO_ROOT/NVRMFB-orig.kext is version ${v:-?}, not a 3.4.1 rollback; refusing to use it."
        fi
    fi
fi

if [ -z "$RESTORE" ]; then
    cat >&2 <<EOF
No stock NVRMFB backup found.

Pass the stock 3.4.1 kext explicitly, for example:
  sudo $0 --restore /path/to/NVRMFB-orig.kext

The stock NullMoth 3.4.1 build has md5 17905093ff181fadc0717bc761f0386d.
The repo-root NVRMFB-orig.kext is 2.6.6 and must not be used while NullMoth 3.4.1 is installed.
EOF
    exit 1
fi

[ -d "$RESTORE" ] || die "not a directory: $RESTORE"
if kext_is_patched "$RESTORE"; then
    die "$RESTORE still contains the nvfbforce patch; pass a stock kext for uninstall"
fi

RESTORE_VER="$(kext_version "$RESTORE")"
RESTORE_BIN="$(kext_binary "$RESTORE" 2>/dev/null || true)"
[ -n "$RESTORE_BIN" ] || die "no executable inside $RESTORE"
NVRM_VER="$(loaded_kext_line com.nullmoth.NVRM | sed -n 's/.*(\([^)]*\)).*/\1/p')"
if [ -n "$NVRM_VER" ] && [ "$NVRM_VER" != "$RESTORE_VER" ]; then
    die "loaded NullMoth NVRM is $NVRM_VER but the stock NVRMFB is $RESTORE_VER; install a matching stock build"
fi

CFG="$(efi_config_path || true)"

if [ "$DRY_RUN" != "1" ]; then
    require_root
fi

echo "stock NVRMFB: $RESTORE"
echo "version:      ${RESTORE_VER:-?}"
echo "binary md5:   $(md5_of "$RESTORE_BIN")"
if [ "$DO_EFI" = "1" ]; then
    echo "EFI changes:  yes"
    echo "EFI config:   ${CFG:-not mounted}"
else
    echo "EFI changes:  no"
fi

if [ "$ASSUME_YES" != "1" ]; then
    confirm "Restore the stock NVRMFB$([ "$DO_EFI" = "1" ] && echo ' and disable PrimeBridge in EFI')?" || die "aborted"
fi

# ---------------------------------------------------------------------------
# Optional EFI cleanup
# ---------------------------------------------------------------------------
if [ "$DO_EFI" = "1" ]; then
    [ -n "$CFG" ] || die "EFI is not mounted at /Volumes/EFI; mount it and retry, or omit --efi"
    [ -f "$CFG" ] || die "missing $CFG"

    EFI_BACKUP="$REPO_ROOT/backups/efi"
    STAMP="$(date +%Y%m%d-%H%M%S)"
    run mkdir -p "$EFI_BACKUP"
    run cp -p "$CFG" "$EFI_BACKUP/config.plist.$STAMP"
    echo "backed up config.plist to $EFI_BACKUP/config.plist.$STAMP"

    # Find the PrimeBridge.kext entry and disable it. PlistBuddy works on the
    # live plist and is available on every macOS install.
    i=0
    found=0
    while true; do
        path="$(/usr/libexec/PlistBuddy -c "Print :Kernel:Add:$i:BundlePath" "$CFG" 2>/dev/null || true)"
        [ -n "$path" ] || break
        if [ "$path" = "PrimeBridge.kext" ]; then
            found=1
            run /usr/libexec/PlistBuddy -c "Set :Kernel:Add:$i:Enabled false" "$CFG"
            echo "disabled Kernel > Add[$i] PrimeBridge.kext"
            break
        fi
        i=$((i + 1))
    done
    if [ "$found" = "0" ]; then
        warn "no PrimeBridge.kext entry found in Kernel > Add; nothing to disable"
    fi

    if [ -d "/Volumes/EFI/EFI/OC/Kexts/PrimeBridge.kext" ]; then
        run mkdir -p "$EFI_BACKUP/PrimeBridge-kext-$STAMP"
        run ditto "/Volumes/EFI/EFI/OC/Kexts/PrimeBridge.kext" "$EFI_BACKUP/PrimeBridge-kext-$STAMP"
        run rm -rf "/Volumes/EFI/EFI/OC/Kexts/PrimeBridge.kext"
        echo "moved PrimeBridge.kext to $EFI_BACKUP/PrimeBridge-kext-$STAMP"
    else
        warn "PrimeBridge.kext is not present in EFI/OC/Kexts"
    fi
fi

# ---------------------------------------------------------------------------
# Restore NVRMFB and rebuild the auxiliary kernel collection
# ---------------------------------------------------------------------------
args=(--kext "$RESTORE" --allow-stock --yes)
if [ "$DRY_RUN" = "1" ]; then args+=(--dry-run); fi
if [ "$VERBOSE" = "1" ]; then args+=(--verbose); fi
if [ -n "${BACKUP_DIR:-}" ]; then args+=(--backup-dir "$BACKUP_DIR"); fi

"$SCRIPT_DIR/install-nvrmfb.sh" "${args[@]}"

cat <<EOF

Next steps:
  1. Reboot.
  2. Verify the stock NVRMFB is loaded: kmutil showloaded | grep NVRMFB
  3. If you used --efi, PrimeBridge.kext is disabled in OpenCore and its copy is in $REPO_ROOT/backups/efi/.
  4. Boot-args can stay; they are harmless with the stock NVRMFB. Remove
     nvfbforce=1 if you want a clean configuration.

EOF
