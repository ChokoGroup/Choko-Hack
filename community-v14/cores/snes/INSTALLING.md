# Use on a CHA

Start with a separate SNES game list on USB. Keep the factory arcade core
and original list unchanged.

## Core selection

1. Build the core locally using [BUILDING.md](BUILDING.md).
2. If you used the PC recipe, copy its resulting core into the USB pack’s `patches/` folder or import it with **Helper → Tools → Manage cores → Copy a USB core to the CHA**. Keep its generated notices and manifest.
3. In **Helper → Game list manager**, open your SNES list and choose **Choose list default core**. Select the built Snes9x core from internal storage or USB. You can also use **Choko Game List Core Manager** to assign it to individual games.

For the integrated Choko v14 build, put raw ROMs in a standard USB pack under `roms/<list name>/`. Use filenames without spaces, such as `donkey_kong_country.sfc`. The pack needs its normal `usb_exec.sh` at the top level. Choko generates a catalogue for raw ROMs when you open the list from the Helper, and uses standard `assets/games`, `assets/sounds` and metadata sidecars for media and tags. Use **Import games from USB** to copy to an internal list. A complete import to an empty list can carry over a selected SNES list default.

## ROM format and frontend requirements

This build uses full-path loading of raw .sfc/.smc ROM files. A ZIP intended
for FBNeo is not interchangeable with a raw SNES image: extract your own ROM
before use. Its filename need not match FBNeo's arcade-style catalogue.

The existing frontend/launcher must pass the full raw ROM path, accept
RGB565 at 256x224 and open 44,100 Hz stereo audio. Core routing, automatic
catalogue generation, UI assets and import support belong to Choko, not
this builder.

The older standalone trial launcher binds its own bundled core. To use the core manager, copy the ROMs from the old pack into the standard directory layout, move copies of its cards and music under `assets`, and copy `games.txt` into a catalogue named after the new list. Leave the original pack available while you test the new copy.

Mario Kart's DSP operations are implemented by this Snes9x source; this
build does not require the separate DSP1B file requested by FBNeo.

## First checks

- Start Donkey Kong Country and pass the Rareware logo into gameplay.
- Check sound, Start, Select/Coin and all six action buttons.
- Test a second game, then return to the carousel and reload.
- Check saves using your frontend's existing save/state controls.

Some Choko service menus, cheats, input shortcuts and Game Options are
core-specific. Their availability for FBA/FBNeo does not establish support
in this SNES core. No final SNES control diagram is supplied here.

To undo a test, restore the previous core selection or the backed-up SNES
core file. This package supplies no flashing or bootloader commands.
