# Multi-display

Goal: the internal panel and an external monitor work at the same time, as two
independent displays in an extended desktop. PrimeBridge keeps driving the
internal panel through the AMD iGPU; NullMoth drives the external monitor
through the NVIDIA GPU.

This page records what the hardware allows, why the current build cannot do it,
and the implementation plan. **Nothing on this page is implemented yet.**

## Current state

Hardware inspection (`nvfb-connectors`) on the HP Victus 15-fb3xxx RTX 4050
showed `handles=1 heads=4 | 0:0x100(con=0x1,hm=0xf,int=0,type=0x800,conn=0)` —
the dGPU only exposes a single physical connector (`0x100`, HDMI), while the
internal panel and USB-C DP Alt Mode are wired to the AMD Radeon 740M iGPU.
Because NVRM only exposes one connector on this laptop, simultaneous independent
extended desktop via two dGPU heads is not possible on this hardware.

Instead, `nvfbforce=2` provides:

- **Booted unplugged (internal panel only):** NVRMFB creates the fake `1920x1080@144`
  internal head (`PrimeBridgeInternalHead=Yes`) and PrimeBridge enters `direct-kva`
  (144 Hz direct scanout, 0 µs copy work).
- **Booted with an external HDMI monitor:** NVRMFB sees the real display on `0x100`,
  does not tag `PrimeBridgeInternalHead`, and PrimeBridge immediately enters
  `bypass-external-display` (`PrimeMode = bypass-external-display`), leaving
  `debug.nvaccel_iop_flip` untouched so NullMoth uses zero-copy GPU flips on the
  external monitor. (Remove `-nvrmnoflip` from `boot-args` for full speed.)
- **HDMI hotplugged after booting unplugged:** NVRMFB's `adoptRelightMode()` lets
  the external monitor negotiate its own preferred/native resolution and refresh
  rate without forcing `1920x1080@144` onto the monitor, and PrimeBridge switches
  to `hotplug-mirror` — scaling/mirroring the external framebuffer onto the
  internal GOP panel (and restoring `direct-kva` if unplugged again).

## Port routing on the HP Victus 15-fb3xxx

| Port | Wired to | macOS can drive it with this stack? | Recommended use |
|---|---|---|---|
| Internal panel | AMD Radeon 740M iGPU | Yes, via the GOP + PrimeBridge | Internal display |
| HDMI | NVIDIA RTX 4050 | Yes, through NullMoth NVRMFB | External display |
| USB-C (DisplayPort Alt Mode) | AMD Radeon 740M iGPU | No | Data/power only |

The USB-C port is the important dead end. HP Victus 15 designs wire HDMI to the
discrete GPU and USB-C DisplayPort to the integrated GPU. On this machine that
means the USB-C video path lands on the same unsupported Radeon 740M that the
internal panel uses, so it cannot be driven by NullMoth or by PrimeBridge.
macOS also exposes no USB-C port/resource objects
(`AppleUSB30XHCITypeCPort`, `AppleUSBHostResourcesTypeC`), which is consistent
with the port not being modeled as a video source.

Board identification: `8DD0` = HP Victus 15-fb3xxx. The platform is
Ryzen 7 7445HS + Radeon 740M (`1002:1901`) + RTX 4050 Laptop (`10de:28a1`).

Use HDMI for the external monitor.

## The blocker in NVRMFB

`nvfbforce` is implemented in `NVRMFB-patch/nvfbforce-2.9.patch`, in
`kexts/NVRMFB/fb/nvrm-fb.cpp`. The important loop is:

```c
for (int pass = 0; pass < (force ? 2 : 1) && gNDpy == 0; pass++)
for (NvU32 i = 0; i < n && !(pass && gNDpy); i++) {
    if (pass) {
        /* only HDMI connectors; set gForcedDpy */
    }
    ...
    if (connected) gDpy[gNDpy++] = ...;
}
```

Read the outer condition carefully: the second pass is only entered while
`gNDpy == 0`. If the first pass adds the real HDMI monitor, the forced pass never
runs. That is deliberate for the current single-head design — a real monitor
wins — but it is exactly what blocks simultaneous operation.

The patch already marks the forced EDID as internal:

```c
r->internal = si.internal || (dd->edid.bufferSize == sizeof kForcedEdid &&
                             memcmp(dd->edid.buffer, kForcedEdid, ...) == 0);
```

So the kernel side already knows a forced head is "internal". The missing pieces
are creating both heads and directing PrimeBridge at only the internal one.

## Second blocker: which framebuffer PrimeBridge redirects

`PrimeBridge::findNvidiaFramebuffer()` currently walks all
`NVRMNVDAFramebuffer` services and takes the first candidate with a valid
`nvScanoutInfo` reply. With one display that is the only framebuffer. With two
displays it might be the external one. Redirecting the external framebuffer to
the internal GOP would corrupt the external output (or fail the geometry check).

`attachNvidiaScanout()` also re-reads `nvScanoutInfo` on the selected service and
verifies geometry against the GOP. It must select the **internal** framebuffer
before this point.

## Proposed design: `nvfbforce=2`

Extend the boot-arg from a boolean to a mode:

| Value | Behaviour |
|---|---|
| `0` or absent | No forced head. Real displays only. |
| `1` | Current behavior: force one head only when no real display exists. |
| `2` | Keep all real displays **and** add one fake internal head. |

### NVRMFB patch changes

1. In `kapiInit()`, always run the real-display pass.
2. For `nvfbforce=2`, run a second pass that finds a free connector, forces the
   PrimeBridge EDID, marks it internal, and appends it to `gDpy` even when
   `gNDpy > 0`.
3. Never force a connector that is already in `gDpy`, including the real HDMI
   connector. Prefer an unused connector whose HDA type is HDMI (`0x800`, the
   current filter). If the only free connector is DP, extend the filter and test
   the forced EDID on that link. If no free connector exists, do not force; log
   why.
4. Make hotplug stable:
   - the fake internal head must not be removed when a real monitor is plugged
     or unplugged;
   - a real monitor added later is appended as a separate external head;
   - a real monitor removed later is removed without disturbing the fake head.
5. Log both the real and forced connector, their handles, head masks, and
   display indices, so the next test can tell whether the GPU can drive both at
   once.

The main uncertainty is whether the RTX 4050 exposes a second forceable
connector/head while HDMI is active. `gDpy` has room for
`NVKMS_KAPI_MAX_CONNECTORS * 2` entries, but the hardware's head masks and the
NVKMS mode-set may not allow two independent heads on a laptop dGPU. This must
be tested before relying on the design.

### PrimeBridge changes

1. Enumerate **all** `NVRMNVDAFramebuffer` instances.
2. For each, call `nvScanoutInfo` and read the IORegistry `built-in` property and
   `IOFBDependentIndex`.
3. Select the internal framebuffer by this order:
   1. `built-in` present and true;
   2. geometry and pitch exactly match the GOP (`GOPWidth`, `GOPHeight`,
      `GOPStride`);
   3. lowest `IOFBDependentIndex`.
4. If the candidates are ambiguous, do not redirect; log the candidates and stay
   idle. A wrong redirect is worse than no redirect.
5. Redirect only the selected internal framebuffer. Leave every other
   `NVRMNVDAFramebuffer` untouched, so NullMoth can flip on the external display
   directly.
6. Publish new diagnostics: `NVFBDisplayCount`, `NVFBSelectedIndex`,
   `NVFBSelectedBuiltIn`, `NVFBExternalCount`.
7. Keep direct mode enabled only when the selected internal framebuffer's
   geometry/pitch match the GOP. Do not require the external framebuffer to
   match.
8. In `tickNullMoth`, keep the geometry re-check scoped to the selected internal
   framebuffer. A mode change on the external display must not reset the
   internal redirect.

### The global `debug.nvaccel_iop_flip` problem

`debug.nvaccel_iop_flip=0` selects NVAccel's CPU copy path. It is a global
sysctl, not per-display. With two displays, both heads use the same choice:

- If it stays `0`, the internal redirect works but the external display also
  uses the copy path. It may still display, but with unnecessary CPU work and
  tearing.
- If it becomes `1`, the external display flips directly, but NVAccel no longer
  writes frames into the redirected internal framebuffer, so the internal panel
  freezes.

The correct fix is a per-display decision in NVAccel/NVRMFB: copy for the
built-in forced head, direct flip for real external heads. That is a NullMoth
change beyond the current `nvfbforce` patch and needs its own review.

For the first multi-display milestone, keep the global flag at `0`, accept the
copy path on the external display, and prove that both displays can be
independent. Optimize the external path afterwards.

## Implementation phases

### Phase 1 — prove two heads exist

- Patch `nvfbforce=2`; do not change PrimeBridge yet.
- Boot with HDMI connected and `nvfbforce=2`.
- Check that `NVRMDisplay` exposes two displays and that
  `NVRMNVDAFramebuffer` exposes two framebuffers, one `built-in`.
- If the GPU cannot expose two heads, stop and document the limitation.

### Phase 2 — select the internal framebuffer

- Implement the selection order in `findNvidiaFramebuffer()`.
- Add the registry diagnostics.
- Boot with HDMI connected; verify PrimeBridge selects the `built-in`
  framebuffer and reaches `direct-kva` while the external display stays alive.

### Phase 3 — extended desktop

- Verify WindowServer shows two independent displays.
- Drag a window between them; verify no mirroring and no freeze.
- Check the internal panel rate and the external rate independently.
- Test changing the external mode and unplugging/replugging HDMI.

### Phase 4 — performance and robustness

- Investigate per-display flip handling.
- Test sleep/wake, lid close, and hotplug.
- Test with an external monitor at 1080p60, 1440p, and 4K if available.
- Update `scripts/doctor.sh` to report the two-display state.

## Test matrix

| Scenario | `nvfbforce` | Expected |
|---|---|---|
| No external monitor | `1` | Internal works, direct mode, 144 Hz |
| No external monitor | `2` | Same as `1`; fake head still works |
| HDMI monitor connected | `1` | External only; internal unavailable (current) |
| HDMI monitor connected | `2` | Internal + external extended desktop |
| HDMI monitor hotplugged after boot | `2` | External appears; internal keeps running |
| HDMI monitor unplugged | `2` | External disappears; internal keeps running |
| USB-C monitor | any | Not supported; document the iGPU routing |

## Why not other approaches

**USB-C external monitor.** The port's DisplayPort path is on the AMD iGPU.
macOS has no driver for that display controller. PrimeBridge only knows how to
reuse the firmware GOP framebuffer, not how to bring up an iGPU display pipe for
a second output. Even if the USB-C port were muxed to the NVIDIA GPU on another
model, this machine is not.

**Mirroring.** `primemirror=1` produces the same image on both outputs. It does
not provide extra desktop space, it disables direct mode, and it still depends
on the single fake head.

**Two PrimeBridge instances.** A second instance would need a second GOP
framebuffer for the external display, and the external display is not on the
iGPU. There is nothing to redirect.

**Driving the internal panel from the NVIDIA GPU.** This is the MUX-less hardware
limitation the project exists to work around. The panel is not connected to the
NVIDIA GPU.

## Recovery during testing

Multi-display changes are riskier than the current single-display path. Before
testing:

- keep a known-good EFI on a USB stick;
- keep the stock 3.4.1 NVRMFB in `backups/nvrmfb/`;
- know the `-primeoff` escape hatch;
- have an HDMI monitor available, because it is also the recovery display for
  the NVIDIA stack.

If the internal panel goes black but the external monitor works, use the external
display to collect `ioreg`, the log, and `scripts/doctor.sh` output before
changing anything.

## References

- Patch: `NVRMFB-patch/nvfbforce-2.9.patch`
- NVRMFB source: `kexts/NVRMFB/fb/nvrm-fb.cpp` in the NullMoth 3.4.1 tree
- Selection code: `PrimeBridge-source/src/PrimeBridge.cpp`,
  `findNvidiaFramebuffer()` and `attachNvidiaScanout()`
- Test procedure: [`TESTING.md`](TESTING.md)
