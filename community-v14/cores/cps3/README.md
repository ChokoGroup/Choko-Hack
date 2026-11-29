# Build the CPS-3 core for the CHA

On the CHA, enable Wi-Fi and select **Helper → Tools → Manage cores → Build CPS-3 core**. The builder fetches the pinned Libretro source and approximately 45 MiB of pinned Debian 10 armhf packages, verifies every download, and compiles in temporary memory. The result is added to the internal core library for you to select per game. Build inputs are discarded at the end. The Choko installer includes the recipe and package checksums. The compiled core is generated on the user's device.

The Debian package list records paths, byte lengths and SHA-256 values from the signed [Debian Buster armhf archive index](https://archive.debian.org/debian/dists/buster/). A build that has already succeeded can be rerun safely. The core library reuses identical output and keeps distinct builds side by side.

The updated builder saves Service Mode settings in the game's NVRAM file when the core unloads. After rebuilding, assign `cps3-libretro.57f8015-nvram.so` to Third Strike in Game List Manager. Save any changes inside the game's Service Mode, return to gameplay, then quit to the carousel before restarting. Use the same list and core when checking the setting after a restart.

## Games to test

Start with Third Strike (`sfiii3`) as the baseline. Then try Red Earth (`redearth`) to cover a different CPS-3 game, and JoJo’s Bizarre Adventure: Heritage for the Future (`jojoba`) for a two-player check. The pinned core also lists Street Fighter III: New Generation (`sfiii`), 2nd Impact (`sfiii2`), and JoJo’s Venture (`jojo`).

Use matching FB Alpha 2012 CPS-3 sets. In the Game List Manager, assign the locally built core to each test game. Check launch, audio during gameplay, both players where applicable, and return to the carousel.

## Build from a Linux PC

This recipe builds Libretro's FinalBurn Alpha 2012 CPS-3 for the CHA's 32-bit ARM Cortex-A7. It uses upstream commit [`57f8015`](https://github.com/libretro/fbalpha2012_cps3/commit/57f8015c2e0cdebcf42d3add2c314bb7448f9421) with the Service Mode persistence patch. `compat.c` provides Linux library compatibility for the CHA's glibc 2.28.

On a Linux build machine with `make`, `patch`, `curl`, `gcc-arm-linux-gnueabihf`, `g++-arm-linux-gnueabihf`, and `binutils-arm-linux-gnueabihf`, run the following from the repo root. The original build used the Ubuntu 24.04 cross-compiler, GCC 13.3.0.

```sh
bash cores/cps3/build.sh "$PWD/cps3.so"
```

The script downloads and verifies the pinned source archive, applies the patch, checks the core's glibc requirement, and prints the result's checksum. You can pass a local copy of the same upstream archive as the second argument. Compiler and linker builds can produce different binary checksums.

Supply a matching CPS-3 ROM set when selecting this core. The development unit used a compatible Third Strike archive and configured frame skip, audio and save locations separately from the library. The core is an optional build step for owners and is separate from the community installer.

The pinned source archive contains the [upstream library licence](https://github.com/libretro/fbalpha2012_cps3/blob/57f8015c2e0cdebcf42d3add2c314bb7448f9421/svn-current/trunk/src/license.txt), [COPYING notice](https://github.com/libretro/fbalpha2012_cps3/blob/57f8015c2e0cdebcf42d3add2c314bb7448f9421/docs/COPYING) and component notices. The library licence includes a restriction concerning dynamic libraries. Clarify redistribution terms with the upstream rights holders before offering a compiled core for download.
