<div align="center">

# PrimeBridge

**NVIDIA-accelerated macOS on the internal screen of MUX-less AMD laptops**

![version](https://img.shields.io/badge/version-0.4.9-blue)
![NullMoth](https://img.shields.io/badge/NullMoth-3.4.1-black)
![tested](https://img.shields.io/badge/tested-HP%20Victus%2015--fb3xxx-red)
![license](https://img.shields.io/badge/license-MIT-green)

</div>

PrimeBridge lets macOS render on the NVIDIA GPU through [NullMoth](https://nullmothsystems.com) and show the result on a laptop panel that is physically wired to the AMD iGPU. It reuses the framebuffer the firmware (GOP) already left on the iGPU and points NullMoth's accelerator at it.

> [!WARNING]
> PrimeBridge is a kernel extension that writes to iGPU memory and changes a private pointer inside NullMoth's NVRMFB kext. It comes with no warranty. Keep an HDMI monitor and a USB stick with a known-good EFI at hand. Read [`docs/INSTALL.md`](docs/INSTALL.md) and [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md) before your first boot.

## Status

This fork is tuned for one machine and verified on it:

| | |
|---|---|
| Laptop | HP Victus 15-fb3xxx (board `8DD0`) |
| CPU | Ryzen 7 7445HS (6 cores) |
| iGPU | Radeon 740M, `1002:1901`, HawkPoint2, GC 11.0.4 / DCN 3.1.4 |
| dGPU | GeForce RTX 4050 Laptop, `10de:28a1` |
| Panel | 1920x1080, 144 Hz |
| Software | macOS 26.7.3 (25G342), NullMoth 3.4.1, PrimeBridge 0.4.9 |

On this machine the internal panel runs at **144.00 Hz reported / 143.6–143.8 Hz measured** with **direct scanout** (`PrimeMode = direct-kva`: NVAccel writes the panel buffer itself, 0 µs copy work) and working **brightness** through the iGPU's DCN PWM backlight.

Upstream PrimeBridge 0.4.8 still targets the Acer Nitro V 15 (Ryzen 5 7535HS, Radeon 680M, RTX 4050 Laptop, NullMoth 2.6.3). This fork adds Phoenix/Hawk Point layouts and NullMoth 3.4.1 support (previously verified on 3.1).

### What works

- Internal panel at 144 Hz with direct scanout.
- Brightness slider and brightness keys.
- NullMoth 3.4.1 (NVRM, NVRMFB, NVAccel, NVRMAGDC).
- Recovery through a stock NVRMFB and `-primeoff`.

### Not there yet

- **Simultaneous internal + external extended desktop.** A real HDMI monitor currently suppresses the fake internal head. The experimental `primemirror=1` path can mirror at the staging rate, but extended desktop needs the multi-head work in [`docs/MULTI-DISPLAY.md`](docs/MULTI-DISPLAY.md).
- **USB-C video.** On the Victus 15-fb3xxx the USB-C DisplayPort path is wired to the AMD iGPU, which macOS cannot drive here. HDMI is the usable external port. Details and evidence are in [`docs/MULTI-DISPLAY.md`](docs/MULTI-DISPLAY.md).
- Sleep/wake, lid close, and hotplug are not yet validated.
- Tearing is possible because the iGPU scans the same buffer NVAccel writes into.
- HDR, 10-bit output, VRR, and a hardware cursor are not viable on this GOP path.

## Requirements

- An AMD APU with a Radeon 680M (`1002:1681`) or Phoenix/Hawk Point 740M/760M/780M (`1002:15BF`, `15C8`, `1900`, `1901`). The register layout is selected from the PCI ID.
- **NullMoth 3.4.1** installed and booting on an external monitor. The patched NVRMFB in this repo is built for 3.4.1.
- At least one HDMI connector wired to the NVIDIA GPU. For the current single-display mode it must be empty at boot.
- macOS already booting normally. PrimeBridge does not fix USB mapping, graphics bring-up, or boot problems.
- A 32 bpp firmware framebuffer inside the iGPU's BAR0. PrimeBridge refuses anything else.
- The OpenCore `Fix PAT` patch disabled. See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md#why-fix-pat-must-be-off).

## Quick start

Read [`docs/INSTALL.md`](docs/INSTALL.md) for the full walkthrough. The short version:

1. Back up your EFI and the working `/Library/Extensions/NVRMFB.kext`.
2. Build PrimeBridge, copy `PrimeBridge-source/build/PrimeBridge.kext` (or the release copy) to `EFI/OC/Kexts/`, and add it to `Kernel > Add` in `config.plist`.
3. Disable every `Fix PAT` kernel patch.
4. Add the required boot-args (your existing args stay):
   ```
   nvfb=1 nvaccel=1 nvfbheads=4 -nvrmnoflip nvfbforce=1 nvcursor=0 primehz=144
   ```
5. Install the patched NVRMFB:
   ```bash
   sudo ./scripts/install-nvrmfb.sh
   ```
6. Unplug any monitor from the NVIDIA HDMI port and reboot. This is the first reboot after all four pieces are in place; do not reboot between the kext install and the EFI changes.
7. Check the result:
   ```bash
   ./scripts/doctor.sh
   ```

`scripts/doctor.sh` is read-only. It reports what is loaded, whether direct mode engaged, the PAT state, the panel rate, and whether the EFI entry and boot-args are sane.

## Documentation

| Document | What it covers |
|---|---|
| [`docs/INSTALL.md`](docs/INSTALL.md) | Prerequisites, OpenCore setup, boot-args, NVRMFB install, first boot |
| [`docs/UNINSTALL.md`](docs/UNINSTALL.md) | Full removal and rollback to stock NVRMFB |
| [`docs/BUILDING.md`](docs/BUILDING.md) | Building PrimeBridge and rebuilding the patched NVRMFB |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Data path, staging/direct mode, brightness, PAT, register layouts |
| [`docs/MULTI-DISPLAY.md`](docs/MULTI-DISPLAY.md) | USB-C/HDMI routing, current blocker, proposed multi-head design |
| [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md) | Symptom-by-symptom diagnosis and recovery |
| [`docs/TESTING.md`](docs/TESTING.md) | Test matrix, pass criteria, data collection |
| [`docs/ROADMAP.md`](docs/ROADMAP.md) | Prioritized work after 0.4.9 |
| [`docs/RELEASE.md`](docs/RELEASE.md) | Versioning, packaging, release checklist |
| [`docs/ARTIFACTS.md`](docs/ARTIFACTS.md) | Which `.kext` in the tree is current, legacy, or invalid |

## Repository layout

| Path | What it is |
|---|---|
| `PrimeBridge-source/` | PrimeBridge driver sources and build entry point |
| `NVRMFB-patch/` | `nvfbforce` patch for NullMoth 2.9–3.4.1 and NullMoth's license/notice |
| `scripts/` | `doctor`, `install-nvrmfb`, `uninstall`, `build`, `package`, `verify-release` |
| `docs/` | User, build, architecture, testing, and release documentation |
| `install-nvrmfb.sh` | Compatibility wrapper for `scripts/install-nvrmfb.sh` |
| `NVRMFB-3.4.1.kext` | Patched 3.4.1 build (gitignored artifact) |
| `NVRMFB.kext` | Legacy patched 2.7.2 build — **not** 3.4.1 (gitignored artifact) |
| `NVRMFB-orig.kext` | Legacy stock 2.6.6 — **not** a 3.4.1 rollback (gitignored artifact) |

See [`docs/ARTIFACTS.md`](docs/ARTIFACTS.md) before using any kext from this folder.

## Quick diagnosis

```bash
tail -40 /var/log/PrimeBridge.log
ioreg -rc PrimeBridge -d1 | grep -E 'PrimeMode|NVFB|GOP|RegisterLayout'
ioreg -rc NVRMNVDAFramebuffer -d1 -l | grep -E 'IOFBDependentIndex|built-in'
sysctl debug.nvaccel_iop debug.nvaccel_iop_flip debug.nvaccel_surface_gpu_timeouts
```

A healthy start ends with a line like:

```
rate-hint: 144 Hz, work avg 0 us max 3 us, GOP writes avg 0 us, rows/tick 0, panel 143.81 Hz, direct
```

If the panel is black, use the recovery path in [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md). The two fastest escapes are a real HDMI monitor on the NVIDIA GPU and the `-primeoff` boot-arg.

## Feedback

The goal is a driver that works on any MUX-less AMD + NVIDIA laptop. Open an issue with the [test report](.github/ISSUE_TEMPLATE/test-report.yml) template or reach the maintainer on Discord: **@64417**.

Include the laptop model, PCI IDs, panel resolution, macOS/NullMoth/PrimeBridge versions, the Fix PAT state, `ioreg -rc PrimeBridge -d1`, and the end of `/var/log/PrimeBridge.log`. Running `./scripts/doctor.sh` and pasting its summary is usually enough to start.

## License

PrimeBridge (`PrimeBridge-source/`, `scripts/`, and the docs) is under the [MIT License](LICENSE).

`NVRMFB-patch/` and the patched `NVRMFB.kext` are derived from NullMoth 2.6.x–3.4.1 and stay under the [PolyForm Noncommercial License 1.0.0](NVRMFB-patch/NullMoth-LICENSE): noncommercial use only. Copyright (c) 2026 NullMoth Systems. This project is not affiliated with NullMoth Systems.
