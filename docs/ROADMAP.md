# Roadmap

This is the prioritized work after PrimeBridge 0.4.9 / NullMoth 3.4.1. Items are
ordered by user value and risk, not by difficulty.

## Current: 0.4.9

Working on the HP Victus 15-fb3xxx:

- internal panel at 144 Hz through the AMD GOP framebuffer,
- `PrimeMode = direct-kva` with 0 µs copy work,
- brightness through the iGPU's DCN PWM backlight,
- NullMoth 3.4.1 (NVRM, NVRMFB, NVAccel, NVRMAGDC),
- recovery with a stock NVRMFB and `-primeoff`.

Not working:

- simultaneous internal + external extended desktop,
- USB-C video (hardware path is on the unsupported iGPU),
- sleep/wake, lid, and hotplug validation,
- HDR, 10-bit, VRR, hardware cursor.

## 0.5.0 — simultaneous internal + external

The main feature. Design and evidence: [`MULTI-DISPLAY.md`](MULTI-DISPLAY.md).

- [ ] Add `nvfbforce=2`: keep real displays and force one additional internal
      head with the PrimeBridge EDID.
- [ ] Make hotplug keep the fake internal head stable while real monitors are
      added and removed.
- [ ] Select the internal `NVRMNVDAFramebuffer` by `built-in`, then by GOP
      geometry/pitch, then by lowest index.
- [ ] Leave the external framebuffer untouched.
- [ ] Publish `NVFBDisplayCount`, `NVFBSelectedIndex`, `NVFBSelectedBuiltIn`,
      `NVFBExternalCount`.
- [ ] Keep direct mode scoped to the internal framebuffer.
- [ ] Prove two independent heads on the RTX 4050; if the hardware cannot expose
      them, document the limitation and close the feature honestly.
- [ ] Test extended desktop, mode changes, hotplug, and recovery.
- [ ] Update `doctor.sh`, `INSTALL.md`, `TESTING.md`, and the changelog.

Known risk: the laptop dGPU may not expose a second forceable connector/head
while HDMI is active. Phase 1 of the multi-display plan answers this before any
PrimeBridge selection work.

Acceptance: with HDMI connected at boot, macOS shows two displays, the internal
panel stays at 144 Hz in direct mode, the external display runs at its native
mode, and dragging a window between them works without a freeze.

## 0.5.x — robustness

- [ ] Sleep/wake and lid-close recovery. Define what should happen and test it.
- [ ] HDMI hotplug without losing the internal panel.
- [ ] External mode changes that do not disturb the internal redirect.
- [ ] A per-display flip decision in NVAccel/NVRMFB so the external head can use
      direct flips while the internal head uses the copy path.
- [ ] Reduce or make optional the `rate-hint` logging (the log grows to MBs).
- [ ] A recovery helper that can restore the stock NVRMFB and EFI from a USB
      boot.
- [ ] Automated `doctor.sh` fixture tests for the parsers and error paths.

## 0.6.0 — portability

- [ ] Validate on another Phoenix/Hawk Point laptop (740M/760M/780M).
- [ ] Validate on a Radeon 680M laptop with NullMoth 3.4.1.
- [ ] Make the forced EDID resolution/refresh configurable instead of a compiled
      1920x1080@144 blob.
- [ ] Detect the GOP geometry and synthesize a matching EDID at runtime where
      possible.
- [ ] Handle non-zero GOP padding/stride correctly in direct mode.
- [ ] Support panels whose GOP format is not BGRX8888.
- [ ] Document a porting checklist for new iGPUs: PCI ID, GC/DCN bases, FB
      location registers, OTG registers, backlight register.

## 1.0 — general MUX-less AMD + NVIDIA support

- [ ] A supported matrix of laptops, panels, and NullMoth versions.
- [ ] A single installer that handles EFI, kexts, boot-args, and rollback.
- [ ] Reproducible builds with recorded hashes.
- [ ] Clear compatibility rules for NullMoth releases.
- [ ] A test-report corpus that covers more than one machine.

## Non-goals

- Driving the internal panel from the NVIDIA GPU. The hardware does not connect
  it; a MUX is required.
- USB-C DisplayPort on this laptop. It is wired to the AMD iGPU.
- Replacing NullMoth or providing a Radeon driver.
- HDR, 10-bit output, VRR, or a hardware cursor on the GOP path.
- Fixing general OpenCore, USB, Wi-Fi, or audio problems.

## How to help

The highest-value contributions are test reports from other MUX-less AMD +
NVIDIA laptops, especially:

- Radeon 780M / 760M Phoenix and Hawk Point,
- Radeon 680M Rembrandt,
- RTX 3050/4060/4070 laptop variants,
- 2560x1440 and 4K internal panels,
- machines with a working HDMI port on the dGPU.

Use the [test report](../.github/ISSUE_TEMPLATE/test-report.yml) template and
include `doctor.sh` output. A failure with clean data is more useful than a
success without it.
