#!/bin/bash
# PrimeBridge doctor: read-only health check.
#
# Usage: ./scripts/doctor.sh [--no-color] [--verbose]
#
# Exit status: 0 = all checks pass, 1 = warnings, 2 = failures.
# This script never writes to EFI, /Library/Extensions, NVRAM or the kexts.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

VERBOSE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --no-color) NO_COLOR=1; C_RESET='' C_BOLD='' C_RED='' C_GREEN='' C_YELLOW='' C_BLUE='' C_DIM='' ;;
        --verbose|-v) VERBOSE=1 ;;
        -h|--help)
            sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

require_macos

FAILS=0
WARNS=0
PASSES=0

pass() { PASSES=$((PASSES + 1)); ok "$*"; }
warn_check() { WARNS=$((WARNS + 1)); warn "$*"; }
fail_check() { FAILS=$((FAILS + 1)); fail "$*"; }

printf '%sPrimeBridge doctor%s\n' "$C_BOLD" "$C_RESET"
printf 'repo: %s\n' "$REPO_ROOT"
printf 'time: %s\n' "$(date '+%Y-%m-%d %H:%M:%S %Z')"

# ---------------------------------------------------------------------------
section "System"
# ---------------------------------------------------------------------------
printf 'macOS:  %s (%s)\n' "$(sw_vers -productVersion 2>/dev/null || echo unknown)" \
    "$(sw_vers -buildVersion 2>/dev/null || echo unknown)"
printf 'arch:   %s\n' "$(uname -m)"
printf 'kernel: %s\n' "$(uname -r)"
printf 'CPU:    %s\n' "$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)"
printf 'model:  %s (OpenCore SMBIOS)\n' "$(sysctl -n hw.model 2>/dev/null || echo unknown)"

if [ "$(uname -m)" = "x86_64" ]; then
    pass "x86_64 userspace"
else
    fail_check "unexpected architecture: $(uname -m)"
fi

# ---------------------------------------------------------------------------
section "Hardware"
# ---------------------------------------------------------------------------
GPUS="$(pci_display_ids)"
if [ -n "$GPUS" ]; then
    printf 'PCI display devices:\n'
    printf '%s\n' "$GPUS" | sed 's/^/  /'
else
    warn_check "could not read the display-class PCI IDs from ioreg"
fi

case "$GPUS" in
    *"1002:1901"*) pass "Radeon 740M / HawkPoint2 iGPU present (1002:1901)" ;;
    *"1002:15bf"*|*"1002:15c8"*|*"1002:1900"*) pass "supported Phoenix/HawkPoint iGPU present" ;;
    *"1002:1681"*) pass "Radeon 680M iGPU present (1002:1681)" ;;
    *) warn_check "iGPU is not a known PrimeBridge layout (1002:1681/15BF/15C8/1900/1901)" ;;
esac

case "$GPUS" in
    *"10de:28a1"*) pass "RTX 4050 Laptop GPU present (10de:28a1)" ;;
    *) info "NVIDIA GPU PCI ID is not 10de:28a1; check that NullMoth supports it" ;;
esac

# ---------------------------------------------------------------------------
section "Boot arguments"
# ---------------------------------------------------------------------------
ARGS="$(boot_args)"
if [ -z "$ARGS" ]; then
    fail_check "nvram boot-args is empty; PrimeBridge cannot work"
else
    printf '%s\n' "$ARGS" | fold -s -w 100 | sed 's/^/  /'

    has_boot_arg "nvfb=1"      && pass "nvfb=1 (NullMoth framebuffer)"       || fail_check "missing nvfb=1"
    has_boot_arg "nvaccel=1"   && pass "nvaccel=1 (NullMoth accelerator)"    || fail_check "missing nvaccel=1"
    if has_boot_arg "nvfbforce=3"; then
        pass "nvfbforce=3 (multi-display hotplug-priority forced internal head)"
    elif has_boot_arg "nvfbforce=2"; then
        pass "nvfbforce=2 (multi-display forced internal head + real displays)"
    elif has_boot_arg "nvfbforce=1"; then
        pass "nvfbforce=1 (single-display fake internal head)"
    else
        fail_check "missing nvfbforce=1/2/3"
    fi
    has_boot_arg "nvcursor=0"  && pass "nvcursor=0 (software cursor)"        || warn_check "missing nvcursor=0; hardware cursor may be invisible"
    if has_boot_arg "nvfbheads=2" || has_boot_arg "nvfbheads=4"; then
        pass "nvfbheads is set (room for multiple heads)"
    else
        info "nvfbheads=2 is recommended for multi-display + faster startup"
    fi

    if has_boot_arg "-primeoff"; then
        fail_check "-primeoff is present: PrimeBridge is disabled"
    fi
    if has_boot_arg "primecarve=0"; then
        warn_check "primecarve=0: direct mode is disabled for this boot"
    fi

    case "$ARGS" in
        *"primehz="*) pass "primehz is set: $(printf '%s' "$ARGS" | tr ' ' '\n' | grep '^primehz=' | tail -1)" ;;
        *) info "primehz is not set; default is 60 Hz (the test machine uses 144)" ;;
    esac
fi

# ---------------------------------------------------------------------------
section "Loaded kexts"
# ---------------------------------------------------------------------------
LOADED="$(kmutil showloaded 2>/dev/null || true)"
if [ -z "$LOADED" ]; then
    fail_check "kmutil showloaded returned nothing"
else
    for id in com.nullmoth.NVRM com.nullmoth.NVRMFB com.nullmoth.NVAccel com.nullmoth.NVRMAGDC com.myvo.PrimeBridge; do
        line="$(printf '%s\n' "$LOADED" | grep -m1 -E "[[:space:]]${id}[[:space:]]" || true)"
        if [ -z "$line" ]; then
            fail_check "$id is not loaded"
        else
            ver="$(printf '%s\n' "$line" | sed -n 's/.*(\([^)]*\)).*/\1/p')"
            printf '%-24s %s\n' "$id" "${ver:-?}"
        fi
    done

    NVRMFB_VER="$(printf '%s\n' "$LOADED" | grep -m1 'com.nullmoth.NVRMFB ' | sed -n 's/.*(\([^)]*\)).*/\1/p')"
    NVRM_VER="$(printf '%s\n' "$LOADED" | grep -m1 'com.nullmoth.NVRM ' | sed -n 's/.*(\([^)]*\)).*/\1/p')"
    PB_VER="$(printf '%s\n' "$LOADED" | grep -m1 'com.myvo.PrimeBridge ' | sed -n 's/.*(\([^)]*\)).*/\1/p')"

    [ "$NVRM_VER" = "3.4.1" ] && pass "NullMoth NVRM is 3.4.1" || warn_check "NullMoth NVRM is ${NVRM_VER:-missing}, expected 3.4.1"
    [ "$NVRMFB_VER" = "3.4.1" ] && pass "NVRMFB is 3.4.1" || fail_check "NVRMFB is ${NVRMFB_VER:-missing}, expected 3.4.1"
    [ "$PB_VER" = "0.4.9" ] && pass "PrimeBridge is 0.4.9" || warn_check "PrimeBridge is ${PB_VER:-missing}, expected 0.4.9"
fi

# ---------------------------------------------------------------------------
section "Installed NVRMFB"
# ---------------------------------------------------------------------------
INST="/Library/Extensions/NVRMFB.kext"
EXPECTED_NVRMFB_MD5="45d6d7f72010a95d243d8cc01a74d0fe"
if [ -d "$INST" ]; then
    IVER="$(kext_version "$INST")"
    IEXEC="$(kext_binary "$INST" 2>/dev/null || true)"
    IMD5="$(md5_of "$IEXEC" 2>/dev/null || echo missing)"
    printf 'version: %s\n' "${IVER:-?}"
    printf 'binary:  %s\n' "${IEXEC:-missing}"
    printf 'md5:     %s\n' "$IMD5"
    if kext_is_patched "$INST"; then
        pass "installed NVRMFB contains the nvfbforce patch"
    else
        fail_check "installed NVRMFB is stock (no nvfbforce marker)"
    fi
    if [ "$IMD5" = "$EXPECTED_NVRMFB_MD5" ]; then
        pass "installed NVRMFB matches the verified patched 3.4.1 build"
    else
        warn_check "installed NVRMFB md5 differs from the verified patched 3.4.1 build"
    fi
else
    fail_check "$INST is missing"
fi

KC="/Library/KernelCollections/AuxiliaryKernelExtensions.kc"
if [ -f "$KC" ] && [ -r "$KC" ]; then
    KCPATCH="$(LC_ALL=C grep -a -c nvfbforce "$KC" 2>/dev/null || true)"
    if [ "${KCPATCH:-0}" -gt 0 ] 2>/dev/null; then
        pass "auxiliary kernel collection contains nvfbforce"
    else
        fail_check "auxiliary kernel collection does not contain nvfbforce (rebuild it)"
    fi
else
    warn_check "cannot read $KC"
fi

# ---------------------------------------------------------------------------
section "PrimeBridge runtime"
# ---------------------------------------------------------------------------
PB_LINE="$(ioreg -rc PrimeBridge -d1 -l 2>/dev/null || true)"
if [ -z "$PB_LINE" ]; then
    fail_check "PrimeBridge is not in the IORegistry"
else
    MODE="$(ioreg_value PrimeBridge PrimeMode)"
    printf 'PrimeMode: %s\n' "${MODE:-?}"

    case "$MODE" in
        direct-kva) pass "direct scanout is active (NVAccel writes the panel buffer)" ;;
        bypass-external-display) pass "bypass mode: external display connected at boot; NullMoth drives it directly" ;;
        hotplug-mirror) pass "hotplug mirror mode: external HDMI display mirrored onto the internal panel" ;;
        staging*)   warn_check "staging mode: direct scanout did not engage" ;;
        boot-waiting*|nvfb-found*) fail_check "PrimeBridge is still waiting for NVRMFB/NVAccel" ;;
        *) warn_check "unexpected PrimeMode: $MODE" ;;
    esac

    if [ "$MODE" = "bypass-external-display" ]; then
        info "NVFBOffsetsVerified / GOP geometry checks skipped (PrimeBridge bypassed on external display)"
        for kv in "GOPWidth:fb width" "GOPHeight:fb height" "GOPStride:fb pitch" "NVFBDisplayCount:displays" "NVFBExternalCount:external"; do
            key="${kv%%:*}"
            val="$(ioreg_value PrimeBridge "$key")"
            [ -n "$val" ] && printf '%-18s %s\n' "$key" "$val" || true
        done
    else
        OFFSETS="$(ioreg_value PrimeBridge NVFBOffsetsVerified)"
        [ "$OFFSETS" = "Yes" ] && pass "fKva/fPhys offset was found and verified" || fail_check "NVFBOffsetsVerified is ${OFFSETS:-?}"

        KVA_OFF="$(ioreg_value PrimeBridge NVFBKvaOffset)"
        [ -n "$KVA_OFF" ] && [ "$KVA_OFF" != "0" ] && pass "NVFBKvaOffset=$KVA_OFF" || info "NVFBKvaOffset=${KVA_OFF:-?}"

        for kv in "GOPWidth:fb width" "GOPHeight:fb height" "GOPStride:fb pitch" "NVFBWidth:NVFB width" "NVFBHeight:NVFB height" "NVFBPitch:NVFB pitch" "NVFBDisplayCount:displays" "NVFBSelectedIndex:selected idx" "NVFBExternalCount:external"; do
            key="${kv%%:*}"
            label="${kv#*:}"
            val="$(ioreg_value PrimeBridge "$key")"
            [ -n "$val" ] && printf '%-18s %s\n' "$key" "$val" || { [ "$key" = "NVFBDisplayCount" ] || [ "$key" = "NVFBSelectedIndex" ] || [ "$key" = "NVFBExternalCount" ] || warn_check "$key is missing"; }
        done

        GW="$(ioreg_value PrimeBridge GOPWidth)"
        GH="$(ioreg_value PrimeBridge GOPHeight)"
        GS="$(ioreg_value PrimeBridge GOPStride)"
        NW="$(ioreg_value PrimeBridge NVFBWidth)"
        NH="$(ioreg_value PrimeBridge NVFBHeight)"
        NP="$(ioreg_value PrimeBridge NVFBPitch)"
        if [ -n "$GW" ] && [ "$GW" = "$NW" ] && [ "$GH" = "$NH" ] && [ "$GS" = "$NP" ]; then
            pass "NVRMFB geometry matches the GOP framebuffer (${GW}x${GH} pitch ${GS})"
        else
            fail_check "geometry mismatch: GOP ${GW}x${GH}/${GS} vs NVRMFB ${NW}x${NH}/${NP}; direct mode cannot engage"
        fi
    fi

    LAYOUT="$(ioreg_value PrimeBridge RegisterLayout)"
    GCB="$(ioreg_value PrimeBridge GCBase)"
    DCNB="$(ioreg_value PrimeBridge DCNBase)"
    printf 'layout:  %s (GC %s, DCN %s)\n' "${LAYOUT:-?}" "${GCB:-?}" "${DCNB:-?}"
    if [ -n "$GCB" ] && [ -n "$DCNB" ]; then pass "iGPU register layout is present"; else fail_check "iGPU register layout is missing"; fi
fi

# ---------------------------------------------------------------------------
section "NVRM / display state"
# ---------------------------------------------------------------------------
NVRM_LINE="$(ioreg -rc NVRM -d1 -l 2>/dev/null || true)"
if [ -n "$NVRM_LINE" ]; then
    NVDISP="$(printf '%s\n' "$NVRM_LINE" | grep -m1 '"nvrm-display"' | sed 's/.*= //' || true)"
    printf 'nvrm-display: %s\n' "${NVDISP:-?}"
    NVFBD="$(printf '%s\n' "$NVRM_LINE" | grep -m1 '"nvfb-displays"' | sed 's/.*= //' || true)"
    [ -n "$NVFBD" ] && printf 'nvfb-displays: %s\n' "$NVFBD" || true
    NVFBC="$(printf '%s\n' "$NVRM_LINE" | grep -m1 '"nvfb-connectors"' | sed 's/.*= //' || true)"
    [ -n "$NVFBC" ] && printf 'nvfb-connectors: %s\n' "$NVFBC" || true
    case "$NVDISP" in
        *"heads 0x0"*) fail_check "NVRM reports no active display heads" ;;
        *"iop 1"*) pass "NVAccel display pipe (iop) is armed" ;;
        *) warn_check "NVAccel iop is not armed yet" ;;
    esac
else
    fail_check "NVRM service not found"
fi

CONNECTED="$(ioreg_value NVRMDisplay connected-displays)"
[ -n "$CONNECTED" ] && printf 'connected displays (NVRMDisplay): %s\n' "$CONNECTED" || info "connected-displays not published"

NVRMFB_COUNT="$(ioreg -rc NVRMNVDAFramebuffer -d1 2>/dev/null | grep -c '^[| +-]*+-o ' || true)"
echo "NVRMNVDAFramebuffer instances: ${NVRMFB_COUNT:-0} (inactive placeholders may be included)"

ioreg -rc NVRMNVDAFramebuffer -d1 -l 2>/dev/null \
    | grep -E 'IOFBDependentIndex|"built-in"|CFBundleVersion' \
    | sed 's/^[[:space:]]*/  /' | head -20

FBACTIVE="$(ioreg -rc NVRMNVDAFramebuffer -d1 -l 2>/dev/null | grep -c '"IOFBDependentIndex"' || true)"
if [ "${FBACTIVE:-0}" -ge 1 ] 2>/dev/null; then
    pass "at least one NVIDIA framebuffer is published"
else
    fail_check "no NVIDIA framebuffer is published"
fi

# ---------------------------------------------------------------------------
section "Displays"
# ---------------------------------------------------------------------------
SP="$(system_profiler SPDisplaysDataType 2>/dev/null || true)"
if [ -n "$SP" ]; then
    printf '%s\n' "$SP" | grep -E 'PrimeBridge:|Resolution:|UI Looks like:|Connection Type:|Mirror:|Online:|Main Display:' | sed 's/^[[:space:]]*/  /' | head -30
    if [ "${MODE:-}" = "bypass-external-display" ]; then
        pass "external display active (PrimeBridge bypassed)"
    else
        if printf '%s' "$SP" | grep -c 'PrimeBridge:' >/dev/null; then
            pass "macOS sees the PrimeBridge display"
        else
            fail_check "macOS does not list a PrimeBridge display"
        fi
        if printf '%s' "$SP" | grep -c 'Connection Type: Internal' >/dev/null; then
            pass "the PrimeBridge display is marked Internal"
        else
            warn_check "the PrimeBridge display is not marked Internal (brightness may be missing)"
        fi
    fi
    EXT_COUNT="$(printf '%s\n' "$SP" | grep -c 'Connection Type:' || true)"
    [ "${EXT_COUNT:-0}" -le 1 ] 2>/dev/null && info "no additional external display is currently connected" || info "multiple displays are present"
else
    warn_check "system_profiler SPDisplaysDataType returned no display data"
fi

# ---------------------------------------------------------------------------
section "Brightness"
# ---------------------------------------------------------------------------
if ioreg -rc AppleBacklightDisplay -d1 2>/dev/null | grep -c AppleBacklightDisplay >/dev/null; then
    pass "AppleBacklightDisplay exists (brightness slider should be available)"
    ioreg -rc AppleBacklightDisplay -d1 -l 2>/dev/null | grep -iE 'brightness|value' | head -5 | sed 's/^[[:space:]]*/  /'
elif [ "${MODE:-}" = "bypass-external-display" ]; then
    info "AppleBacklightDisplay not expected while PrimeBridge is bypassed on an external monitor"
else
    warn_check "AppleBacklightDisplay not found; the brightness slider/keys may not work"
fi
if grep -q 'brightness: panel' /var/log/PrimeBridge.log 2>/dev/null; then
    pass "the log contains a PrimeBridge brightness write"
    grep 'brightness: panel' /var/log/PrimeBridge.log 2>/dev/null | tail -2 | sed 's/^/  /'
else
    info "no brightness write in the current log (move the slider to generate one)"
fi

# ---------------------------------------------------------------------------
section "NVAccel counters"
# ---------------------------------------------------------------------------
for s in debug.nvaccel_iop debug.nvaccel_iop_flip debug.nvaccel_surface_gpu_timeouts debug.nvaccel_iop_copy_skip; do
    v="$(sysctl -n "$s" 2>/dev/null || true)"
    [ -n "$v" ] && printf '%-38s %s\n' "$s" "$v" || info "$s not present"
done
IOP="$(sysctl -n debug.nvaccel_iop 2>/dev/null || true)"
FLIP="$(sysctl -n debug.nvaccel_iop_flip 2>/dev/null || true)"
[ "$IOP" = "1" ] && pass "debug.nvaccel_iop=1" || warn_check "debug.nvaccel_iop=${IOP:-missing} (expected 1)"
if [ "${MODE:-}" = "bypass-external-display" ]; then
    if [ "$FLIP" = "1" ]; then
        pass "debug.nvaccel_iop_flip=1 (hardware flip path for external display)"
    else
        warn_check "debug.nvaccel_iop_flip=${FLIP:-missing} (remove -nvrmnoflip from boot-args for smooth external flips)"
    fi
elif [ -z "$FLIP" ] || [ "$FLIP" = "0" ]; then
    pass "debug.nvaccel_iop_flip=0 (copy path)"
else
    warn_check "debug.nvaccel_iop_flip=$FLIP (expected 0 for the redirect)"
fi

# ---------------------------------------------------------------------------
section "PrimeBridge log"
# ---------------------------------------------------------------------------
LOG="/var/log/PrimeBridge.log"
if [ -r "$LOG" ]; then
    SIZE="$(stat -f%z "$LOG" 2>/dev/null || echo 0)"
    printf 'size: %s bytes\n' "$SIZE"
    if [ "${SIZE:-0}" -gt 5242880 ] 2>/dev/null; then
        warn_check "log is larger than 5 MB; rate-hint lines are chatty"
    else
        pass "log size is reasonable"
    fi

    RATE_LINES="$(grep -c 'rate-hint' "$LOG" 2>/dev/null || true)"
    printf 'rate-hint lines: %s\n' "${RATE_LINES:-0}"
    # One line per 720 ticks (~5 s at 144 Hz), so a week of uptime is ~120k.
    if [ "${RATE_LINES:-0}" -gt 100000 ] 2>/dev/null; then
        warn_check "more than 100k rate-hint lines; the log is growing without rotation"
    fi

    LAST_RATE="$(grep 'rate-hint' "$LOG" 2>/dev/null | tail -1 || true)"
    [ -n "$LAST_RATE" ] && printf 'last: %s\n' "$LAST_RATE" || warn_check "no rate-hint line in the log"

    if grep -q 'igpu probe:.*MATCH' "$LOG" 2>/dev/null; then
        pass "iGPU VRAM probe reached MATCH"
    else
        warn_check "no iGPU VRAM MATCH in the log (direct mode may be unavailable)"
    fi

    if grep -q 'PA6 not WC' "$LOG" 2>/dev/null; then
        fail_check "PAT reports PA6 not WC; the Fix PAT patch is still enabled"
    elif grep -q 'PA6 WC' "$LOG" 2>/dev/null; then
        pass "PAT reports PA6 WC"
    else
        info "no PAT/PA6 line in the log yet"
    fi

    if grep -q 'NVAccel now writes its frames straight into the panel' "$LOG" 2>/dev/null; then
        pass "log records the switch to direct scanout"
    else
        warn_check "log does not record the direct-scanout switch"
    fi

    if grep -qiE 'panic|not responding|failed|timeout' "$LOG" 2>/dev/null; then
        info "the log contains failure/timeout text; inspect the tail below"
    fi

    printf 'last 8 lines:\n'
    tail -8 "$LOG" 2>/dev/null | sed 's/^/  /'
else
    fail_check "$LOG is not readable"
fi

# ---------------------------------------------------------------------------
section "Power / sleep"
# ---------------------------------------------------------------------------
PMSET="$(pmset -g 2>/dev/null || true)"
if [ -n "$PMSET" ]; then
    DS="$(printf '%s\n' "$PMSET" | awk '/ displaysleep /{print $2; exit}')"
    printf 'displaysleep: %s minutes\n' "${DS:-?}"
    if [ "$DS" = "0" ]; then
        info "display sleep is disabled; sleep/lid paths are not exercised"
    fi
else
    info "pmset -g returned no data"
fi

# ---------------------------------------------------------------------------
section "USB-C / external display path"
# ---------------------------------------------------------------------------
TC_PORTS="$(ioreg_count AppleUSB30XHCITypeCPort)"
TC_RES="$(ioreg_count AppleUSBHostResourcesTypeC)"
XHCI="$(ioreg -rc AppleUSBXHCI -d1 2>/dev/null | grep -c '^[| +-]*+-o ' || true)"
printf 'XHCI controllers: %s\n' "${XHCI:-0}"
printf 'USB 3 Type-C port objects: %s\n' "${TC_PORTS:-0}"
printf 'USB Type-C resource objects: %s\n' "${TC_RES:-0}"

if [ "${TC_PORTS:-0}" -eq 0 ] 2>/dev/null; then
    info "macOS exposes no USB-C port object on this mapping."
    info "On the HP Victus 15-fb3xxx the USB-C DisplayPort path is wired to the AMD iGPU,"
    info "so macOS cannot drive it with the NVIDIA/NullMoth stack. Use HDMI for an external display."
    info "See docs/MULTI-DISPLAY.md before planning USB-C hardware tests."
else
    info "A USB-C port object is present; its DP routing still needs an empirical test."
fi

# ---------------------------------------------------------------------------
section "EFI / OpenCore"
# ---------------------------------------------------------------------------
CFG="$(efi_config_path)"
if [ -n "$CFG" ]; then
    printf 'config: %s\n' "$CFG"
    if efi_kext_enabled "$CFG" "PrimeBridge.kext"; then
        pass "PrimeBridge.kext is enabled in Kernel > Add"
    else
        fail_check "PrimeBridge.kext is missing or disabled in Kernel > Add"
    fi

    fixpat_enabled "$CFG"
    rc=$?
    case "$rc" in
        0) fail_check "a Fix PAT kernel patch is enabled; direct mode needs it disabled" ;;
        1) pass "no Fix PAT kernel patch is enabled" ;;
        2) warn_check "could not read Kernel > Patch from config.plist" ;;
    esac

    for k in PrimeBridge.kext; do
        if [ -d "/Volumes/EFI/EFI/OC/Kexts/$k" ]; then
            pass "$k is present in EFI/OC/Kexts"
        else
            warn_check "$k is not present in EFI/OC/Kexts"
        fi
    done
else
    warn_check "EFI is not mounted at /Volumes/EFI; skipped the OpenCore checks"
    info "mount it with: diskutil mount disk0s2 (then unmount when done)"
fi

# ---------------------------------------------------------------------------
section "Summary"
# ---------------------------------------------------------------------------
printf 'passes: %d, warnings: %d, failures: %d\n' "$PASSES" "$WARNS" "$FAILS"

if [ "$FAILS" -gt 0 ]; then
    printf '%sDoctor found %d failure(s).%s\n' "$C_RED" "$FAILS" "$C_RESET"
    exit 2
elif [ "$WARNS" -gt 0 ]; then
    printf '%sDoctor found %d warning(s).%s\n' "$C_YELLOW" "$WARNS" "$C_RESET"
    exit 1
else
    printf '%sAll checks passed.%s\n' "$C_GREEN" "$C_RESET"
    exit 0
fi
