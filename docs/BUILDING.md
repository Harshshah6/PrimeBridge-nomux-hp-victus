# Building

There are two independent build products:

1. **PrimeBridge.kext** — the bridge driver. Built from `PrimeBridge-source/`
   with the Command Line Tools.
2. **NVRMFB.kext** — NullMoth's framebuffer with the `nvfbforce` patch. Built
   from NullMoth 3.1 plus NVIDIA's open-gpu-kernel-modules 620.70.06.

You only need to rebuild PrimeBridge when its source changes. You need to rebuild
NVRMFB when NullMoth changes or when you modify the patch.

## Prerequisites

- macOS with the Command Line Tools:
  ```bash
  xcode-select --install
  xcode-select -p
  ```
- A Command Line Tools SDK. The build uses
  `/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk` by default. List
  what you have:
  ```bash
  ls /Library/Developer/CommandLineTools/SDKs/
  ```
- `git`, `python3`, `patch`, `plutil`, `codesign`, and `md5` (all ship with
  macOS or the CLT).
- For NVRMFB: a NullMoth checkout and the NVIDIA OGKM source cache described
  below. The build is large and needs several GB of free space.

## Build PrimeBridge

From the repository root:

```bash
./scripts/build.sh
```

The script:

- reads the version from `PrimeBridge-source/src/version.h`;
- builds with the CLT SDK, no Xcode project;
- checks that `Info.plist` and `version.h` agree;
- checks the bundle identifier `com.myvo.PrimeBridge`;
- rejects floating-point instructions (`cvtsi2sd`, `divsd`) in kernel code;
- prints the output path and md5.

Output:

```
PrimeBridge-source/build/PrimeBridge.kext
```

Useful options:

```bash
./scripts/build.sh --clean
./scripts/build.sh --sdk /Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk
./scripts/build.sh --verbose
```

You can also run the underlying build directly:

```bash
cd PrimeBridge-source
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk sh ./build.sh
```

`build.sh` compiles `BootFramebuffer.cpp`, `kmod_info.c`, and `PrimeBridge.cpp`
with `-mkernel -fapple-kext`, links the kext, copies `Info.plist` into the bundle,
and ad-hoc signs it. It does **not** inject the version; `Info.plist` is
maintained by hand and must match `version.h`.

### Versioning

`PrimeBridge-source/src/version.h` is the single source of truth:

```c
#define PRIMEBRIDGE_VERSION "0.4.9"
```

`Info.plist` carries the same value in `CFBundleVersion` and
`CFBundleShortVersionString`. `scripts/build.sh` refuses to finish if they
disagree. When you bump the version, update both files and `CHANGELOG.md`.

## Build NVRMFB 3.1 with `nvfbforce`

This reproduces the patched 3.1 kext. The steps below are the maintained
recipe.

### 1. Get the NullMoth 3.1 source and apply the patch

```bash
cd /tmp
rm -rf nm-latest
git clone --filter=blob:none --no-checkout \
  https://github.com/nullmoth/nvidia-macos-driver.git nm-latest
cd nm-latest
git checkout v3.1
git apply /Users/username/Downloads/PrimeBridge/NVRMFB-patch/nvfbforce-2.9.patch
git status --short
```

Expect one modified file:

```
M kexts/NVRMFB/fb/nvrm-fb.cpp
```

The patch adds:

- `nvfbforce=1` handling: force one empty HDMI connector with the
  "PrimeBridge" 1920x1080@144 EDID when no real display exists;
- internal marking for the forced EDID;
- a fallback that lets NVRMFB ask PrimeBridge to drive the iGPU backlight.

If `git apply` fails, the NullMoth source has moved. Do not force it. Compare
`kexts/NVRMFB/fb/nvrm-fb.cpp` with the patch context and port the change
deliberately.

### 2. Prepare the OGKM 620.70.06 tree

NVRMFB still builds against NVIDIA's `open-gpu-kernel-modules` **620.70.06**.
NullMoth's `build/fb_build.sh` expects a tree with all seven NullMoth patches
applied, in file-name order, with no fuzz:

```
610-backlight-register-log.patch
610-display-completion.patch
610-fsp-timer-double-destroy.patch
610-setmode-reason.patch
615-viewport-scaling.patch
620-color-range.patch
620-yuv420-hw.patch
```

The cache used by this project is:

```
~/Library/Caches/PrimeBridge/ogkm-620.70.06
```

Do **not** use `ogkm-620.70.06-nm3.1.tmp`; it has only three of the seven
patches and fails with `nvkms-kapi.h has no colorRange/colorFormat`.

```bash
rm -rf /tmp/ogkm31
cp -R "$HOME/Library/Caches/PrimeBridge/ogkm-620.70.06" /tmp/ogkm31
rm -rf /tmp/ogkm31/.git
: > /tmp/ogkm31/.nm-patches
cd /tmp/ogkm31
for f in /tmp/nm-latest/kexts/NVRM/patches/*.patch; do
  ok=0
  for root in "" "src/nvidia-modeset"; do
    if ( cd "/tmp/ogkm31/$root" \
         && patch -p1 --fuzz=0 --dry-run < "$f" >/dev/null 2>&1 \
         && patch -p1 --fuzz=0 --no-backup-if-mismatch < "$f" >/dev/null ); then
      ok=1; break
    fi
  done
  [ "$ok" = 1 ] || { echo "FAILED: $(basename "$f")"; exit 2; }
  basename "$f" >> /tmp/ogkm31/.nm-patches
done
find /tmp/ogkm31/src -name '*.orig' -delete
```

Then apply the four `NV_DARWIN` header edits that NullMoth's
`build/build_rm620.sh` performs:

```bash
python3 - /tmp/ogkm31 <<'PY'
import os, sys
t = sys.argv[1]
def edit(rel, old, new):
    p = os.path.join(t, rel); s = open(p).read()
    if new in s: return
    assert s.count(old) == 1, f"{rel}: anchor found {s.count(old)} times"
    s = s.replace(old, new)
    open(p + ".tmp", "w").write(s); os.replace(p + ".tmp", p)
edit("src/common/sdk/nvidia/inc/cpuopsys.h",
     "defined(__INTEGRITY) ) && !defined(nvmacosx)",
     "defined(__INTEGRITY) || defined(NV_DARWIN) ) && !defined(nvmacosx)")
for rel in ("src/common/inc/nvVer.h", "src/common/inc/nvUnixVersion.h"):
    edit(rel, "defined(NV_QNX) || defined(NV_INTEGRITY) || \\",
              "defined(NV_QNX) || defined(NV_INTEGRITY) || defined(NV_DARWIN) || \\")
edit("src/common/inc/nvBldVer.h",
     "#if defined(NV_LINUX) || defined(NV_BSD) || defined(NV_SUNOS)\n",
     "#if defined(NV_LINUX) || defined(NV_BSD) || defined(NV_SUNOS) || defined(NV_DARWIN)\n")
print("source edits applied")
PY
```

The `.nm-patches` file is a sanity record. A tree without the full seven-entry
record must not be used.

### 3. Build NVRMFB

```bash
rm -rf /tmp/nmbuild31 && mkdir -p /tmp/nmbuild31
cd /tmp/nm-latest
OGKM=/tmp/ogkm31 bash build/fb_build.sh kexts /tmp/nmbuild31
```

A good build prints something like:

```
nvrmfb warnings 0 (ceiling 0)
nvrmfb-link warnings 0 (ceiling 0)
NVRMFB <md5> 415160 B, warnings 0
```

Warnings are not acceptable for a release. Investigate them before packaging.

### 4. Package, stamp, and sign

Use the stock NVRMFB `Info.plist` from the NullMoth tree, stamp the version, and
ad-hoc sign the bundle:

```bash
cd /Users/username/Downloads/PrimeBridge
rm -rf NVRMFB-3.1.kext && mkdir -p NVRMFB-3.1.kext/Contents/MacOS
cp /tmp/nmbuild31/NVRMFB.kext/Contents/MacOS/NVRMFB \
   NVRMFB-3.1.kext/Contents/MacOS/NVRMFB
cp /tmp/nm-latest/kexts/NVRMFB/fb/Info.plist \
   NVRMFB-3.1.kext/Contents/Info.plist
plutil -replace CFBundleVersion -string 3.1 NVRMFB-3.1.kext/Contents/Info.plist
plutil -replace CFBundleShortVersionString -string 3.1 NVRMFB-3.1.kext/Contents/Info.plist
chmod -R 755 NVRMFB-3.1.kext
codesign -f -s - NVRMFB-3.1.kext
```

Do not replace the installed kext yet. Verify first.

### 5. Verify the build

```bash
./scripts/verify-release.sh \
  --primebridge PrimeBridge-source/build/PrimeBridge.kext \
  --nvrmfb NVRMFB-3.1.kext \
  --stock /Users/username/Downloads/PrimeBridge-release/PrimeBridge-0.4.9/NVRMFB-orig.kext
```

Manual checks:

```bash
plutil -extract CFBundleVersion raw -o - NVRMFB-3.1.kext/Contents/Info.plist
strings NVRMFB-3.1.kext/Contents/MacOS/NVRMFB | grep -c nvfbforce
kextlibs -xml NVRMFB-3.1.kext 2>/dev/null | grep -c '<key>'
codesign -dv NVRMFB-3.1.kext 2>&1 | head
```

The patched 3.1 build is expected to have 507 undefined symbols, matching stock
3.1. 3.0 had 505. The signed binary is 436704 bytes, md5
`68f020750536144fb8b79c11300927e5`, sha256
`13e22694377469b515474a6c2b4124d336eadc9f1c353e975c13970cae3a3302`. A
rebuild may differ if the toolchain or source changes; record the new hash in
[`ARTIFACTS.md`](ARTIFACTS.md).

### 6. Install

```bash
sudo ./scripts/install-nvrmfb.sh --kext ./NVRMFB-3.1.kext
```

Then reboot and run `./scripts/doctor.sh`. See [`INSTALL.md`](INSTALL.md).

## Rebuilding the stock 3.1 rollback

If you do not have the release-folder stock kext, build NVRMFB from the same
NullMoth 3.1 tree **without** applying `nvfbforce-2.9.patch`, then package and
sign it the same way. Verify that `strings ... | grep -c nvfbforce` is `0`.
Install it only when rolling back.

Do not use the repo-root `NVRMFB-orig.kext` (2.6.6) for a 3.1 rollback.

## Packaging a release

```bash
./scripts/package.sh \
  --stock-kext /Users/username/Downloads/PrimeBridge-release/PrimeBridge-0.4.9/NVRMFB-orig.kext
```

See [`RELEASE.md`](RELEASE.md).

## Troubleshooting the build

| Symptom | Cause | Fix |
|---|---|---|
| `SDK not found` | CLT SDK path differs | `ls /Library/Developer/CommandLineTools/SDKs/`, pass `--sdk` |
| `Info.plist version ... does not match` | Bumped `version.h` only | Update `Info.plist` too |
| `floating-point instructions found` | `double`/float math in kernel code | Use integer math; kernel code must not use FP |
| `patch does not apply` | NullMoth source moved | Port the patch manually; do not use fuzz |
| `nvkms-kapi.h has no colorRange/colorFormat` | Incomplete OGKM tree | Recreate `/tmp/ogkm31` from the pristine cache and apply all seven patches |
| `nvrmfb warnings > 0` | Toolchain or source mismatch | Do not ship; compare against the known-good tree |

## Clean

```bash
make clean       # PrimeBridge build/dist
make distclean   # also release/ staging
```
