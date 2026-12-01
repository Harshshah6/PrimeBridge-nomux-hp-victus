# Release

This page is the checklist for publishing PrimeBridge. Nothing here commits,
pushes, tags, or uploads automatically; those are explicit maintainer actions.

## Versioning

- `MAJOR.MINOR.PATCH`.
- `PrimeBridge-source/src/version.h` is the source of truth.
- `PrimeBridge-source/Info.plist` must have the same `CFBundleVersion` and
  `CFBundleShortVersionString`.
- `CHANGELOG.md` gets a dated section for the release.
- The NVRMFB version tracks NullMoth (for example `3.1`), not PrimeBridge.
- A release must state the exact NullMoth version it targets and whether it is
  the patched or stock NVRMFB.

## Pre-release checklist

- [ ] Working tree reviewed; no unintended changes.
- [ ] `PrimeBridge-source/src/version.h` bumped.
- [ ] `PrimeBridge-source/Info.plist` bumped to match.
- [ ] `CHANGELOG.md` updated with the date and user-visible changes.
- [ ] Documentation links resolve; no references to the old 0.4.8/2.6.x state
      except in historical notes.
- [ ] `docs/ARTIFACTS.md` hashes match the new binaries.
- [ ] `docs/MULTI-DISPLAY.md` status matches reality (implemented or planned).
- [ ] `./scripts/doctor.sh` passes on the test machine.
- [ ] A clean reboot reproduces `PrimeMode = direct-kva` and 144 Hz.
- [ ] Brightness works after the reboot.
- [ ] `./scripts/build.sh --clean` succeeds with no warnings.
- [ ] `./scripts/verify-release.sh --stock ...` passes with no failures.
- [ ] `./scripts/package.sh --stock-kext ...` produces the zip.
- [ ] The zip is unpacked and inspected: kext versions, bundle IDs, scripts
      executable, docs present, `MD5SUMS.txt` correct.
- [ ] The patched NVRMFB is installed from the zip in a test run.
- [ ] The stock rollback is installed from the zip in a test run.
- [ ] Recovery instructions have been read end to end.

## Build and verify

```bash
cd /Users/username/Downloads/PrimeBridge

./scripts/build.sh --clean

./scripts/verify-release.sh \
  --primebridge PrimeBridge-source/build/PrimeBridge.kext \
  --nvrmfb NVRMFB-3.1.kext \
  --stock /Users/username/Downloads/PrimeBridge-release/PrimeBridge-0.4.9/NVRMFB-orig.kext \
  --patch NVRMFB-patch/nvfbforce-2.9.patch
```

If you have a NullMoth checkout, also verify that the patch applies:

```bash
./scripts/verify-release.sh \
  --primebridge PrimeBridge-source/build/PrimeBridge.kext \
  --nvrmfb NVRMFB-3.1.kext \
  --stock /path/to/NVRMFB-orig.kext \
  --source /tmp/nm-latest
```

`verify-release.sh` exits `0` for clean, `1` for warnings (usually a rebuilt hash
that differs from the recorded one), and `2` for failures.

## Package

```bash
./scripts/package.sh \
  --stock-kext /Users/username/Downloads/PrimeBridge-release/PrimeBridge-0.4.9/NVRMFB-orig.kext
```

Output:

```
release/PrimeBridge-<version>/
release/PrimeBridge-<version>.zip
```

The script:

- requires the patched NVRMFB to be 3.1 and contain `nvfbforce`;
- requires the stock rollback to be the same version and contain no `nvfbforce`;
- refuses the repo-root 2.6.6 `NVRMFB-orig.kext` as a 3.1 rollback;
- builds PrimeBridge unless `--no-build` is given;
- stages the kexts, scripts, docs, licenses, README, and changelog;
- writes `MD5SUMS.txt`;
- creates a zip with `ditto -c -k --sequesterRsrc --keepParent`.

Inspect before publishing:

```bash
unzip -l release/PrimeBridge-0.4.9.zip
shasum -a 256 release/PrimeBridge-0.4.9.zip
md5 release/PrimeBridge-0.4.9.zip
```

## Test the packaged artifacts

Do this on a machine you can recover, with an HDMI monitor and a USB EFI
available.

1. Unpack the zip into a scratch directory.
2. Compare `MD5SUMS.txt` with `md5 -q`.
3. Install from the unpacked `scripts/install-nvrmfb.sh`.
4. Reboot.
5. Run `./scripts/doctor.sh` from the unpacked directory.
6. Confirm `PrimeMode = direct-kva`, 144 Hz, brightness, and the display name.
7. Restore the stock NVRMFB with the unpacked `scripts/uninstall.sh`.
8. Reboot; confirm the stock NVRMFB loads.

## Release notes template

```markdown
## PrimeBridge 0.4.9

Target: NullMoth 3.1, patched NVRMFB 3.1.
Tested on: HP Victus 15-fb3xxx (Ryzen 7 7445HS, Radeon 740M, RTX 4050 Laptop,
1920x1080 144 Hz), macOS 26.7.3.

### What works
- Internal panel at 144 Hz with direct scanout.
- Brightness slider and keys.
- NullMoth 3.1 NVRM/NVRMFB/NVAccel/NVRMAGDC.

### Known limits
- No simultaneous internal + external extended desktop yet.
- USB-C video is not supported on this machine (iGPU-wired).
- Sleep/wake, lid, and hotplug are not validated.
- Tearing is possible; no HDR/10-bit/VRR/hardware cursor.

### Install
See docs/INSTALL.md. Back up the EFI and the current NVRMFB first.

### Checksums
<md5>  PrimeBridge-0.4.9.zip
<sha256>  PrimeBridge-0.4.9.zip
```

## Publishing

Only after explicit maintainer approval:

```bash
git status
git diff
# commit the source/docs, not the kexts or the zip
git tag -a v0.4.9 -m "PrimeBridge 0.4.9"
git push origin main --tags
gh release create v0.4.9 \
  release/PrimeBridge-0.4.9.zip \
  --title "PrimeBridge 0.4.9" \
  --notes-file release-notes-0.4.9.md
```

Kext directories and `release/` are gitignored. Do not commit binaries. Attach
the zip to the GitHub release instead.

## After publishing

- Update `docs/ROADMAP.md` with what shipped and what slipped.
- Open issues for the known limits that are actionable.
- Keep the previous release's stock NVRMFB available for rollback.
- Record the release hash in `docs/ARTIFACTS.md`.
- Verify the release page's install instructions match `docs/INSTALL.md`.

## If a release is bad

1. Do not delete the release; mark it as broken in the notes.
2. Publish a fixed patch release.
3. Tell users how to roll back:
   - restore the stock NVRMFB,
   - remove or disable PrimeBridge in OpenCore,
   - use `-primeoff`,
   - boot from the previous EFI.
4. Add the failure to `docs/TESTING.md` so it is covered next time.
