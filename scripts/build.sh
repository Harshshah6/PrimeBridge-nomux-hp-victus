#!/bin/bash
# Build PrimeBridge.kext with the Command Line Tools (no Xcode required).
#
# Usage: ./scripts/build.sh [--sdk PATH] [--clean] [--verbose]
#
# Output: PrimeBridge-source/build/PrimeBridge.kext and dist/PrimeBridge.kext.
# This script only builds; it never installs or touches EFI.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

SDK="${SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk}"
CLEAN=0
VERBOSE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --sdk) [ $# -ge 2 ] || die "--sdk needs a path"; SDK="$2"; shift 2 ;;
        --sdk=*) SDK="${1#*=}"; shift ;;
        --clean) CLEAN=1; shift ;;
        --verbose|-v) VERBOSE=1; shift ;;
        -h|--help) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
done

require_macos
[ -d "$SDK" ] || die "SDK not found: $SDK (set SDK=... or pass --sdk)"

SRC="$REPO_ROOT/PrimeBridge-source"
[ -f "$SRC/build.sh" ] || die "missing $SRC/build.sh"

VERSION="$(sed -n 's/.*PRIMEBRIDGE_VERSION "\(.*\)".*/\1/p' "$SRC/src/version.h" | head -1)"
[ -n "$VERSION" ] || die "could not read PRIMEBRIDGE_VERSION from src/version.h"

echo "PrimeBridge $VERSION"
echo "SDK: $SDK"

if [ "$CLEAN" = "1" ]; then
    run rm -rf "$SRC/build" "$SRC/dist"
fi

(
    cd "$SRC"
    if [ "$VERBOSE" = "1" ]; then
        SDK="$SDK" sh ./build.sh
    else
        SDK="$SDK" sh ./build.sh >/tmp/primebridge-build.log 2>&1 || {
            cat /tmp/primebridge-build.log >&2
            die "build failed (full log: /tmp/primebridge-build.log)"
        }
        tail -20 /tmp/primebridge-build.log
    fi
)

KEXT="$SRC/build/PrimeBridge.kext"
[ -d "$KEXT" ] || die "build did not produce $KEXT"

BIN="$(kext_binary "$KEXT")"
[ -n "$BIN" ] || die "no executable in $KEXT"
KV="$(kext_version "$KEXT")"
[ "$KV" = "$VERSION" ] || die "built Info.plist version $KV does not match version.h $VERSION"
[ "$(kext_id "$KEXT")" = "com.myvo.PrimeBridge" ] || die "unexpected bundle identifier"

FP="$(otool -tV "$BIN" 2>/dev/null | grep -cE 'cvtsi2sd|divsd' || true)"
[ "${FP:-0}" -eq 0 ] 2>/dev/null || die "floating-point instructions found in kernel code ($FP); kernel code must not use FP"

echo "binary: $BIN"
echo "md5:    $(md5_of "$BIN")"
echo "FP:     ${FP:-0} (must be 0)"
echo "built:  $KEXT"
echo "dist:   $SRC/dist/PrimeBridge.kext"
