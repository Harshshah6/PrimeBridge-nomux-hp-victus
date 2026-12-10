# Architecture

PrimeBridge is a small IOService driver that bridges two otherwise unrelated
pieces of the graphics stack:

- **NullMoth's NVRMFB/NVAccel** render and composite on the NVIDIA GPU, but
  their display output is a fake connector.
- **The firmware GOP** left a live framebuffer on the AMD iGPU, and the AMD
  display controller (DCN) keeps scanning it to the internal panel.

PrimeBridge points NullMoth's framebuffer at the GOP buffer, so the pixels
NVIDIA produces are the pixels the panel scans.

```
┌────────────────────────────── macOS / WindowServer ──────────────────────────────┐
│                                                                                  │
│   Metal apps ──► NVAccel (NVIDIA) ──► NVRMFB scanout buffer ──► fake HDMI head    │
│                        │                         │                               │
│                        │ (copy path)             │ (NVRMFB framebuffer object)   │
│                        ▼                         ▼                               │
│                 PrimeBridge redirect ──► GOP framebuffer on AMD iGPU             │
│                                                  │                               │
│                                      DCN scanout │                               │
│                                                  ▼                               │
│                                          internal eDP panel                      │
└──────────────────────────────────────────────────────────────────────────────────┘
```

The external HDMI port on the NVIDIA GPU is separate. In the current
single-display design it is either unused or it suppresses the fake internal
head. See [`MULTI-DISPLAY.md`](MULTI-DISPLAY.md).

## Components

| Component | Role |
|---|---|
| `PrimeBridge.kext` | Finds the GOP framebuffer and the NVRMFB scanout object, redirects the internal head, drives the iGPU backlight, publishes diagnostics. |
| Patched `NVRMFB.kext` | NullMoth framebuffer with `nvfbforce`: creates a fake HDMI head with a built-in EDID when the NVIDIA GPU has no display. |
| `NVRM.kext` | NullMoth core driver. |
| `NVAccel.kext` | NullMoth Metal accelerator; composites and writes frames. |
| `NVRMAGDC.kext` | NullMoth power/AGDC integration. |
| OpenCore | Injects `PrimeBridge.kext` and the boot-args; supplies SMBIOS. |

## Boot sequence

1. OpenCore injects `PrimeBridge.kext` and the boot-args.
2. The firmware GOP has already programmed a framebuffer on the AMD iGPU. The
   DCN continues scanning it; that is why the panel shows the boot picker and
   the early boot UI.
3. NullMoth loads. With `nvfbforce=1` and no monitor on the NVIDIA HDMI port,
   NVRMFB's `kapiInit()` forces one empty HDMI connector "connected" with the
   built-in 1920x1080@144 EDID. A display head and an `NVRMNVDAFramebuffer`
   appear on the NVIDIA side.
4. PrimeBridge starts on the AMD iGPU PCI device. It attaches the GOP
   framebuffer, selects the register layout from the iGPU PCI ID, and waits.
5. Once NVRMFB and NVAccel are armed, PrimeBridge calls
   `NVRMNVDAFramebuffer::callPlatformFunction("nvScanoutInfo", ...)`, reads the
   scanout buffer's KVA/physical address/geometry, and finds the private `fKva`
   field by scanning for the KVA/physical pair.
6. PrimeBridge redirects `fKva` to cached system-RAM staging (or later directly
   to the GOP), and copies/diffs frames on a timer. NVAccel writes into the
   redirect target; the DCN scans the GOP buffer.
7. When the iGPU write benchmark is fast enough and the geometry matches,
   PrimeBridge points `fKva` at the GOP buffer itself. NVAccel now writes the
   panel buffer directly (`PrimeMode = direct-kva`).

## Why the GOP framebuffer

On a MUX-less laptop the internal panel is wired only to the iGPU. macOS has no
Radeon 740M driver, but the firmware has already:

- trained the eDP link,
- programmed the DCN timing,
- allocated a framebuffer in iGPU-accessible memory,
- left the DCN scanning it.

PrimeBridge does not reinitialize the display. It reuses that live state. This
is why it can work without an AMD driver and why it is fragile across firmware
changes: if the GOP framebuffer is missing or not 32 bpp, PrimeBridge refuses to
start.

`BootFramebuffer::attach()` reads the framebuffer base, size, stride, depth, and
flag bits from the IGPU's PCI BAR0 / firmware framebuffer info. It requires:

- a 32 bpp framebuffer,
- a stride of at least `width * 4`,
- a base inside the iGPU BAR0 range.

It publishes `GOPWidth`, `GOPHeight`, `GOPStride`, `GOPDepth`, `GOPPhys`,
`BAR0Phys`, `BAR0Len`, and `GOPFlagBits` for diagnosis.

## Pixel format

The GOP is standard BGRX8888 (byte0=B, byte1=G, byte2=R, byte3=unused) and
macOS writes 32BGRA with the same byte order. The default `primefmt=1` masks off
the reserved byte and writes the other three unchanged. There is no crossbar
correction on this machine.

Other formats are diagnostics, not normal operation:

| `primefmt` | Meaning |
|---|---|
| `1` | BGRX8888, byte3=0 (default) |
| `2` | RGBX8888 (R/B swapped) |
| `3` | raw 32BGRA passthrough |
| `0` | legacy "Mirrored Blue" from 0.3.1 |
| `4` | comparison-only, calibrated against a one-byte-shifted base; not correct |

`primecolors=1` draws a raw calibration mire that cycles single-byte probes and
a checkerboard, so the DCN crossbar and stride can be measured without any
packing assumptions.

## The NVRMFB redirect

### The ABI

`nvScanoutInfo` is a NullMoth private platform function. The request struct is
ABI version 2 and 0x50 bytes (`NVRMVramRequest` in `PrimeBridge.hpp`). It
returns:

- `kva` — kernel virtual address of the scanout buffer (`fKva`),
- `phys` — BAR1 physical address,
- `width`, `height`, `pitch`, `actualSize`,
- `handle`, `allocationCookie`.

### Finding `fKva`

NullMoth moved its private object layout between versions, so PrimeBridge does
not hard-code the offset. It scans the `NVRMNVDAFramebuffer` object from `+0x40`
to `+0x1000` in 8-byte steps for a pointer equal to `kva` immediately followed by
a `uint64_t` equal to `phys`. That pair identifies `fKva` uniquely. The result is
published as `NVFBKvaOffset`; on 3.4.1 it is `872` (`0x368`) (on 3.1 it was `864` / `0x360`).

The store is only made if the pair is found. A failed scan leaves
`NVFBOffsetsVerified = No` and PrimeBridge does not redirect.

### Staging mode

If the pair is found, PrimeBridge initially:

1. allocates a cached system-RAM buffer (`staging_`) sized `pitch * height`,
2. allocates a `shadow_` buffer of the same size for row diffs,
3. copies the current scanout contents into staging,
4. stores `staging_` into `fKva`.

NVAccel's `performTransaction` then deposits frames into cached RAM. The timer
(`primehz`, default 60 Hz) walks each row, compares it with `shadow_`, and writes
changed rows into the GOP with `BootFramebuffer::blitRow()`.

This path costs a CPU copy and can tear because NVAccel writes staging on its own
workloop while PrimeBridge reads it. It is the safe fallback.

### Direct mode

PrimeBridge probes the iGPU once the screen has been still:

- maps BAR5,
- reads the GC/MMHUB framebuffer location registers,
- finds the iGPU VRAM window,
- maps the GOP range in VRAM,
- benchmarks writes through BAR0, BAR0 write-combined, and VRAM
  write-combined.

If the best path is at least ~2.5 GB/s (`fastWrites_`), the geometry matches the
GOP exactly (`width`, `height`, `pitch`), the pixel format is 1, and mirroring is
off, PrimeBridge stores `fb_.base()` into `fKva`:

```
PrimeMode = direct-kva
NVAccel now writes its frames straight into the panel's buffer
```

On the test machine this reports `work avg 0 us`, `rows/tick 0`, and the panel at
143.6–143.8 Hz. The DCN scans the same buffer NVAccel writes, so tearing is still
possible, but there is no copy and no diff.

`primecarve=0` keeps the staging path. `primedirect` and `primecarve` exist for
bring-up and recovery.

### Geometry changes

Every ~64 ticks (about once a second) PrimeBridge re-reads `nvScanoutInfo` and
compares geometry and KVA with what it attached. If the mode changed or the
pointer no longer points where PrimeBridge expects, it:

1. restores `fKva` to the original NVRMFB VRAM pointer,
2. marks the redirect dead,
3. reattaches on a later tick.

This prevents a stale copy loop from walking the wrong stride after a mode
change. It is also why a mode change on an external display must not be confused
with an internal change; that is part of the multi-display work.

## Register layouts

PrimeBridge selects a layout from the iGPU PCI device ID:

| PCI ID | GPU | GC / DCN |
|---|---|---|
| `1002:1681` | Radeon 680M (Rembrandt) | GC 10.3.3 / DCN 3.1.2 |
| `1002:15BF` | Phoenix | GC 11.0.x / DCN 3.1.4 |
| `1002:15C8` | Phoenix | GC 11.0.x / DCN 3.1.4 |
| `1002:1900` | Phoenix/Hawk Point | GC 11.0.x / DCN 3.1.4 |
| `1002:1901` | Radeon 740M (HawkPoint2) | GC 11.0.4 / DCN 3.1.4 |

The layout supplies dword offsets into BAR5 for the GC and DCN segment bases,
the framebuffer location registers, and the OTG timing/frame-counter registers.
The test machine reports:

```
RegisterLayout = HawkPoint (GC 11.0.3/11.0.4 / DCN 3.1.4)
GCBase         = 4704  (0x1260)
DCNBase        = 13504 (0x34C0)
```

Every field can be overridden for bring-up:
`primegcb`, `primedcnb`, `primefbofs`, `primefbbase`, `primefbtop`,
`primeotgctl`, `primeotgh`, `primeotgv`, `primeotgf`, `primeotgs`.

The segment bases come from the APU's IP discovery table, not from a public
register header, which is why they are selected per family rather than computed.

## Panel refresh measurement

The OTG frame counter in DCN is read on the 720-tick statistics boundary.
`hz100()` converts the counter delta and elapsed absolute time into hundredths
of a hertz, which produces the `panel 143.81 Hz` field in the `rate-hint` line.
This is a measurement of what the DCN is actually scanning, not a request.

## Brightness

The panel backlight is on the iGPU, not the NVIDIA GPU. macOS normally offers a
brightness slider only for a display it considers built-in and only if a
backlight handler exists.

The patch makes the forced EDID internal. NVRMFB's `publishBacklight()` then
looks for a backlight provider. If NVKMS has none, it finds the `PrimeBridge`
service and uses it as the handler:

```
fb0: no NVKMS backlight -- using PrimeBridge for the panel backlight
```

PrimeBridge implements `callPlatformFunction("NVRMBacklight", ...)`:

- read: return 80%,
- write: scale the duty cycle in DCN `PWRSEQ0_BL_PWM_CNTL`.

The register is at `DCNBase + kBlPwmCntl` dwords into BAR5. The low 16 bits are
the duty. The log prints the old and new register value:

```
brightness: panel 80% (PWRSEQ0_BL_PWM_CNTL 0x... -> 0x...)
```

`primebright=N` performs a one-shot duty scale during the iGPU probe for
diagnosis.

The result is an `AppleBacklightDisplay` with a working slider and brightness
keys. The display must be marked **Internal**; otherwise macOS hides the
slider.

## Why `Fix PAT` must be off

The direct path maps the GOP's VRAM range write-combined. The OpenCore
`Fix PAT` kernel patch changes the PAT entries so that the write-combining
memory type is no longer honored. The iGPU write benchmark then collapses from
roughly 2 µs per row to roughly 40 µs per row, `fastWrites_` stays false, and
PrimeBridge remains in staging mode.

Disable every `Fix PAT` variant in `Kernel > Patch`:

- `Algrey / Zormeister | _mtrr_update_action | Fix PAT | 15.0+`
- `Shaneee | _mtrr_update_action | Fix PAT | 10.13+`
- `Shaneee / Zormeister | _mtrr_update_action | Fix PAT | 15.0+`

`scripts/doctor.sh` fails if any of them is enabled. The log reports `PA6 WC`
when the PAT is correct and `PA6 not WC` when it is not.

## Why no hardware cursor

The NVIDIA hardware cursor is rendered by the NVIDIA display engine into its own
head. On this setup the visible output is scanned by the AMD DCN from the GOP
buffer, so an NVIDIA cursor would not appear. The working configuration uses
`nvcursor=0`, which makes macOS draw the cursor in software into the
framebuffer. The AMD cursor plane is not used.

## Why no HDR / 10-bit / VRR

The GOP framebuffer is 32 bpp 8-bit BGRX. The DCN timing is whatever the firmware
programmed. PrimeBridge does not program color management, link training, or
variable refresh. Those would require a real iGPU display driver, not a
framebuffer bridge.

## Failure modes

| Failure | Result |
|---|---|
| No GOP framebuffer / not 32 bpp | PrimeBridge does not start |
| NVRMFB not loaded or no head | `PrimeMode = boot-waiting-nvfb` |
| No `nvScanoutInfo` reply | stays waiting |
| `fKva` pair not found | no redirect, `NVFBOffsetsVerified = No` |
| Geometry mismatch | staging only, or no direct switch |
| Slow iGPU writes | staging only |
| PAT fix enabled | staging only |
| `-primeoff` | PrimeBridge probe returns null; no redirect |
| No backlight provider | no brightness slider; panel may stay at firmware level |

## Source map

| File | Responsibility |
|---|---|
| `PrimeBridge-source/src/PrimeBridge.cpp` | IOService lifecycle, layout selection, NVRMFB discovery/redirect, timer, direct-mode switch, brightness, logging |
| `PrimeBridge-source/src/PrimeBridge.hpp` | Driver state, `NVRMVramRequest` ABI, register fields |
| `PrimeBridge-source/src/BootFramebuffer.cpp` | GOP framebuffer discovery, write-combined mapping, row blit, test patterns, calibration mire |
| `PrimeBridge-source/src/FrameSource.hpp` | Optional explicit frame-source API |
| `PrimeBridge-source/src/version.h` | Version source of truth |
| `NVRMFB-patch/nvfbforce-2.9.patch` | Fake head, forced EDID, internal marking, backlight fallback |
