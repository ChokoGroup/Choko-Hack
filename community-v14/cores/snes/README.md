# CHA SNES core builder

Build the tested Snes9x 2005 adaptation for a Capcom Home Arcade (CHA).
This repository provides original adapter code, a pinned build recipe and
instructions. It does not contain an emulator binary, game ROMs, game media,
firmware dumps, Capcom software or a CHA system image.

Version: **0.1.0 source preview**.

## What it changes

- Outputs 44,100 Hz audio through the existing Snes9x mixer.
- Supplies packed RGB565 video at a constant 256x224 resolution.
- Fits 512-wide SNES frames into that output, averaging adjacent pixels.
- Fits overscan/interlaced frame heights into 224 rows.
- Keeps duplicate-frame geometry constant.
- Adds an ARM glibc ABI shim for older target systems.

The fixed output avoids a frontend buffer overflow when games such as Donkey
Kong Country change resolution. The adapter does not alter Capcom executable
instructions. It reduces high-resolution detail; it does not add native
high-resolution rendering to the Capcom frontend.

## Start here

1. Read [licensing and distribution scope](LICENSING.md).
2. Follow [the on-device or Linux/Windows build instructions](BUILDING.md).
3. Follow [installation and core-selection instructions](INSTALLING.md).
4. Review [tested behaviour and limitations](VALIDATION.md).

Both build routes download the same pinned upstream source and public
Debian build inputs. The cross-build works on a Linux PC or in WSL2.
The on-device route uses Choko’s pinned Debian armhf compiler and glibc.

The build creates a private local core. Building successfully is not a
clearance to redistribute that binary or a combined emulator/frontend.
Source-only packaging reduces what this project redistributes; it does not
settle all questions about upstream mixed licences or proprietary linking.

## Public packaging

    python3 tests/run.py
    python3 package_source.py

The source packager uses a fixed allowlist. It omits downloaded dependencies,
generated cores, private ROMs and everything in build/ and dist/. Do not
replace this with an unrestricted archive of your working directory.

The MIT licence here covers only this project's original files. Snes9x and
its inherited components retain their own terms.
