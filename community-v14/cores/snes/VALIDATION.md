# Behaviour and validation

## Compatibility changes

The native frontend was observed copying pitch times height into an image
buffer sized from the initial geometry. Padding in SNES rows and later
resolution changes could therefore overrun it.

The adapter emits packed 256x224 RGB565 for every callback. It averages
paired pixels from 512-wide images, scales differing frame heights and
keeps duplicate-frame dimensions stable. Normal 256x224 images are passed
through when already packed.

Audio is mixed directly at 44,100 Hz by the existing core. No separate
runtime resampling service, background process or Capcom instruction patch
is introduced by this package.

## Checks performed on the original working adaptation

- Eleven supplied games passed 600-frame ARM VM load/video/audio/state checks.
- Donkey Kong Country passed 7,200 scripted emulated frames.
- A guarded native frontend reproduced the original overflow and ran
  beyond 1,900 frames after the constant-output fix.
- The device owner confirmed the corrected Donkey Kong Country works on
  actual CHA hardware and reported successful tests of other games.

The public-library recipe was also built from clean, pinned GitHub and
Debian downloads. It passed the same eleven 600-frame load/video/audio/state
checks and the 7,200-frame DKC probe. Its exact output hash and ABI checks
are recorded in RELEASE-VALIDATION.json. It has not received a separate
hardware playtest; hardware confirmation above refers to the earlier
working adaptation, not a claim of byte-identical builds.

The on-device recipe also built successfully with the native Debian ARM
compiler running in a VM. Its output passed 11 launch/video/audio/state
checks, 7,200 scripted DKC frames and a DKC launch through the existing
per-game router. The build menu and a playtest of this new output on a
physical CHA are pending.

## Limits

- Headless ARM emulation is not a hardware frame-rate benchmark.
- A short boot test is not a full-game compatibility test.
- Enhancement-chip games can need substantially more CPU time.
- High-resolution text loses detail when reduced to 256 pixels.
- Long-term save behaviour, multiplayer, PAL timing and every controller
  binding have not been exhaustively validated.
- This source package provides no ROMs, media or catalogue database. The
  integrated Choko v14 path handles raw SNES catalogues and internal import.

## Developer checks

    python3 tests/run.py

The source checks compile a host-side adapter test exercising pixel
averaging, padded rows, high-resolution/interlaced frames, duplicate frames
and invalid geometry. They also verify the source-only ZIP allowlist.
