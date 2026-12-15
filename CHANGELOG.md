# Changelog

All notable changes to PrimeBridge are recorded here. The project uses a
`MAJOR.MINOR.PATCH` version. Kernel-side and EFI-side versions must match the
`CFBundleVersion` in the corresponding `Info.plist`.

## Unreleased

### NullMoth 3.4.1 update

- Updated target NullMoth driver support to **3.4.1** (NVRM, NVRMFB, NVAccel, NVRMAGDC).
- Verified `NVRMFB-patch/nvfbforce-2.9.patch` applies cleanly to NullMoth `v3.4.1` and `nvrm_vram_abi.h` / `nvScanoutInfo` / `fKva`+`fPhys` / `NVRMBacklight` remain compatible.
- Built and ad-hoc signed patched `NVRMFB-3.4.1.kext` (0 warnings, 509 undefined symbols matching stock 3.4.1).
- Added multi-display `nvfbforce=2` / `nvfbforce=3` support (`PrimeBridgeInternalHead` tagging, `nvfb-displays` / `nvfb-connectors` diagnostics, `adoptRelightMode` hotplug recovery, and internal framebuffer selection in `PrimeBridge`), plus boot-time external-display bypass (`PrimeMode = bypass-external-display` so NullMoth keeps hardware flips via `debug.nvaccel_iop_flip=1` without `-nvrmnoflip`) and HDMI hotplug mirroring (`PrimeMode = hotplug-mirror` with monitor-native resolution/refresh and nearest-neighbor scaling onto the internal GOP panel).
- Sped up PrimeBridge boot handoff (50 ms boot poll, same-tick `iop` check, and 4-tick `probeIgpu` trigger instead of 16 ticks; avoided the 60 s `built-in` delay under `nvfbforce >= 2` via `PrimeBridgeInternalHead`).
- Updated `scripts/install-nvrmfb.sh`, `scripts/doctor.sh`, `scripts/verify-release.sh`, `scripts/package.sh`, `scripts/uninstall.sh`, and documentation for NullMoth 3.4.1.

### Documentation and tooling

- Reorganized the repository around `docs/` and `scripts/`.
- Added `scripts/doctor.sh`, a read-only health check for kexts, boot-args,
  direct mode, PAT, brightness, EFI, and the display/USB-C topology.
- Added `scripts/install-nvrmfb.sh` with backups, dry runs, version checks, and
  auxiliary-kernel-collection verification. The root `install-nvrmfb.sh` is now
  a compatibility wrapper.
- Added `scripts/uninstall.sh` with stock-NVRMFB restore and optional OpenCore
  cleanup.
- Added `scripts/build.sh`, `scripts/package.sh`, `scripts/verify-release.sh`,
  a `Makefile`, and this changelog.
- Added `docs/` covering install, uninstall, building, architecture,
  multi-display, troubleshooting, testing, release, artifacts, and roadmap.
- Updated the test-report issue template for the HP Victus 15-fb3xxx, external
  displays, and USB-C topology.

### Multi-display investigation

- Confirmed the USB-C DisplayPort path on the HP Victus 15-fb3xxx is wired to
  the AMD iGPU; macOS cannot drive it through the NVIDIA/NullMoth stack. HDMI
  remains the usable external port.
- Identified the primary multi-display blocker: `nvfbforce` only adds the fake
  internal head when no display is connected (`gNDpy == 0`).
- Documented the proposed `nvfbforce=2` extended-desktop design: keep the real
  external head and add one fake internal head, then let PrimeBridge redirect
  only the internal framebuffer. Implementation and hardware testing are
  pending.

## 0.4.9 — 2026-12-01

### Added

- Verified support for NullMoth 3.1 (NVRM, NVRMFB, NVAccel, NVRMAGDC) on the
  HP Victus 15-fb3xxx.
- Patched NVRMFB 3.1 built, stamped, ad-hoc signed, installed, and verified on
  hardware.
- Brightness through the iGPU's DCN PWM backlight, including the NVRMFB
  `NVRMBacklight` fallback.
- Dynamic discovery of `NVRMNVDAFramebuffer`'s `fKva`/`fPhys` pair, so the
  redirect survives NullMoth layout changes.
- Direct scanout (`PrimeMode = direct-kva`) at 144 Hz with 0 µs copy work.

### Changed

- Release packaging now distinguishes the patched 3.1 NVRMFB from the legacy
  2.7.2 and 2.6.6 artifacts.
- `primehz=144` is the recommended staging rate for the 144 Hz panel.

## 0.4.8

- Upstream release for the Acer Nitro V 15 (Radeon 680M, NullMoth 2.6.3).
- Original staging/direct architecture, brightness test path, and `nvfbforce`
  patch.

## Earlier

- 0.4.x: direct scanout, VRAM probe, write-combining benchmarks, brightness,
  geometry checks, and recovery paths.
- 0.3.x: staging copy and pixel-format experiments.
- 0.2.x: first framebuffer bridge.
