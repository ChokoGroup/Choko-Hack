# v14.1.3

- The USB updater supports the running SD installation and checks that its Linux root and boot partition are on the same disk before applying changes.
- Game imports and exports use the running installation for internal storage, including when Choko is running from SD.
- eMMC software FEL verifies the loader on the running disk and checks for an SD card that could boot first. SD software FEL and SD partition expansion are reserved for hardware validation.

# v14.1.2

- Back up one internal game list or all supported internal lists with **Helper → Tools → Export games to USB**. Exports include ROMs, support files, artwork, music, tags, core options and assigned custom cores. Use **Import game list from USB** to restore a pack.
- Manage installed cores from the Helper. Replace a core in place or keep both versions. Removal shows dependent lists and protects the device default and factory core.
- Windows Game List Manager beta 14 can rename internal lists and installed cores, edit artwork and music, fetch missing media, and apply successive edits over one FEL connection on supported units. USB cleanup offers **Archive** or **Delete permanently**.
- Apply the update over an existing v14 installation with **(USB) CHA_MOD → Update v14**. Hardware testing confirmed successful installation of the bootloader patch on Choko’s pre-expanded U-Boot 2021.04 image.

# v14.1.1

- The USB updater identifies supported bootloaders automatically. The existing U-Boot 2018.09 builds and the U-Boot 2021.04 build from Choko's expanded 13.3.0 image use the same installer. The 2021.04 patch was introduced for hardware testing in this release.
- Copy a whole USB list using **Helper → Tools → Import game list from USB** or the USB list's **Copy list to internal storage** action. The copy keeps its name, order, assets, tags and core choices.
- Compile Snes9x 2005 using **Helper → Tools → Manage cores → Build SNES core**. Automatic Lists can discover, refresh and copy raw SNES ROMs. The installer contains builder source. See the [SNES guide](../cores/snes/README.md) for compatibility, testing and licence details.

## Earlier SNES builder preview

- Build the pinned Snes9x 2005 adaptation in **Helper → Tools → Manage cores → Build SNES core**. Choko records the verified inputs, target ABI and licence notices with the local build.
- Use raw `.sfc` and `.smc` ROMs in standard USB lists. Select the SNES core per list or per game, and use the normal internal import workflow.
- The preview is distributed as source. The earlier v14.1.0 installer remains available for the stable build. [SNES guide](../cores/snes/README.md)

# v14.1.0

Includes live carousel list switching, per-game autofire and button remapping, internal and USB game list management, per-game core selection, and the new controller shortcuts.

- **USB Delay (s)** is the second item in Advanced settings. It defaults to 7 seconds and accepts 0–10. Saved delays are kept. The previous On and Off settings carry over as 8 and 0 seconds.
- **In-game menu delay** defaults to 150 ms. **USB joystick protocol** defaults to XInput and retains the Standard HID fallback.
- **Force Portrait Arcade Bezel** defaults to Off. Enable it to show the chosen portrait bezel on supported vertical games regardless of the CHA Display Settings bezel switch.
- **Helper → Eject USB drive** flushes writes and confirms when the stick can be removed. The bundled CPS-3 builder saves Service Mode changes when a game closes. Rebuild and select the updated core to get this fix.
- The ZIP supports a first install from factory firmware 1.71, an upgrade from Choko 13.3.0, and an update from earlier v14 releases and release candidates.

See the [installation instructions](../installer/INSTRUCTIONS.md), [feature guide](FEATURES.md), and [shortcut reference](SHORTCUTS.md).

## v14.1.0 RC3

- **Wait for USB** gives a stick about eight seconds to appear and mount from normal boot, the Helper, or **P2 Start + Coin**. Choko continues as soon as it can read the USB lists.
- **Helper → Eject USB drive** flushes pending writes and confirms when it is safe to unplug a mounted stick.
- The bundled CPS-3 builder applies a patch that saves Service Mode changes when quitting the game. Rebuild the core and assign `cps3-libretro.57f8015-nvram.so` to the game. [Build and verification instructions](../cores/cps3/README.md)
- Install over RC1, RC2, or a USB trace test build through **(USB) CHA_MOD → Update v14**. The temporary USB boot logging is removed by this update.

See the [installation instructions](../installer/INSTRUCTIONS.md), [feature guide](FEATURES.md), and [shortcut reference](SHORTCUTS.md). RC3 is the final release candidate for supported H3 hardware.

## v14.1.0 RC2

- Hold **Insert Coin** for 667 ms in a game to reveal an autofire indicator in that player's corner. The six circles match the physical button layout and update as you change several buttons during one hold. Short taps insert a credit on release.
- With **Wait for USB** enabled, normal boot gives detected USB storage time to mount before building the chooser or the carousel's list switcher. The direct chooser also rescans if the stick becomes readable after opening.
- XInput attempts to start regardless of kernel checksum. If startup fails, Choko reports the reason and uses Standard HID. The USB descriptors advertise **Capcom Home Arcade (XInput)** and separate player names. Windows may use a saved label in its legacy control panel.
- Use **(USB) CHA_MOD → Update v14** to install RC2 over RC1. The Windows Game List Manager remains a separate beta download.

See the [installation instructions](../installer/INSTRUCTIONS.md), [feature guide](FEATURES.md), and [shortcut reference](SHORTCUTS.md). The CHA build remains a release candidate for supported H3 hardware.

## v14.1.0 RC1

- Switch between internal and USB game lists from the carousel. The icon follows the silver and Gold themes, and the loading screen stays visible until the next list is ready.
- Manage internal and USB lists from the Helper. Edit tags and button profiles, rename or duplicate lists, copy or merge games, and import complete collections with artwork, alternate music and compatible core settings.
- Use **Choko Core Manager** to set list defaults and **Choko Game List Core Manager** to assign cores per title. Install compatible cores on the CHA or use them from USB.
- Set per-game, per-player autofire to Off, Hold, or Toggle on any of the six action buttons. Use the in-game Coin shortcut to change autofire while playing.
- Remap both players' action buttons per game, including mapping a second physical button to the same game input for autofire.
- Hold **P1 Start + Coin** at boot for the Helper, **P2 Start + Coin** for the list picker, or **P1 A + B + C** for USB update confirmation. See the shortcut reference for in-game quit and restart, safe shutdown, and FEL recovery.
- Choose three unbranded portrait bezels or enable a performance overlay.
- Use Standard HID or two-player XInput over USB EXT. Use software FEL for recovery on supported units.

See the [installation instructions](../installer/INSTRUCTIONS.md), [feature guide](FEATURES.md), [shortcuts](SHORTCUTS.md), and [Windows manager](../windows-manager/README.md). Supply your own ROMs, BIOS and cores. This is a release candidate for supported H3 hardware. The Windows manager is a beta.
