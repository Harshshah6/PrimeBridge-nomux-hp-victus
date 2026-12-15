# Install

This page is the complete install path for the HP Victus 15-fb3xxx / NullMoth
3.4.1 configuration. If you are on a different laptop, read
[`BUILDING.md`](BUILDING.md) first: the forced EDID and register layout may need
changes.

> [!WARNING]
> This is a kernel-level modification. Back up your EFI and your working
> `/Library/Extensions/NVRMFB.kext` before starting. Keep a USB stick with a
> known-good EFI and an HDMI monitor available. Do not install on a machine you
> cannot recover.
>
> **Do not reboot between installing the patched NVRMFB and adding PrimeBridge to
> OpenCore.** The patched NVRMFB creates a fake NVIDIA head, but without
> PrimeBridge nothing redirects it to the AMD panel. The internal screen can
> freeze on the boot image. Add PrimeBridge, disable Fix PAT, set the boot-args,
> then install NVRMFB and reboot once.

## What gets installed where

| Component | Location | Owner |
|---|---|---|
| `PrimeBridge.kext` | `EFI/OC/Kexts/PrimeBridge.kext`, enabled in `Kernel > Add` | OpenCore |
| `NVRMFB.kext` | `/Library/Extensions/NVRMFB.kext` | macOS, rebuilt auxiliary kernel collection |
| `nvfbforce` patch | Inside the patched NVRMFB binary | NullMoth-derived, PolyForm Noncommercial |
| Boot-args | NVRAM, managed by OpenCore `NVRAM > Add` | OpenCore |

PrimeBridge itself lives in the EFI and is not touched by NullMoth updates.
NVRMFB is a system kext and must be rebuilt for every matching NullMoth version.

## Before you start

1. Confirm macOS and NullMoth are already working on an external HDMI monitor.
2. Back up the EFI folder (at minimum `EFI/OC/config.plist` and `EFI/OC/Kexts`).
3. Back up the current NVRMFB:
   ```bash
   sudo ditto /Library/Extensions/NVRMFB.kext ~/Desktop/NVRMFB-before-primebridge.kext
   ```
4. Confirm the NullMoth versions:
   ```bash
   kmutil showloaded | grep -E 'nullmoth|PrimeBridge'
   ```
   Expect NVRM, NVRMFB, NVAccel, and NVRMAGDC all at **3.4.1**. If NVRMFB is stock
   and another NullMoth version is running, stop and use the matching patched
   build from [`BUILDING.md`](BUILDING.md).

## Step 1 — add PrimeBridge to OpenCore

Build or locate `PrimeBridge.kext` first:

```bash
./scripts/build.sh
```

Mount the EFI if needed:

```bash
diskutil mount disk0s2
```

Copy the kext:

```bash
sudo ditto PrimeBridge-source/build/PrimeBridge.kext /Volumes/EFI/EFI/OC/Kexts/PrimeBridge.kext
```

In `EFI/OC/config.plist`, add one entry under `Kernel > Add`:

```xml
<dict>
    <key>Arch</key>
    <string>Any</string>
    <key>BundlePath</key>
    <string>PrimeBridge.kext</string>
    <key>Comment</key>
    <string>PrimeBridge 0.4.9</string>
    <key>Enabled</key>
    <true/>
    <key>ExecutablePath</key>
    <string>Contents/MacOS/PrimeBridge</string>
    <key>MaxKernel</key>
    <string></string>
    <key>MinKernel</key>
    <string></string>
    <key>PlistPath</key>
    <string>Contents/Info.plist</string>
</dict>
```

Use ProperTree or OCAT rather than hand-editing if possible, and keep a backup of
`config.plist`. The `PrimeBridge` personality matches the AMD iGPU by PCI ID:
`0x19011002 0x19001002 0x15BF1002 0x15C81002 0x16811002`.

Confirm it is enabled:

```bash
./scripts/doctor.sh
```

The EFI section should report `PrimeBridge.kext is enabled in Kernel > Add`.

## Step 2 — disable Fix PAT

In `Kernel > Patch`, disable every `_mtrr_update_action | Fix PAT` variant:

- `Algrey / Zormeister | _mtrr_update_action | Fix PAT | 15.0+`
- `Shaneee | _mtrr_update_action | Fix PAT | 10.13+`
- `Shaneee / Zormeister | _mtrr_update_action | Fix PAT | 15.0+`

The current machine has all three disabled. With Fix PAT enabled, write-combined
memory becomes uncached, the iGPU write benchmark is ~40 µs per row instead of
~2 µs, and PrimeBridge stays in staging mode. See
[`ARCHITECTURE.md`](ARCHITECTURE.md#why-fix-pat-must-be-off).

## Step 3 — boot-args

Add these to the existing `boot-args` in `NVRAM > Add` (or your `nvram boot-args`
workflow). Keep your machine-specific arguments; the working set on the test
machine is:

```
-v debug=0x100 keepsyms=1 -vi2c-force-polling revpatch=sbvmm \
nvfb=1 nvaccel=1 nvfbheads=2 -nvkmsnosmooth \
amfi_get_out_of_my_way=0x1 amfi=0x80 ipc_control_port_options=0 \
gfxrst=4 nvrmholdcap=120 nvfbforce=2 nvcursor=0 primehz=144 \
-broadtekp2poff -broadtekbeta
```

The PrimeBridge/NullMoth-relevant subset is:

| Boot-arg | Why |
|---|---|
| `nvfb=1` | NullMoth framebuffer |
| `nvaccel=1` | NullMoth accelerator |
| `nvfbheads=2` | Room for the internal or external head without over-probing unused heads |
| `nvfbforce=2` | Forced empty HDMI head at boot, plus clean bypass when booted with HDMI and native-mode hotplug mirroring |
| `nvcursor=0` | Software cursor; the NVIDIA hardware cursor is not visible on the iGPU panel |
| `primehz=144` | PrimeBridge staging timer rate; 144 matches the panel |
| `-nvkmsnosmooth` | NullMoth mode-set behavior used by this setup |
| `-primeoff` | Escape hatch; do not add unless you want PrimeBridge disabled |

Omit `-nvrmnoflip`: when an external monitor is connected at boot, PrimeBridge enters `bypass-external-display` and leaves `debug.nvaccel_iop_flip=1` intact so NullMoth uses hardware flips. When booting unplugged, PrimeBridge clears `debug.nvaccel_iop_flip=0` dynamically for `direct-kva` / `hotplug-mirror`. Do not combine `-primeoff` with a normal boot.

## Step 4 — install the patched NVRMFB

The default source is `NVRMFB-3.4.1.kext`, the patched 3.4.1 build. Do a
dry run first:

```bash
./scripts/install-nvrmfb.sh --dry-run
```

Then install:

```bash
sudo ./scripts/install-nvrmfb.sh
```

The installer:

- backs up the current `/Library/Extensions/NVRMFB.kext` to
  `backups/nvrmfb/NVRMFB-<version>-<timestamp>-<pid>.kext`,
- verifies the source is `com.nullmoth.NVRMFB` and contains `nvfbforce`,
- copies it to `/Library/Extensions/NVRMFB.kext`,
- rebuilds `/Library/KernelCollections/AuxiliaryKernelExtensions.kc`,
- checks that the collection contains the `nvfbforce` marker.

Do **not** use the repo-root `NVRMFB.kext` (2.7.2) or `NVRMFB-orig.kext`
(2.6.6) with NullMoth 3.4.1. See [`ARTIFACTS.md`](ARTIFACTS.md).

Approve the kernel extension in **System Settings > Privacy & Security** if
macOS asks.

## Step 5 — first boot

1. Unplug any monitor from the NVIDIA HDMI port.
2. Reboot. This is the first reboot after all four pieces are in place.
3. Leave a still, bright desktop on screen for a minute. NullMoth publishes the
   framebuffer about 30 seconds after boot; the iGPU probe needs a still screen.
4. Check:
   ```bash
   ./scripts/doctor.sh
   ```
   A healthy run reports `PrimeMode = direct-kva`, `NVFBOffsetsVerified = Yes`,
   non-zero `NVFBKvaOffset` (on 3.1 it was `864`), matching GOP/NVRMFB geometry,
   `PA6 WC`, and a `rate-hint ... panel 143.xx Hz, direct` line.

If the internal panel is black, see [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md).
The fastest recovery is to plug an HDMI monitor into the NVIDIA GPU: with the
current patch the fake internal head is suppressed, so the real external display
takes over. `-primeoff` disables PrimeBridge entirely.

## Step 6 — brightness check

Open **System Settings > Displays** and move the brightness slider, or use the
brightness keys. The log should show:

```
brightness: panel 80% (PWRSEQ0_BL_PWM_CNTL ...)
```

If the slider is missing, check that the display is marked **Internal** in
`system_profiler SPDisplaysDataType` and that `AppleBacklightDisplay` exists in
the IORegistry. The NVRMFB patch marks the forced EDID as internal and hands the
backlight to PrimeBridge.

## Updating NullMoth

PrimeBridge 0.4.9 works with NullMoth 3.4.1 (and previously 3.1). When NullMoth changes:

1. Build the matching NVRMFB with the current `nvfbforce` patch. See
   [`BUILDING.md`](BUILDING.md).
2. Verify the patch still applies to the new `kexts/NVRMFB/fb/nvrm-fb.cpp`.
3. Install the new kext with `scripts/install-nvrmfb.sh`.
4. Reboot and run `scripts/doctor.sh`.
5. If the NVRM layout moved, `NVFBOffsetsVerified` must remain `Yes`; PrimeBridge
   scans for the `fKva`/`fPhys` pair dynamically.

PrimeBridge itself does not need a rebuild unless its source changes; it lives in
the EFI. If the NullMoth update replaces the patched NVRMFB, reinstall it before
rebooting.

## Rollback

Quick disable:

- Add `-primeoff` to boot-args (PrimeBridge does not load).
- Or plug an HDMI monitor into the NVIDIA GPU (current single-display behavior).

Restore the previous NVRMFB:

```bash
sudo ./scripts/install-nvrmfb.sh --rollback
```

Or pass a specific stock kext:

```bash
sudo ./scripts/install-nvrmfb.sh --kext /path/to/NVRMFB-orig.kext --allow-stock
```

Then reboot. For a full removal, see [`UNINSTALL.md`](UNINSTALL.md).

## Common install mistakes

- Rebooting after installing NVRMFB but before adding PrimeBridge to OpenCore.
  The panel can freeze on the boot image; use HDMI and finish the EFI steps.
- Using `NVRMFB.kext` from the repo root with NullMoth 3.4.1. That file is a
  legacy 2.7.2 build.
- Using the repo-root `NVRMFB-orig.kext` as a 3.4.1 rollback. It is 2.6.6.
- Leaving a monitor plugged into the NVIDIA HDMI port and expecting the internal
  fake head. The current patch only forces it when the GPU has no display.
- Leaving Fix PAT enabled.
- Forgetting `nvcursor=0`, then wondering why the cursor is invisible.
- Installing the kext but not rebuilding the auxiliary kernel collection. Use the
  script; it does both.
