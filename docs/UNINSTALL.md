# Uninstall

There are three levels of removal. Pick the smallest one that solves your
problem; every extra step is another chance to break boot.

| Level | What it does | Reboot? |
|---|---|---|
| Disable PrimeBridge | `-primeoff` boot-arg; leaves the kexts in place | Yes |
| Restore stock NVRMFB | Puts the stock NullMoth framebuffer back; PrimeBridge can still see a real external framebuffer, so add `-primeoff` or use `--efi` | Yes |
| Full removal | Stock NVRMFB + PrimeBridge removed/disabled in OpenCore + boot-args cleaned | Yes |

> [!IMPORTANT]
> Do not use the repo-root `NVRMFB-orig.kext` (2.6.6) as the rollback for
> NullMoth 3.4.1. It is the wrong version. The stock 3.4.1 rollback is in
> `backups/nvrmfb/NVRMFB-3.4.1-stock.kext`, with md5
> `17905093ff181fadc0717bc761f0386d`.

## Level 1 — disable PrimeBridge only

Add `-primeoff` to `boot-args` and reboot. PrimeBridge's `probe()` returns
`nullptr`, so it never starts. NullMoth and the patched NVRMFB still load; the
forced display may still exist, but nothing redirects it.

This is the fastest way to tell whether a problem is in PrimeBridge or in the
rest of the stack.

Remove `-primeoff` to re-enable it.

## Level 2 — restore the stock NVRMFB

Use the script:

```bash
sudo ./scripts/uninstall.sh
```

It looks for the newest **stock** backup under `backups/nvrmfb/`, verifies that
its version matches the loaded NVRM, then calls the installer with
`--allow-stock`. If there is no stock backup, pass one explicitly:

```bash
sudo ./scripts/uninstall.sh --restore /path/to/NVRMFB-orig.kext
```

The backed-up stock 3.4.1 build (`backups/nvrmfb/NVRMFB-3.4.1-stock.kext`):

```
version 3.4.1
md5     17905093ff181fadc0717bc761f0386d
```

Do a dry run first:

```bash
./scripts/uninstall.sh --dry-run
```

Then reboot and verify:

```bash
kmutil showloaded | grep NVRMFB
# expect com.nullmoth.NVRMFB (3.4.1), no nvfbforce marker
```

PrimeBridge can stay installed, but it is **not** guaranteed to stay idle: with a
real external monitor, `findNvidiaFramebuffer()` can select the external
framebuffer and redirect it to the internal GOP. Add `-primeoff`, unplug the
external monitor, or use `--efi` so PrimeBridge is disabled at boot.

## Level 3 — full removal

### 3a. Disable PrimeBridge in OpenCore

The script can do this while the EFI is mounted:

```bash
sudo ./scripts/uninstall.sh --efi --restore /path/to/NVRMFB-orig.kext
```

It will:

1. Back up `EFI/OC/config.plist` to `backups/efi/config.plist.<timestamp>`.
2. Set the `PrimeBridge.kext` entry in `Kernel > Add` to `Enabled=false`
   (it does not delete the entry).
3. Move `EFI/OC/Kexts/PrimeBridge.kext` to
   `backups/efi/PrimeBridge-kext-<timestamp>/`.
4. Restore the stock NVRMFB and rebuild the auxiliary kernel collection.

Mount the EFI first if needed:

```bash
diskutil mount disk0s2
```

Use `--dry-run` to inspect the plan.

### 3b. Manual OpenCore removal

If you prefer to edit `config.plist` yourself:

1. Back up `config.plist`.
2. Remove or disable the `PrimeBridge.kext` entry in `Kernel > Add`.
3. Delete `EFI/OC/Kexts/PrimeBridge.kext`.
4. Restore the stock NVRMFB (Level 2).
5. Optionally remove `nvfbforce=1 nvcursor=0 primehz=144 -nvrmnoflip` from
   `boot-args`. They are harmless with the stock NVRMFB; leave `nvfb=1
   nvaccel=1` if NullMoth still needs them.
6. Rebuild the auxiliary kernel collection:

   ```bash
   sudo kmutil create -n aux --allow-missing-kdk \
     -B /System/Library/KernelCollections/BootKernelExtensions.kc \
     -S /System/Library/KernelCollections/SystemKernelExtensions.kc \
     -A /Library/KernelCollections/AuxiliaryKernelExtensions.kc \
     -r /Library/Extensions
   ```

7. Reboot.

### 3c. Verify the removal

```bash
kmutil showloaded | grep -E 'nullmoth|PrimeBridge'
# PrimeBridge should be absent; NVRM/NVRMFB/NVAccel/NVRMAGDC should remain.
ioreg -rc PrimeBridge -d1
# no output
```

If the internal panel no longer shows macOS, that is expected: without
PrimeBridge the internal panel is back to the firmware/AMD-only path. Use the
NVIDIA HDMI output for macOS, or restore the PrimeBridge configuration.

## If you have no stock 3.4.1 kext

Do **not** install a 2.6.6, 2.7.2, 2.9, 3.0, or 3.1 NVRMFB with NullMoth 3.4.1.
Instead, rebuild the stock 3.4.1 NVRMFB from NullMoth's `v3.4.1` tag (without the
`nvfbforce` patch) following [`BUILDING.md`](BUILDING.md). The result should be
version 3.4.1 and should not contain the `nvfbforce` string.

If you still have the packaged release folder, its `NVRMFB-orig.kext` is the
correct stock build.

## Recovery if the machine will not boot

1. Boot from your USB stick / known-good EFI.
2. Mount the internal EFI and restore `config.plist` from
   `backups/efi/config.plist.<timestamp>`.
3. Mount the Data volume and restore the stock NVRMFB into
   `/Library/Extensions/NVRMFB.kext`.
4. Rebuild the auxiliary kernel collection with `kmutil create` (command above).
5. Reboot.

If you cannot rebuild the collection from the recovery environment, boot with the
stock NVRMFB removed and let macOS rebuild it, or use the release folder's
`install-nvrmfb.sh` from a working install.

## What the uninstall script does not do

- It does not delete your backups.
- It does not remove `nvfbforce` from boot-args.
- It does not delete the `Kernel > Add` entry; it disables it.
- It does not reboot.
- It does not touch `/System` or SIP.
