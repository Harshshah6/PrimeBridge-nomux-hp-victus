#!/bin/bash
# Install (or roll back) the patched NullMoth NVRMFB framebuffer.
#
# Usage:
#   sudo ./scripts/install-nvrmfb.sh [--kext PATH] [--dry-run] [--yes]
#   sudo ./scripts/install-nvrmfb.sh --rollback [--dry-run] [--yes]
#   ./scripts/install-nvrmfb.sh --list-backups
#
# The default source is NVRMFB-3.4.1.kext (the verified patched 3.4.1 build), not
# the legacy root NVRMFB.kext (2.7.2). The current /Library/Extensions copy is
# backed up under backups/nvrmfb/ before it is replaced.
#
# This script does not reboot. It does not touch EFI, boot-args, or PrimeBridge.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

DEST="/Library/Extensions/NVRMFB.kext"
KC="/Library/KernelCollections/AuxiliaryKernelExtensions.kc"
BOOTKC="/System/Library/KernelCollections/BootKernelExtensions.kc"
SYSKC="/System/Library/KernelCollections/SystemKernelExtensions.kc"
BACKUP_DIR="${BACKUP_DIR:-$REPO_ROOT/backups/nvrmfb}"
SRC=""
ROLLBACK=0
ALLOW_STOCK=0
LIST_BACKUPS=0
DRY_RUN=0
ASSUME_YES=0
VERBOSE=0

usage() {
    cat <<'EOF'
Install the patched NVRMFB.kext (NullMoth 3.4.1 + nvfbforce) into /Library/Extensions.

Options:
  --kext PATH       Source .kext (default: NVRMFB-3.4.1.kext)
  --rollback        Restore the newest backup from backups/nvrmfb/
  --list-backups    Show the available backups and exit
  --allow-stock     Permit installing a stock (unpatched) NVRMFB, e.g. rollback
  --backup-dir DIR  Where to keep backups (default: <repo>/backups/nvrmfb)
  --dry-run         Print the actions without changing anything
  --yes             Do not ask for confirmation
  --verbose         Print each command as it runs
  -h, --help        This help

The script rebuilds the auxiliary kernel collection. Reboot after it finishes.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --kext) [ $# -ge 2 ] || die "--kext needs a path"; SRC="$2"; shift 2 ;;
        --kext=*) SRC="${1#*=}"; shift ;;
        --rollback) ROLLBACK=1; shift ;;
        --list-backups) LIST_BACKUPS=1; shift ;;
        --allow-stock) ALLOW_STOCK=1; shift ;;
        --backup-dir) [ $# -ge 2 ] || die "--backup-dir needs a path"; BACKUP_DIR="$2"; shift 2 ;;
        --backup-dir=*) BACKUP_DIR="${1#*=}"; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        --yes|-y) ASSUME_YES=1; shift ;;
        --verbose|-v) VERBOSE=1; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) die "unknown option: $1 (try --help)" ;;
        *) [ -z "$SRC" ] || die "only one source kext may be given"; SRC="$1"; shift ;;
    esac
done

if [ "$LIST_BACKUPS" = "1" ]; then
    if [ -d "$BACKUP_DIR" ]; then
        find "$BACKUP_DIR" -maxdepth 1 -name '*.kext' -type d -print | sort
    else
        echo "no backups in $BACKUP_DIR"
    fi
    exit 0
fi

require_macos

if [ "$ROLLBACK" = "1" ]; then
    [ -z "$SRC" ] || die "--rollback and --kext are mutually exclusive"
    SRC="$(latest_nvrmfb_backup "$BACKUP_DIR")"
    [ -n "$SRC" ] || die "no backup found under $BACKUP_DIR; pass --kext PATH"
    # A rollback may legitimately restore a stock backup; the stock guard exists
    # to stop an accidental stock install, not an explicit --rollback.
    ALLOW_STOCK=1
    echo "rollback source: $SRC"
fi

if [ -z "$SRC" ]; then
    if [ -d "$REPO_ROOT/NVRMFB-3.4.1.kext" ]; then
        SRC="$REPO_ROOT/NVRMFB-3.4.1.kext"
    else
        # Do not silently fall back to the legacy repo-root NVRMFB.kext (2.7.2).
        # A wrong version can fail to load and is harder to diagnose than a
        # clear "pass --kext PATH" error.
        die "NVRMFB-3.4.1.kext is not present; pass --kext PATH to the correct build"
    fi
fi

[ -d "$SRC" ] || die "not a directory: $SRC"
[ -f "$SRC/Contents/Info.plist" ] || die "not a kext (no Contents/Info.plist): $SRC"
SRC_BIN="$(kext_binary "$SRC" 2>/dev/null || true)"
[ -n "$SRC_BIN" ] || die "no executable inside $SRC/Contents/MacOS"
SRC_VER="$(kext_version "$SRC")"
SRC_ID="$(kext_id "$SRC")"
SRC_MD5="$(md5_of "$SRC_BIN")"
SRC_PATCHED=0
if kext_is_patched "$SRC"; then SRC_PATCHED=1; fi

echo "source:       $SRC"
echo "bundle id:    ${SRC_ID:-?}"
echo "version:      ${SRC_VER:-?}"
echo "binary md5:   $SRC_MD5"
echo "nvfbforce:    $([ "$SRC_PATCHED" = "1" ] && echo yes || echo no)"

if [ "$SRC_ID" != "com.nullmoth.NVRMFB" ]; then
    die "unexpected bundle identifier: ${SRC_ID:-missing}"
fi

if [ "$SRC_PATCHED" = "0" ] && [ "$ALLOW_STOCK" = "0" ]; then
    die "this is a stock NVRMFB (no nvfbforce marker). Pass --allow-stock only for a deliberate rollback."
fi

NVRM_VER="$(loaded_kext_line com.nullmoth.NVRM | sed -n 's/.*(\([^)]*\)).*/\1/p')"
if [ -n "$NVRM_VER" ] && [ -n "$SRC_VER" ] && [ "$NVRM_VER" != "$SRC_VER" ]; then
    warn "loaded NullMoth NVRM is $NVRM_VER, but the source NVRMFB is $SRC_VER."
    warn "A mismatched NVRMFB can fail to load. Match the versions unless you are rolling back."
    [ "$ASSUME_YES" = "1" ] || confirm "Continue with the mismatch?" || die "aborted"
fi

# ---------------------------------------------------------------------------
# Confirm and back up
# ---------------------------------------------------------------------------
echo
echo "destination:  $DEST"
echo "backup dir:   $BACKUP_DIR"
echo "kernel coll:  $KC"

if [ "$DRY_RUN" != "1" ]; then
    require_root "$@"
fi

if [ "$ASSUME_YES" != "1" ]; then
    confirm "Replace $DEST and rebuild the auxiliary kernel collection?" || die "aborted"
fi

if [ -d "$DEST" ]; then
    OLD_VER="$(kext_version "$DEST")"
    OLD_BIN="$(kext_binary "$DEST" 2>/dev/null || true)"
    OLD_MD5="$(md5_of "$OLD_BIN" 2>/dev/null || echo missing)"
    STAMP="$(date +%Y%m%d-%H%M%S)-$$"
    BACKUP="$BACKUP_DIR/NVRMFB-${OLD_VER:-unknown}-${STAMP}.kext"
    run mkdir -p "$BACKUP_DIR"
    echo "backing up the current NVRMFB ($OLD_VER, $OLD_MD5) to $BACKUP"
    run ditto "$DEST" "$BACKUP"
    run chown -R root:wheel "$BACKUP"
    run chmod -R 755 "$BACKUP"
    # Keep a stable pointer for humans and for --rollback if names change.
    if [ "$DRY_RUN" != "1" ]; then
        ln -sfn "$(basename "$BACKUP")" "$BACKUP_DIR/latest" 2>/dev/null || true
    fi
else
    warn "$DEST does not exist; there is nothing to back up"
fi

# ---------------------------------------------------------------------------
# Install
# ---------------------------------------------------------------------------
run rm -rf "$DEST"
run ditto "$SRC" "$DEST"
run chown -R root:wheel "$DEST"
run chmod -R 755 "$DEST"

if [ "$DRY_RUN" != "1" ]; then
    NEW_BIN="$(kext_binary "$DEST" 2>/dev/null || true)"
    NEW_MD5="$(md5_of "$NEW_BIN" 2>/dev/null || echo missing)"
    [ "$NEW_MD5" = "$SRC_MD5" ] || die "copy verification failed: $NEW_MD5 != $SRC_MD5"
    echo "installed md5: $NEW_MD5"
fi

# ---------------------------------------------------------------------------
# Rebuild the auxiliary kernel collection
# ---------------------------------------------------------------------------
run kmutil create -n aux --allow-missing-kdk \
    -B "$BOOTKC" \
    -S "$SYSKC" \
    -A "$KC" \
    -r /Library/Extensions

if [ "$DRY_RUN" != "1" ]; then
    PATCH_COUNT="$(LC_ALL=C grep -a -c nvfbforce "$KC" 2>/dev/null || true)"
    echo "nvfbforce in the auxiliary collection: ${PATCH_COUNT:-0} (0 = not patched)"
    if [ "$SRC_PATCHED" = "1" ] && [ "${PATCH_COUNT:-0}" -eq 0 ] 2>/dev/null; then
        die "the rebuilt collection does not contain nvfbforce; do not reboot into it without checking"
    fi
    if [ "$SRC_PATCHED" = "0" ] && [ "${PATCH_COUNT:-0}" -gt 0 ] 2>/dev/null; then
        warn "the collection still contains the nvfbforce marker after a stock install; verify before rebooting"
    fi
fi

cat <<EOF

Next steps:
  1. Approve the kernel extension in System Settings > Privacy & Security if macOS asks.
  2. Reboot.
  3. Run: ./scripts/doctor.sh
  4. If the panel is black, use the recovery steps in docs/TROUBLESHOOTING.md.

EOF
