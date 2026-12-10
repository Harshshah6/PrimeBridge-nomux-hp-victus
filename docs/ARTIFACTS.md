# Artifacts

There are several `NVRMFB` builds in and around this project. They are not
interchangeable. This page is the authoritative index.

## Current artifacts

| File | Version | Binary md5 | Patched (`nvfbforce`) | Use |
|---|---|---|---|---|
| `NVRMFB-3.4.1.kext` | 3.4.1 | `6c0500335c561bb4025852069726a378` | yes | **Current patched build.** Default source for `scripts/install-nvrmfb.sh`. |
| `backups/nvrmfb/NVRMFB-3.4.1-stock.kext` | 3.4.1 stock | `17905093ff181fadc0717bc761f0386d` | no | **Correct stock 3.4.1 rollback.** Backed up from NullMoth 3.4.1 `/Library/Extensions/NVRMFB.kext`. |
| `PrimeBridge-source/build/PrimeBridge.kext` | 0.4.9 | `4adf5843c4383554a0a78200a5195d94` | n/a | Built driver, copied into `EFI/OC/Kexts/`. |
| `NVRMFB-3.1.kext` | 3.1 | `68f020750536144fb8b79c11300927e5` | yes | Historical patched 3.1 build. Not for NullMoth 3.4.1. |
| Release `NVRMFB-orig.kext` (0.4.9) | 3.1 stock | `a0bb2bdc417ecce51284446f86123d92` | no | Historical stock 3.1 rollback. Not for NullMoth 3.4.1. |
| `NVRMFB-3.0.kext` | 3.0 | `d4d91ab6b1c62b66902d4d8895e942c5` | yes | Historical patched 3.0 build. Not for NullMoth 3.4.1. |
| `NVRMFB-2.9.kext` | 2.9 | `1d0e46b3585b1fac99a295d9f0f7f8dd` | yes | Historical patched 2.9 build. Not for NullMoth 3.4.1. |
| `NVRMFB.kext` (repo root) | 2.7.2 | `57178f24ec267919d2d31e46252df76d` | yes | **Legacy.** Kept for history; do not install with 3.4.1. |
| `NVRMFB-2.7.2-stock.kext` | 2.7.2 | `0f28e2d9f5266dea1d3772d3ee691408` | no | Stock 2.7.2 reference only. |
| `NVRMFB-orig.kext` (repo root) | 2.6.6 | `9e572e35f6734e5f2b5b2d8faac04cc4` | no | **Wrong version for a 3.4.1 rollback.** Kept for history. |

Kext directories are gitignored. The hashes above are for the executable inside
`Contents/MacOS/NVRMFB` or `Contents/MacOS/PrimeBridge`, not for the bundle
directory.

## How the hashes were taken

```bash
md5 -q NVRMFB-3.4.1.kext/Contents/MacOS/NVRMFB
plutil -extract CFBundleVersion raw -o - NVRMFB-3.4.1.kext/Contents/Info.plist
strings NVRMFB-3.4.1.kext/Contents/MacOS/NVRMFB | grep -c nvfbforce
```

`scripts/verify-release.sh` performs the same checks and also rejects a
floating-point instruction in the PrimeBridge kernel binary.

## Why there are two 3.4.1 builds

NullMoth 3.4.1 ships a stock NVRMFB. This project needs the `nvfbforce` change in
`NVRMFB-patch/nvfbforce-2.9.patch` to create a head when no monitor is plugged
into the NVIDIA GPU. The patched build is therefore a modified copy of the
stock 3.4.1 binary:

- `NVRMFB-3.4.1.kext` — patched build for install.
- `backups/nvrmfb/NVRMFB-3.4.1-stock.kext` — the stock 3.4.1 binary from
  `/Library/Extensions` before patching; used by the uninstaller.
- Repo-root `NVRMFB-orig.kext` — a much older 2.6.6 backup. It is not a valid
  rollback from 3.4.1 and the scripts refuse it.

## Release package layout

A packaged release (`scripts/package.sh`) contains:

```
PrimeBridge-0.4.9/
├── PrimeBridge.kext          # 0.4.9, built from PrimeBridge-source/
├── NVRMFB.kext               # patched 3.4.1
├── NVRMFB-orig.kext          # stock 3.4.1 rollback
├── install-nvrmfb.sh         # compatibility wrapper
├── scripts/                  # install, uninstall, doctor, lib
├── docs/                     # this documentation
├── MD5SUMS.txt
├── README.md
├── CHANGELOG.md
├── LICENSE
├── NullMoth-LICENSE
└── NullMoth-NOTICE
```

The zip is created under `release/` and is gitignored. The historical
`PrimeBridge-0.4.9.zip` in the repository root is also gitignored.

## Historical artifact hashes

An early unsigned NVRMFB 3.1 build was 415160 bytes, md5
`4daf8200b60211f47588afcfb82adf16`. The unsigned NVRMFB 3.4.1 build was 420504
bytes, md5 `25d660d49850fb738493094227126199`. Ad-hoc signing changes the size
and hash; only the signed packaged values in the first table are authoritative.

## Rules

1. Match the NVRMFB version to the running NullMoth NVRM version.
2. Use `NVRMFB-3.4.1.kext` for a normal install on NullMoth 3.4.1.
3. Use `backups/nvrmfb/NVRMFB-3.4.1-stock.kext` (or the matching release `NVRMFB-orig.kext`) for rollback.
4. Never install the repo-root 2.6.6, 2.7.2, 2.9, 3.0, or 3.1 NVRMFB with NullMoth 3.4.1.
5. Verify an artifact before using it:
   ```bash
   ./scripts/verify-release.sh \
     --primebridge PrimeBridge-source/build/PrimeBridge.kext \
     --nvrmfb NVRMFB-3.4.1.kext \
     --stock backups/nvrmfb/NVRMFB-3.4.1-stock.kext
   ```
