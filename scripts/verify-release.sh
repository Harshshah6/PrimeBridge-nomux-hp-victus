#!/bin/bash
# Verify PrimeBridge/NVRMFB release artifacts without installing them.
#
# Usage:
#   ./scripts/verify-release.sh [--primebridge PATH] [--nvrmfb PATH]
#                               [--stock PATH] [--patch PATH] [--source PATH]
#
# Checks versions, bundle IDs, md5s, the nvfbforce marker, the no-FP rule, and
# optionally that the patch applies to a NullMoth source tree.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

PB="$REPO_ROOT/PrimeBridge-source/build/PrimeBridge.kext"
NVFB="$REPO_ROOT/NVRMFB-3.4.1.kext"
STOCK=""
PATCH="$REPO_ROOT/NVRMFB-patch/nvfbforce-2.9.patch"
SOURCE=""
FAILS=0
WARNS=0

usage() {
    cat <<'EOF'
Verify PrimeBridge/NVRMFB artifacts.

Options:
  --primebridge PATH  PrimeBridge.kext (default: PrimeBridge-source/build)
  --nvrmfb PATH       Patched NVRMFB (default: NVRMFB-3.4.1.kext)
  --stock PATH        Stock NVRMFB rollback (optional)
  --patch PATH        nvfbforce patch (default: NVRMFB-patch/nvfbforce-2.9.patch)
  --source PATH       NullMoth checkout; runs `git apply --check` on the patch
  -h, --help          This help
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --primebridge) [ $# -ge 2 ] || die "--primebridge needs a path"; PB="$2"; shift 2 ;;
        --primebridge=*) PB="${1#*=}"; shift ;;
        --nvrmfb) [ $# -ge 2 ] || die "--nvrmfb needs a path"; NVFB="$2"; shift 2 ;;
        --nvrmfb=*) NVFB="${1#*=}"; shift ;;
        --stock) [ $# -ge 2 ] || die "--stock needs a path"; STOCK="$2"; shift 2 ;;
        --stock=*) STOCK="${1#*=}"; shift ;;
        --patch) [ $# -ge 2 ] || die "--patch needs a path"; PATCH="$2"; shift 2 ;;
        --patch=*) PATCH="${1#*=}"; shift ;;
        --source) [ $# -ge 2 ] || die "--source needs a path"; SOURCE="$2"; shift 2 ;;
        --source=*) SOURCE="${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
done

pass() { ok "$*"; }
warn_check() { WARNS=$((WARNS + 1)); warn "$*"; }
fail_check() { FAILS=$((FAILS + 1)); fail "$*"; }

section "PrimeBridge"
if [ -d "$PB" ]; then
    PBBIN="$(kext_binary "$PB" 2>/dev/null || true)"
    if [ -z "$PBBIN" ]; then
        fail_check "no executable in $PB"
    else
        PBVER="$(kext_version "$PB")"
        PBID="$(kext_id "$PB")"
        PBMD5="$(md5_of "$PBBIN")"
        printf 'path:    %s\nversion: %s\nid:      %s\nmd5:     %s\n' "$PB" "${PBVER:-?}" "${PBID:-?}" "$PBMD5"
        [ "$PBVER" = "0.4.9" ] && pass "PrimeBridge version 0.4.9" || fail_check "PrimeBridge version ${PBVER:-?}, expected 0.4.9"
        [ "$PBID" = "com.myvo.PrimeBridge" ] && pass "PrimeBridge bundle id" || fail_check "unexpected bundle id ${PBID:-?}"
        [ "$PBMD5" = "f1a0643cbc15e1c1121886d1c488dd51" ] && pass "matches the verified 0.4.9 binary" || warn_check "md5 differs from the verified 0.4.9 binary (rebuild?)"
        FP="$(otool -tV "$PBBIN" 2>/dev/null | grep -cE 'cvtsi2sd|divsd' || true)"
        [ "${FP:-0}" -eq 0 ] 2>/dev/null && pass "no floating-point instructions" || fail_check "floating-point instructions in kernel code ($FP)"
    fi
else
    fail_check "missing $PB"
fi

section "NVRMFB (patched)"
if [ -d "$NVFB" ]; then
    NVBIN="$(kext_binary "$NVFB" 2>/dev/null || true)"
    if [ -z "$NVBIN" ]; then
        fail_check "no executable in $NVFB"
    else
        NVVER="$(kext_version "$NVFB")"
        NVID="$(kext_id "$NVFB")"
        NVMD5="$(md5_of "$NVBIN")"
        printf 'path:    %s\nversion: %s\nid:      %s\nmd5:     %s\n' "$NVFB" "${NVVER:-?}" "${NVID:-?}" "$NVMD5"
        [ "$NVVER" = "3.4.1" ] && pass "NVRMFB version 3.4.1" || fail_check "NVRMFB version ${NVVER:-?}, expected 3.4.1"
        [ "$NVID" = "com.nullmoth.NVRMFB" ] && pass "NVRMFB bundle id" || fail_check "unexpected bundle id ${NVID:-?}"
        if kext_is_patched "$NVFB"; then pass "nvfbforce marker present"; else fail_check "nvfbforce marker missing (stock kext)"; fi
        [ "$NVMD5" = "45d6d7f72010a95d243d8cc01a74d0fe" ] && pass "matches the verified patched 3.4.1 binary" || warn_check "md5 differs from the verified patched 3.4.1 binary (rebuild?)"
    fi
else
    fail_check "missing $NVFB"
fi

section "NVRMFB (stock rollback)"
if [ -n "$STOCK" ] && [ -d "$STOCK" ]; then
    SBIN="$(kext_binary "$STOCK" 2>/dev/null || true)"
    if [ -z "$SBIN" ]; then
        fail_check "no executable in $STOCK"
    else
        SVER="$(kext_version "$STOCK")"
        SID="$(kext_id "$STOCK")"
        SMD5="$(md5_of "$SBIN")"
        printf 'path:    %s\nversion: %s\nid:      %s\nmd5:     %s\n' "$STOCK" "${SVER:-?}" "${SID:-?}" "$SMD5"
        [ "$SVER" = "3.4.1" ] && pass "stock rollback version 3.4.1" || fail_check "stock rollback version ${SVER:-?}, expected 3.4.1"
        [ "$SID" = "com.nullmoth.NVRMFB" ] && pass "stock rollback bundle id" || fail_check "unexpected bundle id ${SID:-?}"
        if kext_is_patched "$STOCK"; then fail_check "stock rollback still contains nvfbforce"; else pass "stock rollback has no nvfbforce marker"; fi
        [ "$SMD5" = "17905093ff181fadc0717bc761f0386d" ] && pass "matches the verified stock 3.4.1 binary" || warn_check "md5 differs from the verified stock 3.4.1 binary"
    fi
elif [ -n "$STOCK" ]; then
    fail_check "missing $STOCK"
else
    info "no --stock path given; skipped the rollback check"
fi

section "Patch"
if [ -f "$PATCH" ]; then
    pass "patch file present: $PATCH"
    if [ -n "$SOURCE" ]; then
        if git -C "$SOURCE" apply --check "$PATCH" 2>/dev/null; then
            pass "patch applies cleanly to $SOURCE"
        else
            fail_check "patch does not apply to $SOURCE (wrong NullMoth tag?)"
        fi
    else
        info "pass --source /path/to/nullmoth-checkout to test that the patch applies"
    fi
else
    fail_check "missing patch: $PATCH"
fi

section "Summary"
printf 'warnings: %d, failures: %d\n' "$WARNS" "$FAILS"
if [ "$FAILS" -gt 0 ]; then exit 2; elif [ "$WARNS" -gt 0 ]; then exit 1; else exit 0; fi
