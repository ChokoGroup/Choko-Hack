# Game List Manager

Open **Helper → Game List Manager** to edit the main carousel or another internal list. Choose **Duplicate list** to start an Extended Collection with the original games, then use **Import games from USB** or copy a game from another list. **Set as default** makes the collection open at boot when the settings allow it. Rename preserves the list's identity and default selection.

**Helper → Tools → Import games to internal storage** offers the same import flow. Pick the destination, then an Automatic Lists ROM folder or ZIP files placed directly on the USB stick. An Automatic Lists pack can fetch missing media before the import. Choose one ROM or all ROMs in the folder. The CHA stores imported files in its shared library, and the internal collection works after the USB stick is removed.

For game management, **internal storage** means the running system’s game library. An eMMC boot uses its own library, and a standard SD boot uses the library on the SD system partition. Switching boot media switches libraries. These rules apply to the on-device game tools. The Windows FEL editor and the internal storage expansion tool have separate device requirements.

Under **Manage a game in this list**, choose a core, a button profile from A to E, a system badge, or a genre. The button profile controls how the six physical action buttons map to the game. Existing catalogue tags remain available as defaults. Copying or moving a game carries its per-game settings. If a list already has a different ROM under the same filename, a single-game action lets you choose which version to keep. A bulk import reports conflicts and leaves the existing entries in place.

The Automatic Lists catalogue uses a short system code for CP System, CP System II, and CP System III. Choosing an emulator core leaves that system tag unchanged. Imported games without a recognized system code use the **Arcade Classic** badge. The system badge picker can override it with **Console Classic** or a specific platform.

Open the destination internal list and choose **Merge another internal list** to copy a whole list in one update. Review new games, duplicates, ROM conflicts and unavailable cores before choosing which duplicate entries to keep. A merge preserves explicit per-game cores, button profiles and tags. Games that inherit a core use the destination's default, and the source list remains available. To merge a USB collection, import its games into an internal list first.

Use **Install or replace Neo Geo BIOS** to apply your own `neogeo.zip` to an internal list, including games already imported. Select the file from the USB stick and confirm the change. Choko keeps the BIOS in shared internal storage so the games work after the stick is removed. Choose **Use BIOS from imported games** to return to the BIOS supplied with the games. The update package contains no BIOS files.

**Remove from this list** removes a game entry. **Delete list** removes an entire collection from the picker and keeps its files in storage. **Delete from internal storage** offers both the shared library and older Automatic Lists. It shows the lists that use the selected ROM before asking for confirmation. The shared library also estimates the space that can be recovered, including unshared media and Neo Geo BIOS files. Older lists can remain in their original folders. Factory files are protected. Custom launchers with their own executable or nonstandard catalogue still use their existing tools.

**Helper → Tools → Restore Original 16** saves a local backup of the main carousel and returns it to the factory lineup. Other lists and the current default-list selection are preserved.

**Helper → Tools → Migrate older internal lists** moves a standard Automatic Lists collection into the shared library. It keeps the list name, order, default selection, tags, per-game cores and supported saves. Other lists that reference those same legacy ROMs switch over too. Matching ROM and media files share one stored copy, and supporting ZIP archives remain available to the core. After verification, you can keep the old files while you test, or remove the verified original ZIP copies. Original save files are retained.

## Core choices for USB and existing launchers

Connect the USB stick before booting to see its lists in the startup chooser and the carousel list switcher. In **Helper → Settings → Advanced settings → USB Delay (s)**, choose a maximum wait from 0 to 10 seconds. The default is 7. Use 0 to skip the wait and scan for available lists. The same delay applies when booting straight to the carousel, opening the chooser with **P2 Start + Coin**, or launching from the Helper. Choko continues as soon as a suitable USB drive mounts. The dedicated **P1 A + B + C** update shortcut uses its own eight-second wait.

If the chooser opened from the Helper or the P2 shortcut shows only internal lists, leave it open while the stick finishes mounting. The chooser refreshes once when the USB lists become available.

### Switch lists from the carousel

Hold **P1 Down + Left** to stop carousel scrolling and highlight the Choko icon at the bottom left, then press an action button to open it. The silver theme uses a blue icon with a yellow highlight. The Gold theme uses a gold icon with a white glow. Choose a list with **Up/down** and an action button, or press **Coin** to return. The current list is marked in the picker.

The picker is available in the normal carousel when at least two supported lists were found at startup. It includes the main carousel, managed internal lists, and standard Automatic Lists on internal storage or USB. Connect the USB stick before entering the carousel. Custom launchers and maintenance tools remain in the boot picker.

Switching starts a fresh carousel process after the old one exits. Each launch has its own temporary mounts for the list, assets, and core. If the new launch fails, Choko tries the previous list. The selected list applies to the current session.

While switching, the empty carousel displays a loading message. Where the renderer supports capture and memory allows it, Choko writes a native-resolution loading frame to the framebuffer without changing the display mode. The new process reuses the same temporary frame until it draws the new carousel, then releases it.

If the active output and video timing match, Choko keeps the loading frame visible during SDL's initial display setup and flips to SDL's first rendered frame. SDL uses its usual display setup if the check or flip fails.

For a display-trace test, place an empty `CHA-HANDOFF-TRACE.flag` file at the root of the USB stick. Open the normal carousel and switch to another list and back. After a normal shutdown, the timing and KMS results are in `CHA-HANDOFF-TRACE.txt` on the stick. Remove the flag to end tracing.

USB lists appear alongside internal lists in **Game list manager** with a **(USB)** prefix. Standard Automatic Lists folders support the per-game manager, list default core, duplication, renaming, merging from internal storage, Neo Geo BIOS selection, and removal. A USB rename changes the displayed name and keeps the folder path stable. **Set as default** is available for internal lists. Custom launchers retain their own settings and list behavior.

Choose **Use Choko list default** to follow the existing Automatic Lists configuration, **Use device default** to follow the CHA setting, or a specific installed USB or CHA core. Use **Select games list** to launch after editing.

For an internal-to-USB merge, review the game count, space and conflicts before copying. Identical files are reused. Existing USB versions stay in place where files differ, and conflicting ROMs are skipped. Files are verified before the updated catalogue is published. If the update is interrupted after staging, open the same list in **Game list manager** and select **Resume merge**. A per-game assignment to a core installed on the CHA still requires that core on the device that plays the game.

**Delete list → Remove list only** hides the list and retains its files. **Remove list and unused files** previews which files can be removed. Shared files, implicit BIOS archives, saves, and files whose ownership is unknown are retained. Open **Manage removed USB lists** to restore a hidden list or review and resume cleanup. Removing one game leaves its USB files available and offers **Restore an excluded game** in the game picker.

The manager supports the main carousel and Choko Automatic Lists on internal storage or USB. If a list has never been opened, launch it once so Choko can generate its catalogue for the per-game editor. Add optional cores as compatible CHA libretro `.so` files in the pack's `patches` directory on USB, or under `/.choko/patches` for internal lists and the main carousel.

Choices are stored as `ROM filename<Tab>core filename` in a `.cores.tsv` file beside the generated catalogue. The main carousel uses `/.choko/core-overrides/main.tsv`. Edits apply when the list next launches. A removed core or a ROM no longer in the catalogue is skipped. An override needs a ROM set compatible with that core. The editor uses the existing ROM path and has no game-specific performance or alternate-ROM options.

An internal launcher registered with `NAME.nfo` can opt in with a `NAME.core-list` file next to it. The file contains one tab-separated row. Use `standard` followed by the absolute catalogue path for a single-core launcher. Use `routed` followed by the catalogue path and the base router configuration path for a launcher that already binds the router. Use `preset` followed by the catalogue path for a fixed profile. The files must live under `/.choko` or `/opt/capcom`.

For a routed list, the Manager shows its existing per-game assignments. A game with an assigned core can keep that configuration or use the list default with its ordinary ROM. Returning to its configured core restores its associated ROM and options. The launcher and the original configuration on disk are kept intact.

Set the main carousel's title with a single line in `/.choko/main-carousel.name`. Custom list titles continue to come from the owner's `.nfo` files.

The original **Core Manager for games lists** remains available in **Select games list** when a compatible Automatic Lists pack is connected. The **Legacy USB list installer** is also available under **Helper → Tools**.

When the Automatic Lists launcher has no list, pack, or USB default core, Choko can open the catalogue with the built-in CHA core. A core supplied by the pack takes precedence unless you select **Use device default**. Make sure the core you select supports the games in the list.

**Helper → Tools → Fetch missing game media** scans a list on a writable Automatic Lists USB pack. It uses the pack’s game database, or downloads a pinned copy from ChokoGroup if the pack has none. It downloads missing carousel PNGs, OGG tracks, and available standard and large control diagrams. It keeps supplied media and reuses built-in control diagrams. Games can launch without a diagram. The fetch updates artwork and music references in the catalogue, and titles without a matching database row can still use placeholders. Run **Install or uninstall game lists** after fetching to copy the referenced assets to internal storage. Choko’s Remix music setting uses tracks from the pack’s `set2` directory.

**Helper → Tools → Manage cores → Choko Core Manager** shows internal lists, USB lists and USB pack defaults in the original-style core table. Move up or down to choose a list, then left or right to change its core. Coin undoes the pending change to the highlighted row. **Save and Exit** applies the selected defaults. Pack defaults use the upstream `.core.conf` marker format, and explicit per-list or per-game choices take precedence.

Open a list in **Game List Manager** and select **Choko Game List Core Manager** at the top of its menu. This table contains only games from the selected list. Move up or down to choose a game and left or right to cycle through its cores. Choose **List default** to clear a per-game override. **Save and Exit** applies the selected changes to that list.

## Prepare a USB collection on Windows

Use the [Windows Game List Manager](../windows-manager/README.md) to open an existing pack or create a new one. Edit the catalogue fields, core assignments and media on the computer, then save to the pack or export a list to a USB stick. You can play it from **Select games list** or use the Helper’s USB import to put it on internal storage. An empty destination list is the simplest way to import a complete collection. Choose **Import all ROMs** when offered. Existing factory game files can be reused by an internal list.

Choose **Built-in factory core** to assign the CHA's factory FBA to a game. The same option is available under **Manage a game in this list → Choose game core**. To extend the original 16, duplicate the original list, keep the built-in core as its list default, and assign a different core to each added game that needs one. If you change the list default later, you can assign the factory core explicitly to any game that still needs it.

Manage cores also offers the device default and core installation. The built-in core is factory FinalBurn Alpha on a clean installation. Download the pinned ChokoGroup FBNeo build to the CHA or USB, or choose **Copy a USB core to the CHA**. When the USB filename matches a different installed core, choose **Cancel**, **Overwrite**, or **Rename**. Overwrite installs the verified replacement under the existing filename and keeps its assignments. Rename saves the incoming core alongside the old one.

Choose **Remove installed core** to reclaim space from an optional internal core. The built-in core and current device default are excluded. Use **View dependencies** to review affected games and lists. **Remove and use defaults** clears supported assignments, so they inherit their list or device defaults. Some games may need a compatible replacement to launch. Detected custom-launcher references and explicit references from mounted USB lists block removal. Keep a copy of the core if you may need to reinstall it.

**Build CPS-3 core** downloads verified inputs from Libretro and Debian and compiles locally on the CHA. The resulting core lives in the internal core library. Select it for a compatible game in Game List Manager. See the [build guide and upstream licence](../cores/cps3/README.md).

When a USB Automatic List opens, Choko checks for new ROMs and tries to fetch missing game media to the USB pack if Wi-Fi is configured and enabled. It keeps owner-supplied files and opens the list if downloads fail or run out of time. Use **Fetch missing game media** to retry. The results screen identifies each game and missing file, and saves the same details in `media-fetch.log` on the USB pack.

The main carousel follows the device default, with its own per-game exceptions. A standard list can keep Choko's current list default or opt in to the device default under **Choose list default**. When editing a USB list, the choices identify USB and CHA cores separately. Pick a USB core if the list should travel with that copy on its stick. The two locations may contain different builds of the same core.

## Export internal lists to USB

Open **Helper → Tools → Export games to USB** and choose **Export one internal list** or **Export all internal lists**. Use a writable USB drive with enough free space. Choko creates a new folder and verifies the copies before making the export visible.

Each pack includes the list and game order, ROMs and available support archives, artwork, music and alternate tracks, control diagrams, tags, core options, and the custom cores used by the list. An inherited device default is captured as the core actually used at export time. The built-in factory core remains a reference to the console’s built-in copy.

An export of one list is ready to open from the USB root. An all-lists export contains one pack folder for each supported internal list, so different versions of a ROM or asset can keep their original names. Copy a pack folder to the USB root to play it, open it directly in Windows Game List Manager, or choose **Import game list from USB** on the CHA to restore it. Games stored in the shared library without a list are archived under **Unassigned library files**. Use a full-device image for system settings, saves and custom launchers.

## Copy a USB list to internal storage

Open **Helper → Tools → Import game list from USB** and select the source list. If you already have the USB list open in **Game list manager**, choose **Copy list to internal storage** there. Both actions create an internal list with the same displayed name and copy its visible games in order, along with linked artwork, music, tags and core choices. If an internal list already has that name, rename one of the lists before copying. Use **Import games from USB** from an existing internal list when you want to add selected games to it.

## Raw SNES lists

Use Snes9x 2005 for SNES on the CHA. **Helper → Tools → Manage cores → Build SNES core** downloads and verifies the pinned source and compiler, then builds on the CHA. Assign the result to the SNES list or to specific games. The global arcade default stays as configured.

Put your own `.sfc` or `.smc` files directly under `roms/<list name>/` inside an existing Automatic Lists USB pack. Use letters, numbers, dots, underscores or hyphens in the ROM filenames. Open that list in Game list manager and choose its SNES core. Choko generates entries for new ROMs and can use artwork and music you supply in the standard `assets` folders. Use **Import games from USB** on an internal list to copy the ROMs and supplied media to the CHA. [SNES build and setup guide](../cores/snes/INSTALLING.md)
