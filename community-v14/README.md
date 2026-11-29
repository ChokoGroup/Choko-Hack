# CHA Community Update v14.1.2

An update for Capcom Home Arcade based on Choko Hack v13.3.0. The CHA installer and the Windows Game List Manager ship separately.

See the [build guide](docs/RELEASE.md) for the installer and the [Windows build instructions](windows-manager/README.md) for the desktop manager.

## What's in this repository

| Feature | How to use it |
| --- | --- |
| **Live game list switching** | Open the Choko icon in the bottom-left corner of the carousel to switch between supported internal and USB lists without rebooting the CHA. **USB Delay (s)** gives slow drives time to appear and mount. Use **Helper → Eject USB drive** before unplugging a mounted stick. [Switching guide](docs/GAME-LISTS.md#switch-lists-from-the-carousel) |
| **Per-game autofire** | Open **Game Options → Autofire** to set any of the six action buttons to Off, Hold, or Toggle, with speed 1–9. Hold **Insert Coin** for about two-thirds of a second to see and change all six buttons in play. Settings save per game and per player. [Autofire and Game Options](docs/FEATURES.md#change-game-options) |
| **Per-game button remapping** | Open **Game Options → Button remapping** to change either player's action buttons. A normal shot and an autofire shot can use different physical buttons mapped to the same game input. [Remapping and resets](docs/FEATURES.md#change-game-options) |
| **Advanced game list management** | Open **Helper → Game List Manager** to edit tags and button profiles, duplicate or rename lists, merge collections, import USB games to shared internal storage, or remove entries and review unused files. **Helper → Tools** can also restore the original 16-game lineup and migrate older internal lists. [Library guide](docs/GAME-LISTS.md) |
| **Export internal game lists** | Open **Helper → Tools → Export games to USB** to back up a single list or all internal lists with their ROMs, media, tags and assigned custom cores. [Export and restore guide](docs/GAME-LISTS.md#export-internal-lists-to-usb) |
| **Advanced core management** | Open **Helper → Tools → Manage cores → Choko Core Manager** to set defaults for internal and USB lists. Open **Choko Game List Core Manager** from an individual list to assign a different core to a game. Compatible cores can be installed on the CHA or kept on USB. [Core choices and installation](docs/GAME-LISTS.md#core-choices-for-usb-and-existing-launchers) |
| **New controller shortcuts** | At boot, **P1 Start + Coin** opens the Helper, **P2 Start + Coin** opens the list picker, and **P1 A + B + C** opens USB update confirmation. In-game shortcuts cover quick quit, restart, and supported Service Mode. System chords cover restart, safe shutdown, and FEL confirmation. [Complete shortcut reference](docs/SHORTCUTS.md) |
| **Carousel, startup, and recovery settings** | Choose Quick boot, genre sorting and jumps, three portrait bezels, Wi-Fi, diagnostic launch, and a Compact or Full performance overlay. Use automatic or manual USB joystick mode with Standard HID or two-player XInput. [Feature guide](docs/FEATURES.md) · [Controller setup](docs/XINPUT.md) |
| **Windows Game List Manager beta** | Edit ROM entries, tags and core assignments in a sortable grid, with artwork and music previews. Save or export Choko USB packs. Connect a CHA in FEL over USB to edit its internal lists and stage new ROMs and media directly from Windows. [Windows guide](windows-manager/README.md) |

## Start here

- [Beginner’s user guide and button shortcuts](docs/USER-GUIDE.md)
- [Install, update, expand storage, and undo](installer/INSTRUCTIONS.md)
- [First install on factory firmware 1.71](installer/FACTORY-ALL-IN-ONE.md)
- [Use the Helper, carousel, and game settings](docs/FEATURES.md)
- [Manage game lists, media, and cores](docs/GAME-LISTS.md)
- [Controller shortcuts](docs/SHORTCUTS.md), [USB joystick mode](docs/XINPUT.md), and [system badges](docs/TAGGING.md)
- [Windows Game List Manager beta](windows-manager/README.md)
- [Build the CPS-3 core and save Service Mode settings](cores/cps3/README.md)
- [Build Snes9x 2005 and set up raw SNES lists](cores/snes/README.md)
- [Release notes](docs/RELEASE-NOTES.md)

The factory first-install procedure targets the December 2021 CHA 1.71 image on H3 with 4 GB internal eMMC. The USB upgrade also recognises the original U-Boot 2018.09 builds and the U-Boot 2021.04 build from Choko's expanded 13.3.0 image. Hardware testing confirmed successful installation of the bootloader patch on the pre-expanded U-Boot 2021.04 setup with v14.1.2. The update keeps user game libraries and settings. Supply your own ROMs, BIOS files, artwork, music, and compatible libretro cores. See [source and notices](docs/THIRD-PARTY.md) and the [build guide](docs/RELEASE.md).
