# Troubleshooting

Start with the read-only health check:

```bash
./scripts/doctor.sh
```

It reports the loaded kexts, boot-args, GOP/NVRMFB geometry, direct mode, PAT
state, brightness, EFI entry, and USB-C topology. The exit status is `0` for all
pass, `1` for warnings, `2` for failures.

If you cannot see the internal panel, plug an HDMI monitor into the NVIDIA GPU.
The external display is the recovery console for the NVIDIA stack. If the
external display also fails, boot from a known-good EFI on a USB stick.

## First response: collect evidence

```bash
date
sw_vers
uname -a
nvram boot-args
kmutil showloaded | grep -E 'nullmoth|PrimeBridge'
ioreg -rc PrimeBridge -d1 -l | grep -E 'PrimeMode|NVFB|GOP|RegisterLayout|GCBase|DCNBase'
ioreg -rc NVRM -d1 -l | grep -E 'nvrm-display|nvrm-kext-version'
ioreg -rc NVRMNVDAFramebuffer -d1 -l | grep -E 'IOFBDependentIndex|built-in|NVRMTiming'
ioreg -rc NVRMDisplay -d1 -l | grep -E 'connected-displays|built-in|fb-index'
tail -60 /var/log/PrimeBridge.log
```

The log is at `/var/log/PrimeBridge.log`, with a fallback at
`/Volumes/1401/PrimeBridge.log`. It is a RAM ring buffer flushed by the timer, so
a panic may lose the last few lines. Use `-v debug=0x100 keepsyms=1` for a
serial/verbose boot when the machine does not reach the desktop.

## Symptom: internal panel is black

### 1. Is the machine actually booted?

Plug in HDMI. If the external monitor shows the desktop, macOS is up and only
the internal path failed. If neither shows anything, this is a boot problem, not
a PrimeBridge problem.

### 2. Try the external display

A real HDMI monitor suppresses the fake internal head. That is expected on the
current single-display build. It is also the fastest way to get a working screen
and collect logs.

### 3. Disable PrimeBridge

Add `-primeoff` to `boot-args` and reboot. PrimeBridge's `probe()` returns null,
so it never starts. If the panel comes back with the firmware/boot image but not
macOS, the problem is elsewhere.

Do not leave `-primeoff` in a normal configuration.

### 4. Check the obvious boot-args

```bash
nvram boot-args
```

Required for the current design:

```
nvfb=1 nvaccel=1 nvfbforce=2 nvcursor=0 primehz=144
```

- `-nvrmnoflip` is no longer needed and slows down external displays booted over
  HDMI; PrimeBridge sets `debug.nvaccel_iop_flip=0` itself only when driving the
  internal panel (`direct-kva` or `hotplug-mirror`).
- `nvfbforce=1` creates the fake head only while the NVIDIA HDMI port is empty;
  `nvfbforce=2` enables external bypass on HDMI boot and monitor-native hotplug
  mirroring when HDMI is plugged in later.
- `-primeoff` disables PrimeBridge.
- `primecarve=0` keeps staging mode (slower, but avoids direct-mode issues).
- `nvfb=0` or `nvaccel=0` prevents NullMoth from providing a head.

### 5. Check the keys

```bash
kmutil showloaded | grep -E 'nullmoth|PrimeBridge'
```

Expect NVRM, NVRMFB, NVAccel, NVRMAGDC at 3.4.1 and PrimeBridge at 0.4.9. If
NVRMFB is missing, the auxiliary kernel collection did not include it or macOS
refused to load it. Re-run the installer and approve the kext in
**System Settings > Privacy & Security**.

### 6. Check for a head

```bash
ioreg -rc NVRM -d1 -l | grep nvrm-display
ioreg -rc NVRMDisplay -d1 -l | grep connected-displays
```

Healthy: `heads 0x1 accel 4 agdc 1 k5 1 iop 1` and `connected-displays = 1`.
If `heads 0x0`, no display head exists. Check `nvfbforce=1`, unplug HDMI, and
look for `nvfbforce` in the NVRMFB binary.

### 7. Recover

If the panel stays black and the external display works, restore the last known
good state:

```bash
sudo ./scripts/uninstall.sh --restore /path/to/NVRMFB-orig.kext
```

Reboot. Then reinstall one change at a time. See [`UNINSTALL.md`](UNINSTALL.md).

## Symptom: `PrimeMode = boot-waiting-nvfb`

PrimeBridge started but never found a usable `NVRMNVDAFramebuffer`.

- Confirm NVRMFB is loaded and 3.4.1:
  ```bash
  kmutil showloaded | grep NVRMFB
  ```
- Confirm a head exists (`connected-displays = 1`, `heads 0x1`).
- Confirm the HDMI port is empty; `nvfbforce=1` does not force a head when a
  real display is connected.
- Confirm `/var/log/PrimeBridge.log` contains `found NVRMNVDAFramebuffer`.
- If NVRMFB was just updated, make sure the auxiliary kernel collection was
  rebuilt:
  ```bash
  LC_ALL=C grep -a -c nvfbforce /Library/KernelCollections/AuxiliaryKernelExtensions.kc
  ```
  Expect at least `1`.

## Symptom: `PrimeMode = staging-redirect-*` instead of `direct-kva`

Staging means PrimeBridge is copying frames instead of letting NVAccel write the
GOP directly. It works, but uses CPU and can tear.

Check in this order:

1. **Fix PAT** — `scripts/doctor.sh` must report no enabled `Fix PAT`. In the log:
   ```bash
   grep -E 'PA6 (WC|not WC)' /var/log/PrimeBridge.log
   ```
   `PA6 WC` is required. If it says `PA6 not WC`, disable every Fix PAT variant
   in `Kernel > Patch` and reboot.

2. **Geometry** — GOP and NVRMFB must match exactly:
   ```bash
   ioreg -rc PrimeBridge -d1 -l | grep -E 'GOPWidth|GOPHeight|GOPStride|NVFBWidth|NVFBHeight|NVFBPitch'
   ```
   Direct mode requires `GOPWidth == NVFBWidth`, `GOPHeight == NVFBHeight`, and
   `GOPStride == NVFBPitch`. A monitor with a different mode breaks this.

3. **Pixel format** — direct mode requires `primefmt=1` (the default). If you
   set another format for diagnosis, remove it.

4. **Mirroring** — `primemirror=1` disables direct mode by design. Remove it.

5. **Write benchmark** — the log has `igpu writes: ns per row: ...`. Direct mode
   needs the best path under ~3000 ns (`>= 2.5 GB/s`). If it is much slower,
   check PAT and whether the GOP range is mapped write-combined.

6. **`primecarve=0`** — forces the staging path. Remove it for normal use.

## Symptom: wrong colours or a skewed image

- Try `primefmt=1` (default).
- If red and blue are swapped, `primefmt=2` may be correct on another panel.
- If the image is skewed or has vertical stripes, the stride is wrong. Check
  `GOPStride`, `GOPStridePixels`, `GOPPaddingPixels`, and `NVFBPitch`.
- Use the calibration mire to test the DCN without packing:
  ```
  primecolors=1
  ```
  It cycles single-byte probes and a 1-px checkerboard. A checkerboard that
  appears as vertical stripes means the stride is wrong, not the colour order.
- `primefmt=4` is a historical artefact calibrated against a one-byte-shifted
  base address. It is not a correct format on this machine.

## Symptom: image freezes after a resolution change

The geometry check should restore the original `fKva` and reattach. If it does
not:

- check the log for `scanout geometry changed`;
- check for `restoring orig kva and re-attaching`;
- if the external display is connected, see
  [`MULTI-DISPLAY.md`](MULTI-DISPLAY.md): multi-head selection is not implemented
  yet, and PrimeBridge may be watching the wrong framebuffer.

Temporary recovery: set the internal panel back to 1920x1080, or boot with
`primecarve=0` and `-primeoff` if you only need the external display.

## Symptom: no brightness slider or brightness keys do nothing

```bash
system_profiler SPDisplaysDataType | grep -E 'PrimeBridge:|Connection Type:|Resolution:'
ioreg -rc AppleBacklightDisplay -d1 -l | head -40
grep 'brightness:' /var/log/PrimeBridge.log | tail
```

Requirements:

- the display is named `PrimeBridge`,
- `Connection Type: Internal`,
- `AppleBacklightDisplay` exists,
- the patched NVRMFB is loaded,
- the log shows `no NVKMS backlight -- using PrimeBridge for the panel backlight`.

If the display is marked external, the forced EDID was not recognized as
internal. Check that the installed NVRMFB contains the patch
(`strings ... | grep -c nvfbforce`) and that `nvfbforce=1` is active.

If `AppleBacklightDisplay` exists but the slider is missing, log out and back in
or reboot after the kext change. If the log has no brightness line, move the
slider; PrimeBridge only logs when the duty changes.

`primebright=N` performs a one-shot test at boot. It is diagnostic only; do not
leave it in normal boot-args.

## Symptom: cursor is invisible

Set `nvcursor=0`. The NVIDIA hardware cursor is rendered on the NVIDIA head and
is not visible on the iGPU-scanned panel. Software cursor rendering is the
working path.

## Symptom: USB-C monitor does not work

Expected on the HP Victus 15-fb3xxx. The USB-C DisplayPort path is wired to the
AMD iGPU, which macOS cannot drive with this stack. Use HDMI on the NVIDIA GPU.
macOS also exposes no USB-C port/resource objects. See
[`MULTI-DISPLAY.md`](MULTI-DISPLAY.md).

Do not spend time on USB-C video until the architecture changes.

## Symptom: external HDMI monitor works, internal does not

This is the current single-display limitation. The fake internal head is only
created when no real display is connected. Multi-display support is designed but
not implemented. See [`MULTI-DISPLAY.md`](MULTI-DISPLAY.md).

## Symptom: kernel panic or boot loop

1. Boot from a known-good EFI on a USB stick.
2. Mount the internal EFI.
3. Restore `EFI/OC/config.plist` from `backups/efi/` or your own backup.
4. Remove or disable the `PrimeBridge.kext` entry.
5. Restore the stock NVRMFB into `/Library/Extensions` and rebuild the auxiliary
   kernel collection.
6. Reboot.

If you cannot mount the Data volume, use the recovery environment. Do not
blindly delete `/Library/Extensions/NVRMFB.kext` without a plan to rebuild the
kernel collection.

## Symptom: `NVFBOffsetsVerified = No`

PrimeBridge could not find the `fKva`/`fPhys` pair inside
`NVRMNVDAFramebuffer`. This usually means a NullMoth layout change or a
mismatched NVRMFB version.

- Confirm NVRMFB matches NVRM (both 3.4.1).
- Check the log for `fKva found at +0x...`.
- If the object layout moved, PrimeBridge needs a code change, not a boot-arg.
  Compare `NVRMNVDAFramebuffer` in the installed NVRMFB with the source and
  update `findNvidiaFramebuffer()` / `attachNvidiaScanout()`.
- Do not hard-code a new offset without verifying that it is the KVA and that
  the following 8 bytes are the physical address.

## Symptom: installed kext is not the expected version

```bash
plutil -extract CFBundleVersion raw -o - /Library/Extensions/NVRMFB.kext/Contents/Info.plist
md5 -q /Library/Extensions/NVRMFB.kext/Contents/MacOS/NVRMFB
```

Expected on the test machine: `3.4.1` and
`45d6d7f72010a95d243d8cc01a74d0fe`. See [`ARTIFACTS.md`](ARTIFACTS.md) for the
full table. The repo-root `NVRMFB.kext` is 2.7.2 and the repo-root
`NVRMFB-orig.kext` is 2.6.6; neither belongs on a 3.4.1 install.

## Symptom: `kmutil` says the kext is not authentic or not approved

The patched NVRMFB is ad-hoc signed. After installing:

1. Open **System Settings > Privacy & Security**.
2. Approve the blocked kernel extension if macOS asks.
3. Reboot.

If the prompt does not appear, reinstall with `scripts/install-nvrmfb.sh` and
watch for the approval message. Do not disable SIP beyond what the existing
OpenCore configuration already does.

## Symptom: EFI checks fail in `doctor.sh`

`doctor.sh` only reads `/Volumes/EFI/EFI/OC/config.plist`. If the EFI is not
mounted, it reports a warning and skips the checks. Mount it:

```bash
diskutil mount disk0s2
```

Then re-run the doctor, and unmount it when done. Do not edit `config.plist`
without a backup.

## Getting help

Open an issue with the [test report](../.github/ISSUE_TEMPLATE/test-report.yml)
template. Include:

- laptop model, CPU, iGPU and dGPU PCI IDs;
- panel resolution/refresh;
- macOS, NullMoth, PrimeBridge versions;
- whether Fix PAT is disabled;
- `./scripts/doctor.sh` summary;
- `ioreg -rc PrimeBridge -d1 -l`;
- `ioreg -rc NVRMNVDAFramebuffer -d1 -l`;
- the end of `/var/log/PrimeBridge.log`;
- what you changed since the last working boot.
