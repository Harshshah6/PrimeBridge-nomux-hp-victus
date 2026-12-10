# Testing

This page defines what "working" means and how to collect comparable data. The
current release is validated on one machine; reports from other laptops are the
point of the project.

## Test machine

| | |
|---|---|
| Laptop | HP Victus 15-fb3xxx, board `8DD0` |
| CPU | Ryzen 7 7445HS |
| iGPU | Radeon 740M `1002:1901`, HawkPoint2, GC 11.0.4 / DCN 3.1.4 |
| dGPU | RTX 4050 Laptop `10de:28a1` |
| Panel | 1920x1080 144 Hz |
| OS | macOS 26.7.3 (25G342) |
| NullMoth | 3.4.1 |
| PrimeBridge | 0.4.9 |

## Pass criteria for 0.4.9

A run passes when all of these are true:

1. All NullMoth kexts load at 3.4.1, PrimeBridge at 0.4.9.
2. `PrimeMode = direct-kva`.
3. `NVFBOffsetsVerified = Yes` and `NVFBKvaOffset = 872` (on 3.4.1; 864 on 3.1).
4. GOP and NVRMFB geometry match exactly.
5. `rate-hint` reports the internal panel at 143.6–143.8 Hz with
   `work avg 0 us` and `direct`.
6. `system_profiler SPDisplaysDataType` reports `PrimeBridge`, 1920x1080,
   144.00 Hz, connection type Internal.
7. The brightness slider and keys change the panel and log a
   `brightness: panel N%` line.
8. No kernel panic, NVRM timeout, or GPU fault during a 10-minute idle run.
9. A still desktop, a video, a window drag, and a full-screen app all render
   without corruption.
10. Sleep/wake, lid close, and hotplug are recorded, even if they fail.

## Single-display matrix

| # | Scenario | Procedure | Expected |
|---|---|---|---|
| 1 | Cold boot, HDMI empty | Boot, wait 60 s | Internal desktop, direct-kva, 144 Hz |
| 2 | Static desktop | Leave still 2 min | No corruption, no log spam, panel steady |
| 3 | Window drag | Drag a window quickly | No freeze; tearing acceptable |
| 4 | Video | Play 1080p60 full screen 5 min | Smooth; no panic; rate stays 144 |
| 5 | Brightness | Move slider 0→100, keys | Panel changes; log lines |
| 6 | Resolution | Switch to 1920x1080 60 Hz and back | Reattaches; returns to direct |
| 7 | External HDMI at boot | Plug HDMI, reboot | External works; internal suppressed (known) |
| 8 | HDMI hotplug after boot | Boot internal, plug HDMI | External appears; internal may stop (known) |
| 9 | Unplug HDMI | With `nvfbforce=1`, unplug | Internal fake head may return; check log |
| 10 | `-primeoff` | Add, reboot | No PrimeBridge; external/firmware path only |
| 11 | `primecarve=0` | Add, reboot | Staging mode, no direct |
| 12 | Sleep/wake | Sleep 1 min, wake | Panel recovers; log; no panic |
| 13 | Lid close/open | Close 30 s, open | Panel recovers or documented failure |
| 14 | USB-C monitor | Plug USB-C DP | No video; expected (iGPU path) |

## Multi-display matrix (future)

Only run after `nvfbforce=2` and the internal-framebuffer selection are
implemented. See [`MULTI-DISPLAY.md`](MULTI-DISPLAY.md).

| # | Scenario | Expected |
|---|---|---|
| 1 | HDMI connected at boot, `nvfbforce=2` | Two displays, extended desktop |
| 2 | Drag window internal→external | Window moves, both stay alive |
| 3 | Different modes | Internal 1080p144, external native; both stable |
| 4 | External mode change | Internal redirect unaffected |
| 5 | HDMI hotplug | External appears/disappears; internal keeps running |
| 6 | Unplug during video | No panic; internal recovers |
| 7 | Sleep/wake with both | Both recover, or documented failure |
| 8 | Boot with HDMI, then close lid | Documented behavior |

## Collecting a report

Run these after the desktop has been still and bright for about a minute:

```bash
./scripts/doctor.sh > /tmp/doctor.txt 2>&1

{
  echo "== system =="
  date
  sw_vers
  uname -a
  sysctl -n machdep.cpu.brand_string hw.model
  echo "== boot-args =="
  nvram boot-args
  echo "== loaded =="
  kmutil showloaded | grep -E 'nullmoth|PrimeBridge'
  echo "== PrimeBridge =="
  ioreg -rc PrimeBridge -d1 -l
  echo "== NVRM =="
  ioreg -rc NVRM -d1 -l
  echo "== NVRMDisplay =="
  ioreg -rc NVRMDisplay -d1 -l
  echo "== NVRMFB =="
  ioreg -rc NVRMNVDAFramebuffer -d1 -l
  echo "== displays =="
  system_profiler SPDisplaysDataType
  echo "== log =="
  tail -100 /var/log/PrimeBridge.log
} > /tmp/primebridge-report.txt 2>&1
```

Attach both files to the issue. Redact serial numbers if you care; they are not
needed for diagnosis.

Useful one-liners:

```bash
# Direct-mode evidence
grep -E 'NVAccel now writes|rate-hint' /var/log/PrimeBridge.log | tail -20

# PAT state
grep -E 'PA6 (WC|not WC)' /var/log/PrimeBridge.log | tail -5

# Brightness evidence
grep 'brightness:' /var/log/PrimeBridge.log | tail -10

# Geometry
ioreg -rc PrimeBridge -d1 -l | grep -E 'GOP|NVFB'

# Which framebuffers exist
ioreg -rc NVRMNVDAFramebuffer -d1 -l | grep -E 'IOFBDependentIndex|built-in'
```

## Interpreting the log

A healthy boot contains, in order:

```
PrimeBridge 0.4.9 starting (log=1)
FB 1920x1080 bpp 32 stride 7680 B ...
RegisterLayout ... HawkPoint ...
found NVRMNVDAFramebuffer 1920x1080 pitch 7680 ...
NVRMNVDAFramebuffer fKva found at +0x360 ...
redirected NVRMNVDAFramebuffer scanout kva to cached staging ...
...
igpu writes: ns per row: ... fast
NVAccel now writes its frames straight into the panel's buffer
rate-hint: 144 Hz, work avg 0 us ... panel 143.81 Hz, direct
```

Failure signatures:

| Log text | Meaning |
|---|---|
| `firmware framebuffer not found or invalid` | GOP missing or not 32 bpp |
| `boot-waiting-nvfb` (registry) | No NVRMFB head/framebuffer |
| `fKva found` absent | Layout change; no redirect |
| `PA6 not WC` | Fix PAT enabled; staging only |
| `geometry mismatch` | Mode/pitch differs from GOP; no direct |
| `scanout geometry changed` repeatedly | Mode change or wrong framebuffer selected |
| `no NVKMS backlight` absent | Patch/backlight path not active |
| `panic` / `timeout` / `fault` | Stop and collect a full report |

## Regression checks after a NullMoth update

1. Rebuild or install the matching patched NVRMFB.
2. Reboot.
3. Run the 0.4.9 pass criteria above.
4. Compare `NVFBKvaOffset`, GOP geometry, and the `rate-hint` line with the
   previous good run.
5. If `NVFBKvaOffset` changed, confirm `NVFBOffsetsVerified = Yes`; the scan is
   dynamic, so a new offset is fine as long as it is verified.
6. If `NVFBOffsetsVerified = No`, stop. Update PrimeBridge before shipping.

## Safety

- Keep a known-good EFI on a USB stick.
- Keep the stock 3.4.1 NVRMFB backup.
- Do not test sleep/lid/hotplug unattended; a black panel may need a forced
  reboot.
- Do not change EFI, boot-args, or `/Library/Extensions` on a machine you cannot
  recover.
- Record every change and the exact boot-args used for each run.
