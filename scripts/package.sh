#!/bin/bash
# Build a release zip with PrimeBridge, the patched NVRMFB and the stock
# rollback kext.
#
# Usage:
#   ./scripts/package.sh --stock-kext /path/to/NVRMFB-orig.kext [--version 0.4.9]
#                        [--out PATH] [--no-build] [--force]
#
# The stock rollback is deliberately required: the repo-root NVRMFB-orig.kext is
# NullMoth 2.6.6 and is not a valid 3.4.1 rollback.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

VERSION="$(sed -n 's/.*PRIMEBRIDGE_VERSION "\(.*\)".*/\1/p' "$REPO_ROOT/PrimeBridge-source/src/version.h" | head -1)"
NVFB="$REPO_ROOT/NVRMFB-3.4.1.kext"
STOCK=""
OUT=""
BUILD=1
FORCE=0
DRY_RUN=0

usage() {
    cat <<'EOF'
Build a PrimeBridge release zip.

Options:
  --stock-kext PATH  Stock NullMoth 3.4.1 NVRMFB for rollback (required unless
                     a valid NVRMFB-orig.kext exists at the repo root)
  --nvrmfb PATH      Patched NVRMFB (default: NVRMFB-3.4.1.kext)
  --version VER      Override the version from src/version.h
  --out PATH         Output zip (default: release/PrimeBridge-<version>.zip)
  --no-build         Use the existing PrimeBridge build
  --force            Overwrite an existing zip/staging directory
  --dry-run          Print the staging actions without writing the zip
  -h, --help         This help
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --stock-kext) [ $# -ge 2 ] || die "--stock-kext needs a path"; STOCK="$2"; shift 2 ;;
        --stock-kext=*) STOCK="${1#*=}"; shift ;;
        --nvrmfb) [ $# -ge 2 ] || die "--nvrmfb needs a path"; NVFB="$2"; shift 2 ;;
        --nvrmfb=*) NVFB="${1#*=}"; shift ;;
        --version) [ $# -ge 2 ] || die "--version needs a value"; VERSION="$2"; shift 2 ;;
        --version=*) VERSION="${1#*=}"; shift ;;
        --out) [ $# -ge 2 ] || die "--out needs a path"; OUT="$2"; shift 2 ;;
        --out=*) OUT="${1#*=}"; shift ;;
        --no-build) BUILD=0; shift ;;
        --force) FORCE=1; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
done

[ -n "$VERSION" ] || die "could not determine the version"
[ -d "$NVFB" ] || die "missing patched NVRMFB: $NVFB"

if [ -z "$STOCK" ]; then
    if [ -d "$REPO_ROOT/NVRMFB-orig.kext" ] && [ "$(kext_version "$REPO_ROOT/NVRMFB-orig.kext")" = "3.4.1" ]; then
        STOCK="$REPO_ROOT/NVRMFB-orig.kext"
    else
        cat >&2 <<EOF
A stock NullMoth 3.4.1 rollback kext is required.

Pass it explicitly, for example:
  ./scripts/package.sh --stock-kext /path/to/NVRMFB-orig.kext

The stock 3.4.1 build used by this project has md5
17905093ff181fadc0717bc761f0386d. The repo-root NVRMFB-orig.kext is 2.6.6
and must not be shipped as a 3.4.1 rollback.
EOF
        exit 1
    fi
fi

[ -d "$STOCK" ] || die "missing stock NVRMFB: $STOCK"

NV_VER="$(kext_version "$NVFB")"
ST_VER="$(kext_version "$STOCK")"
[ "$NV_VER" = "3.4.1" ] || die "patched NVRMFB is version ${NV_VER:-?}, expected 3.4.1"
[ "$ST_VER" = "$NV_VER" ] || die "stock rollback is version ${ST_VER:-?}, expected $NV_VER"
kext_is_patched "$NVFB" || die "the patched NVRMFB has no nvfbforce marker"
if kext_is_patched "$STOCK"; then die "the stock rollback still has the nvfbforce marker"; fi

if [ "$DRY_RUN" = "1" ]; then
    info "dry run: skipping the build (use --no-build to make this explicit)"
elif [ "$BUILD" = "1" ]; then
    "$SCRIPT_DIR/build.sh"
fi

PB="$REPO_ROOT/PrimeBridge-source/build/PrimeBridge.kext"
[ -d "$PB" ] || PB="$REPO_ROOT/PrimeBridge-source/dist/PrimeBridge.kext"
[ -d "$PB" ] || die "no PrimeBridge build found; run ./scripts/build.sh first"
[ "$(kext_version "$PB")" = "$VERSION" ] || die "PrimeBridge build is $(kext_version "$PB"), expected $VERSION"

STAGE="$REPO_ROOT/release/PrimeBridge-$VERSION"
[ -n "$OUT" ] || OUT="$REPO_ROOT/release/PrimeBridge-$VERSION.zip"

if [ -e "$OUT" ] && [ "$FORCE" != "1" ]; then
    die "$OUT already exists; pass --force to overwrite"
fi
if [ -e "$STAGE" ] && [ "$FORCE" != "1" ]; then
    die "$STAGE already exists; pass --force to overwrite"
fi

echo "packaging PrimeBridge $VERSION"
run rm -rf "$STAGE"
run mkdir -p "$STAGE/scripts/lib" "$STAGE/docs"

run ditto "$PB" "$STAGE/PrimeBridge.kext"
run ditto "$NVFB" "$STAGE/NVRMFB.kext"
run ditto "$STOCK" "$STAGE/NVRMFB-orig.kext"
run cp -p "$REPO_ROOT/scripts/install-nvrmfb.sh" "$STAGE/scripts/install-nvrmfb.sh"
run cp -p "$REPO_ROOT/scripts/uninstall.sh"      "$STAGE/scripts/uninstall.sh"
run cp -p "$REPO_ROOT/scripts/doctor.sh"         "$STAGE/scripts/doctor.sh"
run cp -p "$REPO_ROOT/scripts/lib/common.sh"     "$STAGE/scripts/lib/common.sh"
# Keep the historical top-level entry point working in the unpacked release.
run cp -p "$REPO_ROOT/install-nvrmfb.sh"         "$STAGE/install-nvrmfb.sh"
run chmod +x "$STAGE/install-nvrmfb.sh" "$STAGE/scripts/install-nvrmfb.sh" "$STAGE/scripts/uninstall.sh" "$STAGE/scripts/doctor.sh"
run cp -p "$REPO_ROOT/README.md" "$STAGE/README.md"
run cp -p "$REPO_ROOT/CHANGELOG.md" "$STAGE/CHANGELOG.md"
run cp -p "$REPO_ROOT/LICENSE" "$STAGE/LICENSE"
run cp -p "$REPO_ROOT/NVRMFB-patch/NullMoth-LICENSE" "$STAGE/NullMoth-LICENSE"
run cp -p "$REPO_ROOT/NVRMFB-patch/NullMoth-NOTICE"  "$STAGE/NullMoth-NOTICE"
run ditto "$REPO_ROOT/docs" "$STAGE/docs"
run find "$STAGE" -name .DS_Store -delete

if [ "$DRY_RUN" != "1" ]; then
    PB_BIN="$(kext_binary "$STAGE/PrimeBridge.kext")"
    NV_BIN="$(kext_binary "$STAGE/NVRMFB.kext")"
    ST_BIN="$(kext_binary "$STAGE/NVRMFB-orig.kext")"
    {
        printf '%s  %s\n' "$(md5_of "$PB_BIN")" "PrimeBridge.kext/Contents/MacOS/$(basename "$PB_BIN")"
        printf '%s  %s\n' "$(md5_of "$NV_BIN")" "NVRMFB.kext/Contents/MacOS/$(basename "$NV_BIN")"
        printf '%s  %s\n' "$(md5_of "$ST_BIN")" "NVRMFB-orig.kext/Contents/MacOS/$(basename "$ST_BIN")"
        printf '%s  %s\n' "$(md5_of "$STAGE/install-nvrmfb.sh")" "install-nvrmfb.sh"
        (cd "$STAGE" && find scripts -maxdepth 2 -type f | sort | while IFS= read -r f; do
            printf '%s  %s\n' "$(md5_of "$STAGE/$f")" "$f"
        done)
    } > "$STAGE/MD5SUMS.txt"
    echo "wrote $STAGE/MD5SUMS.txt"
fi

run rm -f "$OUT"
run ditto -c -k --sequesterRsrc --keepParent "$STAGE" "$OUT"

if [ "$DRY_RUN" != "1" ]; then
    echo "zip:   $OUT"
    echo "md5:   $(md5_of "$OUT")"
    echo "size:  $(stat -f%z "$OUT") bytes"
    echo
    echo "contents:"
    (cd "$STAGE" && find . -maxdepth 2 -not -name '.DS_Store' | sort | sed 's|^\./|  |')
fi
