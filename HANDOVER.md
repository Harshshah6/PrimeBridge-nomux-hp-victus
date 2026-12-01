# Handover: PrimeBridge 0.4.9 + patched NullMoth NVRMFB 3.1

Last updated: 2026-12-01 19:40 IST

Machine: HP Victus 15 (AMD), Ryzen 7 7445HS, Radeon 740M (`1002:1901`,
HawkPoint2, GC 11.0.4 / DCN 3.1.4), RTX 4050 Laptop (`10de:28a1`),
1920x1080 144 Hz panel, macOS 26.7.2.

## TL;DR

- The port target is **NullMoth v3.1**.
- A patched **NVRMFB 3.1** has been built, stamped, ad-hoc signed, packaged,
  installed into `/Library/Extensions`, and loaded after a reboot.
- **Verified on hardware:** all NullMoth kexts are 3.1, PrimeBridge is in
  `direct-kva`, the internal panel runs at ~143.8 Hz with 0 µs copy work, and
  brightness control works.
- PrimeBridge **0.4.9** already supports 3.1. No PrimeBridge C++ changes were
  needed; the binary was rebuilt only to refresh the release artifacts.
- No further action is required for the port. The release zip is ready if the
  user wants to publish it.

## Current state (3.1 running, verified)

The machine rebooted at 2026-12-01 19:30:55 IST; checks were run at 19:39.

| Kext | Running version | On disk |
|---|---|---|
| `com.nullmoth.NVRM` | 3.1 | 3.1 |
| `com.nullmoth.NVRMFB` | **3.1, patched `nvfbforce`** | **3.1, patched `nvfbforce`** |
| `com.nullmoth.NVAccel` | 3.1 | 3.1 |
| `com.nullmoth.NVRMAGDC` | 3.1 | 3.1 |
| `com.nullmoth.NMXAudio` | 1.0.0 | 1.0.0 |
| `com.myvo.PrimeBridge` | 0.4.9 | in EFI, unchanged |

The loaded NVRMFB UUID is `B43A8E15-BCAA-3AEA-9DD6-0AC16136874C`, matching the
packaged patched build. The stock 3.1 rollback is preserved as
`NVRMFB-orig.kext` in the release folder.

Post-reboot runtime evidence:

```
PrimeMode            = direct-kva
NVFBOffsetsVerified  = Yes
NVFBKvaOffset        = 864        (0x360)
NVFBWidth/Height     = 1920x1080
NVFBPitch            = 7680
RegisterLayout       = HawkPoint (GC 11.0.3/11.0.4 / DCN 3.1.4)
GCBase               = 4704       (0x1260)
DCNBase              = 13504      (0x34C0)
panel                = 143.6-143.8 Hz, direct, 0 us copy work
```

`system_profiler SPDisplaysDataType` reports the NVIDIA display named
`PrimeBridge`, connection type **Internal**, 1920x1080 at **144.00 Hz**, Metal 4.
`AppleBacklightDisplay` exposes a brightness slider (`51738/65535`), and the log
shows the NVRMFB fallback writing the iGPU PWM register
(`brightness: panel 5% ...`, `brightness: panel 80% ...`). No NullMoth or
PrimeBridge kernel errors were logged in the 10 minutes after boot.

## Artifacts

| File | Version | Binary md5 | Notes |
|---|---|---|---|
| `NVRMFB-3.1.kext` | 3.1 | `68f020750536144fb8b79c11300927e5` | patched `nvfbforce`, ad-hoc signed |
| `PrimeBridge-source/build/PrimeBridge.kext` | 0.4.9 | `4adf5843c4383554a0a78200a5195d94` | ad-hoc signed, no floating point |
| `/Library/Extensions/NVRMFB.kext` | 3.1 | `68f020750536144fb8b79c11300927e5` | **patched `nvfbforce`, installed** |
| `NVRMFB-orig.kext` in the release folder | 3.1 stock | `a0bb2bdc417ecce51284446f86123d92` | rollback backup |
| `NVRMFB-3.0.kext` | 3.0 stock | `d4d91ab6b1c62b66902d4d8895e942c5` | previous stock |
| `NVRMFB-orig.kext` in the repo root | 2.6.6 | `9e572e35f6734e5f2b5b2d8faac04cc4` | **do not use as a 3.1 rollback** |

Patched 3.1 integrity:

```
md5    68f020750536144fb8b79c11300927e5
sha256 13e22694377469b515474a6c2b4124d336eadc9f1c353e975c13970cae3a3302
size   436704 bytes (signed)
```

The unsigned build output was 415160 bytes, md5
`4daf8200b60211f47588afcfb82adf16`. Ad-hoc signing afterwards changed the
size/hash; the packaged values above are authoritative.

A local release zip has been assembled outside the git tree (the kext and zip
are gitignored). It contains `PrimeBridge.kext`, `NVRMFB.kext` (patched 3.1),
`NVRMFB-orig.kext` (stock 3.1 for rollback), `install-nvrmfb.sh` and
`MD5SUMS.txt`. See the final path recorded at the end of this file.

## Why 3.1 is safe for this redirect

NullMoth v3.1 is commit `45040e9` (`v3.1`). For this project only these facts
matter:

- `kexts/NVRMFB/fb/nvrm-fb.cpp` is **byte-identical** between v3.0 and v3.1.
- `kexts/NVRM/accel/nvrm-accel.cpp` is unchanged.
- The `nvScanoutInfo` ABI is still version 2 (`nvrm_vram_abi.h`).
- The only NVRMFB change in 3.1 is `kexts/NVRMFB/nvrm_off.h`: the boot guard
  answer is latched once per boot in the registry root
  (`nullmoth-guard-off-this-boot`) instead of being re-read from NVRAM by each
  kext. This fixes the "second start" refusal (#633); it does not touch the
  framebuffer or display code.

Therefore `NVRMFB-patch/nvfbforce-2.9.patch` applies cleanly to v3.1, and the
redirect itself needs no new offsets. The `fKva`/`fPhys` pair is at `+0x360`
and `+0x368` in 3.1 (PrimeBridge reports `NVFBKvaOffset = 864`); PrimeBridge
finds it dynamically.

## Reproducing the 3.1 build

These are the exact working steps. `/tmp` is ephemeral, so after a reboot
recreate the trees from the caches/repositories below. Do not reuse
`~/Library/Caches/PrimeBridge/ogkm-620.70.06-nm3.1.tmp`: it has only three of
the seven NullMoth patches and fails with
`nvkms-kapi.h has no colorRange/colorFormat`.

### 1. NullMoth source and PrimeBridge patch

```bash
cd /tmp
rm -rf nm-latest
git clone --filter=blob:none --no-checkout \
  https://github.com/nullmoth/nvidia-macos-driver.git nm-latest
cd nm-latest
git checkout v3.1
git apply /Users/username/Downloads/PrimeBridge/NVRMFB-patch/nvfbforce-2.9.patch
git status --short          # M kexts/NVRMFB/fb/nvrm-fb.cpp
```

The patch supplies the forced 256-byte "PrimeBridge" EDID
(1920x1080@144, 320 MHz), the `nvfbforce=1` boot-arg handling, and the
backlight fallback that lets NVRMFB call PrimeBridge's `NVRMBacklight`.

### 2. Prepared OGKM 620.70.06 tree

The 3.1 NVRMFB build still uses NVIDIA `open-gpu-kernel-modules` **620.70.06**
(NullMoth's `build/fb_build.sh`). It must have all seven NullMoth patches from
`/tmp/nm-latest/kexts/NVRM/patches/` applied, in file-name order, with no fuzz:

```
610-backlight-register-log.patch
610-display-completion.patch
610-fsp-timer-double-destroy.patch
610-setmode-reason.patch
615-viewport-scaling.patch
620-color-range.patch
620-yuv420-hw.patch
```

Starting from the pristine cache:

```bash
rm -rf /tmp/ogkm31
cp -R "$HOME/Library/Caches/PrimeBridge/ogkm-620.70.06" /tmp/ogkm31
rm -rf /tmp/ogkm31/.git
: > /tmp/ogkm31/.nm-patches
cd /tmp/ogkm31
for f in /tmp/nm-latest/kexts/NVRM/patches/*.patch; do
  ok=0
  for root in "" "src/nvidia-modeset"; do
    if ( cd "/tmp/ogkm31/$root" \
         && patch -p1 --fuzz=0 --dry-run < "$f" >/dev/null 2>&1 \
         && patch -p1 --fuzz=0 --no-backup-if-mismatch < "$f" >/dev/null ); then
      ok=1; break
    fi
  done
  [ "$ok" = 1 ] || { echo "FAILED: $(basename "$f")"; exit 2; }
  basename "$f" >> /tmp/ogkm31/.nm-patches
done
find /tmp/ogkm31/src -name '*.orig' -delete
```

Then apply the four `NV_DARWIN` header edits, exactly as NullMoth's
`build/build_rm620.sh` does:

```bash
python3 - /tmp/ogkm31 <<'PY'
import os, sys
t = sys.argv[1]
def edit(rel, old, new):
    p = os.path.join(t, rel); s = open(p).read()
    if new in s: return
    assert s.count(old) == 1, f"{rel}: anchor found {s.count(old)} times"
    s = s.replace(old, new)
    open(p + ".tmp", "w").write(s); os.replace(p + ".tmp", p)
edit("src/common/sdk/nvidia/inc/cpuopsys.h",
     "defined(__INTEGRITY) ) && !defined(nvmacosx)",
     "defined(__INTEGRITY) || defined(NV_DARWIN) ) && !defined(nvmacosx)")
for rel in ("src/common/inc/nvVer.h", "src/common/inc/nvUnixVersion.h"):
    edit(rel, "defined(NV_QNX) || defined(NV_INTEGRITY) || \\",
              "defined(NV_QNX) || defined(NV_INTEGRITY) || defined(NV_DARWIN) || \\")
edit("src/common/inc/nvBldVer.h",
     "#if defined(NV_LINUX) || defined(NV_BSD) || defined(NV_SUNOS)\n",
     "#if defined(NV_LINUX) || defined(NV_BSD) || defined(NV_SUNOS) || defined(NV_DARWIN)\n")
print("source edits applied")
PY
```

The `.nm-patches` file is a sanity record. A tree without the full seven-entry
record must not be used.

### 3. Build, package, sign

```bash
rm -rf /tmp/nmbuild31 && mkdir -p /tmp/nmbuild31
cd /tmp/nm-latest
OGKM=/tmp/ogkm31 bash build/fb_build.sh kexts /tmp/nmbuild31
```

A good build prints:

```
nvrmfb warnings 0 (ceiling 0)
nvrmfb-link warnings 0 (ceiling 0)
NVRMFB <md5> 415160 B, warnings 0
```

Package it with the stock NVRMFB `Info.plist`, stamp the version, and sign:

```bash
cd /Users/username/Downloads/PrimeBridge
rm -rf NVRMFB-3.1.kext && mkdir -p NVRMFB-3.1.kext/Contents/MacOS
cp /tmp/nmbuild31/NVRMFB.kext/Contents/MacOS/NVRMFB \
   NVRMFB-3.1.kext/Contents/MacOS/NVRMFB
cp /tmp/nm-latest/kexts/NVRMFB/fb/Info.plist \
   NVRMFB-3.1.kext/Contents/Info.plist
plutil -replace CFBundleVersion -string 3.1 NVRMFB-3.1.kext/Contents/Info.plist
plutil -replace CFBundleShortVersionString -string 3.1 NVRMFB-3.1.kext/Contents/Info.plist
chmod -R 755 NVRMFB-3.1.kext
codesign -f -s - NVRMFB-3.1.kext
```

### 4. Static verification already performed

- Build completed with 0 warnings and produced 507 undefined symbols, matching
  the stock installed 3.1 (3.0 had 505).
- `strings` contains `nvfbforce`, `PrimeBridge`, and the backlight fallback
  string.
- `plutil` reports `CFBundleVersion = 3.1` and
  `CFBundleShortVersionString = 3.1`.
- Disassembly of `NVRMNVDAFramebuffer::callPlatformFunction` shows the
  scanout fields at `0x360`/`0x368`, matching `NVFBKvaOffset = 864` from the
  working 3.0 run.
- `kextlibs -xml` reports the same 507 undefined symbols as stock 3.1.
- PrimeBridge 0.4.9 rebuilt with no `cvtsi2sd`/`divsd` instructions.

## 3.1 install (done 2026-12-01)

Installed with the release folder's `install-nvrmfb.sh` through an administrator
prompt. The script replaced `/Library/Extensions/NVRMFB.kext`, rebuilt
`/Library/KernelCollections/AuxiliaryKernelExtensions.kc`, and reported
`nvfbforce in the collection: 1`.

Post-install verification:

```
CFBundleVersion                        3.1
/Library/Extensions/NVRMFB md5         68f020750536144fb8b79c11300927e5
/Library/Extensions/NVRMFB sha256      13e22694377469b515474a6c2b4124d336eadc9f1c353e975c13970cae3a3302
signature                              ad-hoc
nvfbforce in auxiliary KC              1
running kmutil NVRMFB after reboot     3.1 (verified)
```

The release folder also contains `NVRMFB-orig.kext`, a copy of the **stock
3.1** that was in `/Library/Extensions` before the patched kext was installed,
so the script preserved a correct rollback. The repo-root
`NVRMFB-orig.kext` is 2.6.6 and must not be used.

A reboot was then performed; the running stack is now 3.1 and passed the
checklist below.

## Post-reboot checklist

Completed successfully on 2026-12-01 after the 3.1 install. Keep these steps for
the next NullMoth update:

1. All NullMoth kexts are 3.1:

   ```bash
   kmutil showloaded | grep -E 'nullmoth|PrimeBridge'
   ```

2. PrimeBridge reached direct mode and found the same fields:

   ```bash
   ioreg -rc PrimeBridge -d1 | grep -E \
     'PrimeMode|NVFBKvaOffset|NVFBOffsetsVerified|RegisterLayout|GCBase|DCNBase'
   tail -60 /var/log/PrimeBridge.log
   ```

   Expected: `PrimeMode = direct-kva`, `NVFBKvaOffset = 864`,
   `NVFBOffsetsVerified = Yes`, HawkPoint layout, panel around 143.8 Hz, and
   `work avg 0 us` in the `rate-hint` lines.

3. The internal panel is alive and the brightness slider/keys work. The log
   prints `brightness: panel N% (PWRSEQ0_BL_PWM_CNTL ...)` for each change.

4. If the panel is black, attach an HDMI monitor to the NVIDIA GPU (the fake
   connector exists only when that port is empty) and inspect the log. Add
   `-primeoff` to boot-args only as an escape hatch, with user approval.

## Rollback

From the release folder (correct stock 3.1 backup):

```bash
sudo sh install-nvrmfb.sh NVRMFB-orig.kext
```

Then reboot. Do not roll back to `NVRMFB-3.0.kext` or the repo-root 2.6.6
backup while NullMoth 3.1 is installed.

Emergency fallbacks:

- HDMI monitor on the NVIDIA GPU.
- `-primeoff` boot-arg (disables PrimeBridge, user approval required).
- `-primecarve=0` to stay on BAR0/staging without touching the VRAM path.

## Constraints and gotchas

- **Do not modify EFI, Fix PAT, boot-args or `/Library/Extensions` without
  asking the user first.** The existing Fix PAT patch must stay disabled for
  direct mode.
- **Do not downgrade NullMoth.** The user explicitly wants the latest driver,
  v3.1.
- **Do not overwrite the installed patched NVRMFB with stock 3.1.** The patched
  build is installed and verified; only use the rollback path if 3.1 regresses.
- **Do not reuse `ogkm-620.70.06-nm3.1.tmp`.** It is incomplete. The good tree
  is `/tmp/ogkm31`; `/tmp` may be wiped on reboot.
- **Do not overwrite the repo-root `NVRMFB-orig.kext`.** It is a 2.6.6 backup
  and the install script will not replace an existing backup.
- The patched 3.1 kext is ad-hoc signed; the stock 3.1 was unsigned. macOS may
  ask for approval again after the install. Approve it.
- PrimeBridge lives in the EFI and is not changed by NullMoth updates. No EFI
  edit is needed for this port.
- The release zip and `*.kext/` directories are gitignored; only source and
  documentation are committed.

## Git state

- Port commit: `b3664a7` (`port NVRMFB patch and docs to NullMoth 3.1`).
- Install and post-boot verification updates are follow-up commits.
- Release artifacts are not tracked.

## Relevant files

| Path | Purpose |
|---|---|
| `PrimeBridge-source/src/PrimeBridge.cpp` | register layout selection, dynamic `fKva` redirect, brightness |
| `PrimeBridge-source/src/PrimeBridge.hpp` | runtime register fields and redirect state |
| `PrimeBridge-source/Info.plist` | PCI IDs, `IOProbeScore 70000` |
| `NVRMFB-patch/nvfbforce-2.9.patch` | NVRMFB patch for 2.9, 3.0 and 3.1 |
| `NVRMFB-3.1.kext` | packaged patched 3.1 build |
| `install-nvrmfb.sh` | install/rollback helper, rebuilds the auxiliary KC |
| `brightness-fix-prompt.md` | backlight design notes |
| `llms.txt` | original technical notes |
| `/tmp/nm-latest` | NullMoth v3.1 checkout with the patch applied |
| `/tmp/ogkm31` | OGKM 620.70.06 with all seven NullMoth patches + `NV_DARWIN` edits |
| `/tmp/nmbuild31` | unsigned 3.1 build output |
| `~/Library/Caches/PrimeBridge/ogkm-620.70.06` | pristine OGKM cache |
| `~/Library/Caches/PrimeBridge/nullmoth-3.1` | root-owned unpatched v3.1 source cache |
| `/Users/username/EFI/oc/config.plist` | current boot-args/kext config; read-only without approval |

## Local release artifact

- Zip: `/Users/username/Downloads/PrimeBridge/PrimeBridge-0.4.9.zip`
- Unpacked: `/Users/username/Downloads/PrimeBridge-release/PrimeBridge-0.4.9/`
- Zip md5 `7ae9acff57e780366c4f7034a40b2c47`, sha256
  `3491e3237a9fd570d954e99ca7db04b41c3be3bdcece283dd4cb4bd2daa60392`
- Contents: `PrimeBridge.kext` (0.4.9), `NVRMFB.kext` (patched 3.1),
  `NVRMFB-orig.kext` (stock 3.1 rollback), `install-nvrmfb.sh`, `MD5SUMS.txt`.

The zip is gitignored. Upload it as the `PrimeBridge-0.4.9.zip` GitHub release
asset when publishing.
