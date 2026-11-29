# Build instructions

## Build on the CHA

On a Choko v14 build with SNES support, enable Wi-Fi and open **Helper → Tools → Manage cores → Build SNES core**. Confirm to download about 44 MiB, verify the pinned Snes9x archive and Debian armhf packages, and run one compiler job in temporary memory. Keep the CHA powered until it returns to the menu.

The Helper adds a locally built `snes9x2005-cha-a79dfe9-<hash>.so` to the shared core library. Configure the core on a dedicated SNES list or on individual games. The builder does not change the arcade default or edit lists. Look in `/.choko/patches/.build-info/` for the build log, manifest, ELF report and licence notices. A failed build keeps its logs in a separate folder there.

The ARM builder uses the Debian 2.28 native headers and libraries from the shared CPS-3 toolchain. The PC cross-build below uses Debian’s 2.28 cross package. Neither route requires CHA or Capcom files to compile.

## Requirements

Use Linux, a Linux VM, or WSL2 on Windows. The tested build host is Ubuntu
24.04 with the GNU ARM hard-float cross compiler.

On Ubuntu/Debian:

    sudo apt update
    sudo apt install python3 make gcc gcc-arm-linux-gnueabihf binutils-arm-linux-gnueabihf dpkg-dev

Extract this source package into a writable directory. Do not run the
builder as root.

## Build

    python3 tests/run.py
    python3 build.py

The builder:

1. Downloads Snes9x 2005 revision
   a79dfe9047e7fec58808aefe48ad2bf499c7af11 from its official GitHub repository.
2. Downloads Debian's libc6-armhf-cross 2.28-7cross1 package.
3. Checks both files against pinned SHA256 values before extraction.
4. Applies the original adapter and 44,100 Hz audio setting locally.
5. Compiles for ARMv7 Cortex-A7, NEON-VFPv4 and hard-float ABI.
6. Links against the publicly downloaded target libraries.
7. Rejects a binary requiring glibc symbols newer than 2.28.

Outputs:

    dist/snes9x2005-cha.so
    dist/BUILD-MANIFEST.json
    dist/UPSTREAM-COPYRIGHT.txt
    dist/ADAPTER-LICENSE.txt

Keep the generated copyright notices with your local core. The complete
downloaded/modified source remains in build/source. Compiler diagnostics are
in build/compile.log. SHA256, compiler identity and target dependencies are
recorded in BUILD-MANIFEST.json.

The build preserves useful source and refuses to modify an existing source
directory again. For another build choose a fresh work directory:

    python3 build.py --work-dir build-second --output-dir dist-second --jobs 2

Archive bytes and recipe are pinned. Identical binary bytes across different
compiler versions are not promised.

## Windows

Install WSL2 and an Ubuntu distribution using Microsoft's normal setup.
Inside the Ubuntu terminal, install the prerequisites above, change to the
extracted source folder and run the same commands. The Windows Python
installation alone cannot produce this Linux ARM shared library.

For example, a Windows Downloads folder is normally visible in WSL under:

    cd /mnt/c/Users/YOUR_NAME/Downloads/cha-snes9x2005-builder
    python3 build.py

Copy the resulting core using File Explorer or from the WSL folder. This
builder does not mount or write to a CHA or USB drive automatically.

## Troubleshooting

- Download checksum mismatch: stop; do not disable hash checks. Check the
  cached download and upstream archive before choosing a new pinned value.
- Missing compiler or dpkg-deb: install the listed prerequisites.
- Source already exists: select a fresh --work-dir.
- Unsupported ARM or glibc result: do not install that binary. Keep
  compile.log and the manifest for investigation.
- To work offline, prepopulate WORK_DIR/cache/source.tar.gz and glibc.deb
  with the exact verified downloads. Their hashes are still checked.

This recipe does not require Docker, a copied CHA sysroot, or the Capcom
executable. It downloads old libraries as build inputs, not as an operating
system to install or expose to a network.
