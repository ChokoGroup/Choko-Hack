# CHA Community Update 14.1.2

## User guide

This guide takes you from installing the update to playing games, managing your collection and backing it up. It also covers Windows Game List Manager beta 14.

- [Install or update Choko](#1-install-or-update-choko)
- [Find your way around](#2-find-your-way-around)
- [Play games from USB or install them on the CHA](#3-play-games-from-usb-or-install-them-on-the-cha)
- [Organise and back up your games](#4-organise-and-back-up-your-games)
- [Choose an emulator](#5-choose-an-emulator)
- [Change options while playing](#6-change-options-while-playing)
- [Set up startup, display and Wi-Fi](#7-set-up-startup-display-and-wi-fi)
- [Use the CHA as two PC controllers](#8-use-the-cha-as-two-pc-controllers)
- [Manage games from Windows](#9-manage-games-from-windows)
- [Troubleshoot, undo or recover](#10-troubleshoot-undo-or-recover)
- [Button shortcuts at a glance](#11-button-shortcuts-at-a-glance)

## 1. Install or update Choko

You’ll need the **CHA Community Update v14.1.2** ZIP, a FAT32 USB stick for USB workflows, and the CHA’s usual power supply and HDMI cable. Extract the ZIP on your computer. Use the folder names below to distinguish the two installation paths. The Windows Game List Manager is a separate download and is optional. [Build the 14.1.2 installer](RELEASE.md)

| What is on your CHA? | Which path to use |
| --- | --- |
| Factory firmware 1.71, December 2021 version, with the supported H3 board and 4 GB internal storage | [First install from factory](#first-install-from-factory) |
| Choko Hack 13.3.0 or a previous Community Update v14 build | [Update from USB](#update-from-usb) |
| Another firmware or an unidentified board | Identify the hardware and firmware before installing |

### Make a full backup first

A full backup is one disk image of the CHA’s internal storage. It includes the bootloader, both partitions and your data. Copying the small boot volume alone only backs up its visible files. Keep the image on your computer or another drive and retain access to the physical recovery button until you have tested normal startup and software recovery.

1. Put the CHA into **FEL**, its USB recovery mode. Use **Reboot into FEL mode** from the v14 Helper, or follow the physical-button steps below if that option is unavailable. Connect only one CHA to the computer.
2. On Windows, run **CHA_FEL_MODE/start.bat** from the extracted installer and follow the on-screen prompt. This exposes the internal disk to the PC. Cancel offers to initialise or format it.
3. In a disk imaging utility such as **USB Image Tool**, use **Device Mode** and identify the CHA’s approximately 4 GB USB disk. Unplug other removable drives first if that helps identify it. Choose **Backup** and save the full image to your PC. Keep a second read if your tool supports it, or make a second backup and compare their SHA-256 hashes. In PowerShell, use `Get-FileHash` on each image. Matching hashes confirm both reads are identical.
4. Safely eject the CHA disk. Keep the backup clearly labelled with the CHA and firmware version it came from.

[USB Image Tool and its Device Mode instructions](https://www.alexpage.de/usb-image-tool/faq/)

### First install from factory

FEL is a recovery connection built into the CHA. **USB EXT** is the port you use to connect the CHA to a computer. The **USB host port** is where a game or update stick goes.

1. Unplug the CHA’s normal power and HDMI. Locate the small **FEL** button inside the case. Hold it while you connect the computer’s USB data cable to **USB EXT**, then release it when the computer detects the device. Keep normal power disconnected for this step. [Upstream physical FEL instructions and button location](https://github.com/ChokoGroup/Choko-Hack/blob/v13.3.0/00%20-%20Instructions.txt)
2. On Windows, the FEL device uses **WinUSB**. If the provided tool cannot see it, open **Zadig**, enable **Options → List All Devices** if necessary, and select the device with USB ID **1F3A:EFE8**. Select **WinUSB**, then install or replace the driver for that device only. [Zadig](https://zadig.akeo.ie/)
3. Run **CHA_FEL_MODE/start.bat** and follow its prompt. Make and verify the full-device image in **Device Mode** as described above, then stay connected for the file copy. In File Explorer, open the CHA’s approximately **10 MiB FAT boot volume**. If it has no drive letter, assign one in Disk Management after identifying the CHA disk by size and USB connection. Cancel any prompt to initialise or format it.
4. Copy the existing boot files to your PC as a separate backup. Open **FILES_TO_COPY_TO_CHA_DRIVE** in the extracted **14.1.2** package. Copy `boot.scr`, `cha-factory-initrd` and `hackinstall.tar.xz` to the root of the CHA’s boot volume. Accept the prompt to replace `boot.scr`. Safely eject the volume.
5. Unplug USB EXT from the computer. Connect HDMI and normal power, then start the CHA. If you see **Maximise built-in storage?**, select **Yes** for room to store games internally or **No** to leave storage as it is. Use the left joystick and confirm with an action button.
6. Keep power connected while the installer runs and restarts. Check that the carousel opens. On the next boot, hold **P1 Start + Coin** to check that the Helper opens. The Helper’s **Reboot into FEL mode** option is available once the supported bootloader patch has been installed.

### Update from USB

1. Copy **CHA_MOD** from the extracted 14.1.2 ZIP to the root of a FAT32 USB stick. At the top level you should see `CHA_MOD`, with `usb_exec.sh` inside it. Keep any existing FEL or storage backups somewhere safe before replacing an older updater folder.
2. Insert the stick in the CHA’s **USB host port** and power on with HDMI and normal power. On **13.3**, select **(USB) CHA_MOD** from the Choko game-list screen. Move the joystick when the list appears if you need to stop its countdown. If **CHA_MOD** is the only USB entry, 13.3 may open it automatically. On **v14**, hold **P2 Start + Coin** at power-on for the list picker, or open **Helper → Select games list**.
3. Choose **Upgrade to v14** from 13.3, or **Update v14** from an existing v14 version. Move the left joystick to **Yes** and confirm with an action button.
4. If offered storage expansion, choose **Yes** for more internal space or **No** to keep the current size. An already expanded unit skips the choice.
5. Leave the CHA powered through any restarts. Once the carousel loads, open the Helper on your next boot and check the version. When finished with the updater, use **Helper → Eject USB drive**, or shut down safely before removing it.

Once v14 is installed, **P1 A + B + C** at power-on can open the USB update confirmation directly. Release all three buttons before making a selection. If the updater reports an unsupported bootloader, follow [troubleshooting](#10-troubleshoot-undo-or-recover).

## 2. Find your way around

- **P1** is the left control panel. **P2** is the right panel. **Coin** means the button labelled **Insert Coin**.
- **Action button** means one of the six large play buttons. In the Helper, use **P1 Up/Down** to move, an action button to select, and **Coin** to go back. Release shortcut buttons before navigating.
- **Helper** is the setup and tools menu. Hold **P1 Start + Coin** while powering on to open it. Choose **Launch Capcom Home Arcade** to play.
- **Games list picker** is where you choose a collection. Hold **P2 Start + Coin** at power-on, or choose **Select games list** in the Helper. An entry marked **(USB)** runs from an attached stick.
- **Carousel** is the horizontal row of game cards. It displays one list at a time.
- **ROM** means a game file. A **core** is the emulator program that runs it. A **BIOS** is an extra system file some games or cores need.

### Switch lists while the carousel is open

1. Plug in any USB stick you want to use before starting the carousel.
2. If at least two supported lists were found, highlight the Choko icon at the bottom left by holding **P1 Down + Left**. Press an action button.
3. Choose a list with Up/Down and an action button. **Coin** cancels. The carousel reloads with the selected list for this session. Use **Helper → Settings → Default game list** to change what opens by default.

Managed lists and standard USB Automatic Lists work here. To open a custom launcher or a maintenance tool, use the startup games list picker.

## 3. Play games from USB or install them on the CHA

Supply your own game files, BIOS files, artwork and music. Start with a small test list and confirm the games run with the chosen core before building a large collection.

### Play directly from a USB stick

1. Use a **Choko Automatic Lists** pack or create a pack with [Windows Game List Manager](#9-manage-games-from-windows). Put the pack folder on the USB stick’s top level. Its `usb_exec.sh` should sit next to the `roms` folder.
2. Inside `roms`, create a folder named after the list, for example `roms/My Arcade Games/`. Copy the game archives into that folder. Keep the filenames expected by your chosen arcade core. For SNES, see [the SNES steps](#build-and-assign-a-cps-3-or-snes-core).
3. Put your PNG artwork, OGG Vorbis music and control diagrams in the pack’s matching `assets` folders if you have them. Standard locations are `assets/games`, `assets/sounds`, `assets/sounds/music/set2` for alternate music, and `assets/options` or `assets/options/large` for diagrams.
4. Safely eject the stick from your computer. Plug it into the CHA and open **Helper → Select games list**. Choose the **(USB)** list. A standard Automatic Lists pack can create or update its catalogue when opened.
5. To fill in available artwork, music and diagrams, turn on Wi-Fi and use **Helper → Tools → Fetch missing game media**. Select the USB list and check the results. Existing files take precedence. Missing matches may leave a placeholder. You can check `media-fetch.log` in the pack.

[Choko Automatic Lists](https://github.com/ChokoGroup/Choko-Hack-Automatic-Lists)

### Copy a whole USB collection to the CHA

**Internal storage** means the game library belonging to the system you booted. On a standard SD installation, imports go to the SD card. Booting back into the eMMC installation shows that installation’s own lists.

1. Play the USB list once to check it and create its catalogue if needed.
2. Open **Helper → Tools → Import game list from USB** and select the list. If you already have it open in **Game list manager**, choose **Copy list to internal storage** instead.
3. Confirm the copy. Choko keeps the display name, game order, linked artwork and music, tags and available core choices. If the name is already used internally, rename one of the lists first.
4. Open **Helper → Select games list** and choose the internal copy. Test a game after ejecting the USB stick. If it fails, check the core choice and any required BIOS.

### Add games to an existing internal list

1. Open **Helper → Game list manager**, choose the destination, then choose **Import games from USB**. Or use **Helper → Tools → Import games to internal storage** to choose the destination first.
2. Select a USB list folder or ZIP files placed directly on the stick. Fetch missing media first if offered and wanted.
3. Choose one game or **Import all ROMs** where offered. Review any conflicts. A bulk import keeps the existing entry when different ROMs use the same filename.
4. To create an empty destination first, use **Game list manager → Create an internal list**. To start with the original games, open the main carousel list and choose **Duplicate list** before importing.

## 4. Organise and back up your games

### Edit or combine lists

1. Open **Helper → Game list manager** and pick a list.
2. Choose **Manage a game in this list** to set its core, **Button profile**, **system badge** or **genre**. Profile letters A–E select a starting button layout. The badge tells you the original platform and is independent of the emulator assigned to the game.
3. Use the game’s menu to copy or move it to another compatible list. To combine whole internal lists, open the destination and choose **Merge another internal list**. Review the duplicates and confirm which entries to keep.
4. Use **Duplicate list** or **Rename list** to organise your collections. In the name editor, use the stick to change letters and move the cursor. **A** erases, **B** inserts a space, **C** changes case, **Start** saves, and **Coin** cancels.
5. To make an internal list open by default, use **Set as default** on the list or **Helper → Settings → Default game list**.

### Remove games or reclaim space

| If you want to… | Choose… |
| --- | --- |
| Hide a game from this list and keep its files | **Remove from this list** |
| Remove an internal list from the picker and keep its game files | **Delete list** on that list |
| Remove actual internal game files | **Game list manager → Delete from internal storage**. Check every list that uses the ROM before confirming. Factory files are protected. |
| Hide a USB list for later | The USB list’s **Delete list → Remove list only**. To recover it, use **Manage removed USB lists**. |
| Remove a USB list and reclaim its unused files | The USB list’s **Delete list → Remove list and unused files**. Review the file list and confirm. Shared and unknown files are protected. |
| Return the main carousel to the original games | **Helper → Tools → Restore Original 16**. It saves a local copy of the current carousel first. |

For a standard Automatic Lists collection already installed by an older Choko version, use **Helper → Tools → Migrate older internal lists**. Choose a list, verify the migrated copy, then decide whether to remove the verified old ROM copies. Keep the original files until you have tested the games and saves. Custom launchers can have their own controls or storage rules.

### Export and restore lists

1. Connect a writable USB stick with enough free space. Open **Helper → Tools → Export games to USB**.
2. Choose **Export one internal list** or **Export all internal lists**, then confirm. Leave the stick connected until **Export verified** appears.
3. A single-list export creates a playable pack on the stick. An all-lists export puts separate packs inside one export folder, so two lists can preserve different versions of the same file. Unassigned shared-library files are archived separately when present.
4. Copy the export to your computer for safekeeping. If the folder name shows **1970**, you can rename the outer folder on your computer. The name came from the CHA’s unset clock.
5. To play or restore a pack from an all-lists export, copy that pack’s folder to the top level of the stick. Select it from the startup list to play, or use **Helper → Tools → Import game list from USB** to restore it to internal storage.

Exports include game order, ROMs, available BIOS and support archives, artwork, both music slots, control diagrams, tags, core options and the custom cores the list uses. The factory core remains a reference to the built-in copy. Use a **full device image** when you also need system settings, all saves and custom launchers.

## 5. Choose an emulator

An individual game can use its own **core**. If it has no override, it uses the list default. A list set to the device default follows the CHA’s global choice. On a clean installation, the factory arcade core is FinalBurn Alpha.

### Assign a core

1. Open **Helper → Game list manager** and choose the list.
2. Choose **Choose list default core** to set the emulator for most of the list. Choose **Built-in factory core** for the original arcade default, **Use device default** to follow the global choice, or a named compatible core. The built-in choice is also available per game.
3. To change just one game, open **Manage a game in this list → Choose game core**. To edit several in one screen, choose **Choko Game List Core Manager**, move up or down between games and left or right between cores, then choose **Save and Exit**.
4. Relaunch the list and test the game. If it fails, return to the working core or choose **List default** to clear the override. Arcade cores can require different versions of the same ROM archive.

Under **Helper → Tools → Manage cores**, **Choko Core Manager** sets the defaults for multiple lists. **Choose device default** changes the global setting. A USB list can select a core stored on the stick, one stored on the CHA or the Choko pack default. Select the USB copy if the list should travel with its core.

### Install, replace or remove a core

1. Open **Helper → Tools → Manage cores**.
2. To download the listed **FBNeo for CHA** build, select its download entry and choose internal storage or a USB Automatic Lists pack. Wi-Fi must be enabled and configured.
3. To install your own CHA-compatible core, put its `.so` file on the USB stick, then choose **Copy a USB core to the CHA**. If a different file has that name, choose **Cancel**, **Overwrite** to keep the existing assignments, or **Rename** to keep both copies.
4. To remove a core, choose **Remove installed core → View dependencies**. Review any games or lists that use it. **Remove and use defaults** clears supported references. Check that affected games still have a compatible core. The factory core and current device default are protected, and unsupported custom references can block removal.

For a Neo Geo list, put your own compatible `neogeo.zip` beside its ROMs or use **Install or replace Neo Geo BIOS** in that list’s manager. Confirm the file you want. **Use BIOS from imported games** returns an internal list to its imported BIOS.

### Build and assign a CPS-3 or SNES core

1. Configure Wi-Fi and open **Helper → Tools → Manage cores**. Choose **Build CPS-3 core** or **Build SNES core**. The builder downloads and checks the required files, compiles on the CHA, and adds the result to the core library. Wait for it to finish.
2. For **CPS-3**, assign the new core to an individual compatible game. Start with a matching FinalBurn Alpha 2012 CPS-3 set. If you change settings in Service Mode, save inside the game, return to play, then quit to the carousel so the updated core can write its settings.
3. For **SNES**, put raw `.sfc` or `.smc` files with simple filenames and no spaces in a separate standard USB pack list, for example `roms/My SNES Games/my_game.sfc`. Open the list in Game list manager and select the built **Snes9x 2005** core as its list default. Open the list from **Select games list** and test a game. Use the whole-list USB import if you want to keep it internally.
4. Leave your working arcade lists on their existing defaults. In-game options and shortcuts vary by core.

## 6. Change options while playing

### Open Game Options and Service Mode

1. Start a game. Hold **Start + Coin on the same panel** until the in-game menu appears.
2. Choose **Game Options**. The available DIP switches and other settings depend on the game and its active core. DIP switches are the arcade game’s configurable options, such as difficulty or lives, where the core exposes them.
3. Select and change the available options, then use **Save and Exit**. If the game offers **Service Mode**, you can enter it from Game Options or hold **P1 Start by itself** during gameplay. Use the game’s own controls to save settings in Service Mode.
4. If Game Options is missing, check **Helper → Settings → Advanced settings → Enable game options and service menu**. The same setting controls the P1 Start shortcut. It defaults to **On**. If the in-game menu opens too quickly or too slowly, cycle **In-game menu delay** through 50, 150, 300 or 500 ms. The default is 150 ms.

### Set autofire

1. Open **Game Options → Autofire**. Choose the setting for each button and player. In this screen, the top row is **X/Y/Z** and the bottom row is **A/B/C**.
2. Choose **Off**, **Hold** to repeat while held, or **Toggle** to start and stop repeating with separate presses. Set a speed from **1–9**.
3. Choose **Save and Exit**. The saved modes apply to this game. Any Toggle starts idle when the game opens.
4. During play, hold your own **Coin** for about two-thirds of a second. An indicator shows six buttons in your corner. Tap an action button to change between Off and Hold, or to start or stop its existing Toggle. You can tap more than one button during one Coin hold. Red means active. A short Coin tap inserts a credit when released. A long hold is consumed by the shortcut.
5. To keep changes between sessions, use **Game Options → Save and Exit**. **Reset to default** on the Autofire screen switches all six buttons off and sets speed to 5 for both players.

### Remap the action buttons

1. Open **Game Options → Button remapping** and choose the physical button you want to change for P1 or P2.
2. Choose the input that button should send. For example, keep bottom-row **A/B/C** as normal, then map **X → A**, **Y → B**, **Z → C** and enable autofire on X/Y/Z only. That gives you a normal and an autofire button for each of the three inputs.
3. Choose **Save and Exit**. **Reset to default** in Button remapping restores the current profile’s button layout for both players. **Reset to default** on the main Game Options screen also clears DIP overrides and autofire. The game’s own Service Mode settings have separate reset controls.

## 7. Set up startup, display and Wi-Fi

Open **Helper → Settings**. Move to a row and press an action button to change its value or open its choices.

| Setting | What it changes |
| --- | --- |
| **Default game list** | The collection Choko selects on startup |
| **Skip games list on normal boot** | **On** goes straight to the selected list. **Off** lets Choko show the picker when multiple lists or a compatible USB stick are available. **P2 Start + Coin** can still open the picker. |
| **Startup helper** | Show the Helper every time or only when you hold **P1 Start + Coin** |
| **Quick boot** | Use the static Capcom screen while the carousel loads. Switch it off for the standard startup animation. |
| **Automatic USB joystick** | Let the CHA enter controller mode when powered from a PC over USB EXT with HDMI disconnected |
| **Wi-Fi** | Enable or disable the radio. To join a network, open the carousel’s Settings and go to Wi-Fi Settings. |
| **Performance overlay** | Choose **Off**, **Compact** or **Full**. The readings available depend on the game, core and hardware. |

In **Advanced settings**, use these additional controls:

- **Boot input wait** gives you time to enter a startup shortcut. **USB Delay (s)** sets the maximum wait for a stick, from 0–10 seconds, with 7 as the default. Choko continues once it sees a usable drive. Set it to 0 to skip the wait. **Menu input timeout** is the time before automatic launch from the Helper or list. Use 0 to disable that countdown.
- **Random starting title** varies the first card selected. **Carousel scrolling sound** controls the navigation sound. For genre groups, open the carousel’s **Game Selection Order** and choose **Genre**. Use **P2 Left/Right** to jump between genres.
- **Screen font size**, **Golden UI** and **Display resolution** change the look of the menus. **Golden UI** offers Random, Always or Never. **Display resolution** offers Auto and 720p.
- **Portrait bezel** chooses Ribbed cabinet, Classic arcade or Modern circuit for compatible vertical games. By default the CHA Display Settings bezel switch controls visibility. Turn on **Force Portrait Arcade Bezel** to show it on those games regardless of that switch.
- **Remember manual joystick mode**, **USB joystick protocol** and **Swap USB player 1 / 2** control PC use. See the next section.
- **Choko update / reinstall** is the in-menu update option. For the specific 14.1.2 community build, use the **CHA_MOD** USB procedure in this guide.

Online leaderboard availability depends on the service. Choko skips failed responses so the carousel can continue.

## 8. Use the CHA as two PC controllers

### Connect automatically

1. In **Helper → Settings**, switch **Automatic USB joystick** on.
2. Shut down the CHA. Disconnect HDMI and normal power.
3. Connect only **USB EXT** to the computer with a USB data cable. The CHA should open controller mode. Test both players in your game or in Windows Game Controllers.

### Connect manually

1. Boot to the Helper with HDMI and normal power connected.
2. Connect **USB EXT** to the computer and choose **USB joystick mode**.
3. To return to arcade use, disconnect the PC and boot with HDMI and normal power. If you changed **Remember manual joystick mode**, check it from Advanced settings.

**XInput** is the default and presents two Xbox-style controllers. If XInput cannot start, the CHA can fall back to **Standard HID**. You can also select HID under **Advanced settings → USB joystick protocol** and re-enter controller mode. Use **Swap USB player 1 / 2** there if Windows gives the panels the opposite order to the one you want.

| Printed CHA control | Xbox input in XInput mode |
| --- | --- |
| Stick | Digital D-pad |
| A, B, C | A, B, Right Trigger |
| D, E, F | X, Y, Right Bumper |
| Start, Insert Coin | Start, Back |

In PC controller mode, the panels send inputs to the PC. The arcade shortcuts in this guide apply when you’re playing on the CHA itself.

## 9. Manage games from Windows

Download and extract **CHA Game List Manager beta 14**. Run **CHA Game List Manager.exe** on Windows 10 or 11. Keep the supplied `bridge` folder beside the app. [Windows manager source and setup](../windows-manager/README.md)

### Edit or build a USB pack

1. Click **Open pack** and select an existing pack folder, or click **New pack** to create one. Choose a list from the dropdown.
2. Use **Add ROMs** to add your game ZIPs. Double-click a game to edit its title, year, badge, genre, profile, core, artwork or music. Click **Apply** in the editor to keep your changes.
3. Use **Add USB core** if you want to include a CHA-compatible core. Set the list default or choose a core for an individual game. You can also use **Fetch missing media**. To replace an existing assignment using Fetch, clear that slot first.
4. Click **Validate** and review any errors. Click **Save** when editing directly on a stick. To create a playable copy from a folder on your PC, use **Export to USB**. Safely eject the stick and choose the **(USB)** list on the CHA.

### Clean up old USB files

1. Click **Clean up USB** and select the stick. Choose **USB files and folders** for whole packs or old tools, or **Game lists** for a list inside a pack.
2. **Hide list** leaves the files available for later. **Archive** saves a verified copy to another drive before removing the previewed files. **Delete permanently** removes the previewed files without creating an archive. Review the exact paths first, including any saves or BIOS files in a list’s ROM folder.

### Edit internal lists on a connected CHA

1. Put the CHA into FEL mode and connect **USB EXT** to the PC. On a supported v14 unit, use **Helper → Reboot into FEL mode** and confirm. If Windows needs a driver, follow the WinUSB step in [First install from factory](#first-install-from-factory).
2. In the app choose **Open connected CHA** and select the **full 14.1.2 installer ZIP** if prompted. If **CHA_REPORT** appears in Disk Management without a drive letter, assign it one. Cancel any format prompt.
3. Choose a list and make your changes. You can also use **Add ROMs / BIOS**, **Rename list**, **Edit game**, or **Manage installed cores** where available. Core renaming updates the internal references the app can manage. Update any disconnected USB packs that still point to the old name.
4. Choose **Save to CHA** and wait for **Saved and verified** before disconnecting. A supported session handles recovery restarts over the connected cable. If the app requests a new FEL entry, follow its prompt. If the app can’t verify write support, browsing is still available.
5. Use the CHA’s USB import for big collections. A direct save can stage up to 64 MiB of new files. When you finish, unplug USB EXT and boot normally.

## 10. Troubleshoot, undo or recover

| What you see | What to do |
| --- | --- |
| The USB list is missing | Check the stick is in the host port, the pack folder is on the top level, and its `usb_exec.sh` is next to `roms`. Insert the stick before booting. Leave the picker open briefly or increase **USB Delay (s)**. |
| The updater is missing | Check for `CHA_MOD/usb_exec.sh` on the stick. On v14, hold **P2 Start + Coin** while booting or use **Helper → Select games list**. |
| A game opens and returns to the menu | Check the list default and any per-game override, then match the ROM and BIOS to that core. For a raw SNES list, assign Snes9x 2005 before launching. |
| The download fails or the clock shows 1970 | Turn on Wi-Fi, configure it in the carousel, then retry. Core and media downloads can request clock sync. USB play and export work offline. |
| The export fails | Read the specific error and look for `CHA-Export-Report.*.txt` on the stick. Check free space and whether the source list still has all its files and assigned cores. |
| The updater reports an unrecognised bootloader | Stop and save the message. Run **CHA Bootloader Report** from USB if you have the diagnostic pack. Keep the report and your original image for review. |

**Shut down or remove USB safely.** Use **Helper → Eject USB drive** and wait for the safe-to-remove message before unplugging a mounted stick. Use **Helper → Shutdown** or the Safe shutdown chord for normal shutdown. Wait for the on-screen confirmation.

**Expand storage later.** Keep **CHA_MOD** on a USB stick. Open **Helper → Tools → Expand internal storage**, or choose **Expand storage** inside the USB updater. Confirm and keep power connected. Supported unexpanded units grow the Linux partition from about 512 MiB to 3.5 GiB. Already expanded units skip this step.

**Enter recovery.** In the Helper choose **Reboot into FEL mode** and confirm, or use the arcade shortcut below. Connect USB EXT to the computer when using a recovery tool. If the Helper can’t open, use physical FEL as described in the factory-install section.

**Undo an upgrade.** On a unit upgraded from 13.3.0, use **(USB) CHA_MOD → Undo upgrade**. Keep the FEL backup. Undo restores the managed installation files and the previous loader where applicable. To reverse storage expansion or recover a factory-install unit, use a verified full-device image for that CHA. In a disk-imaging tool, confirm the target is the CHA before choosing **Restore**, which overwrites the disk.

**Gather a diagnostic report.** Open **Helper → Launch in diagnostic mode**, choose the affected list and repeat the problem. Record the list, game, selected core and what happened. Use **Settings → Performance overlay** to display available readings on screen.

## 11. Button shortcuts at a glance

The CHA also lists these under **Helper → System shortcuts**. At boot, begin holding the shortcut as you power on. Release the buttons when the chosen menu appears.

| Where | Buttons | What happens |
| --- | --- | --- |
| Power-on | Hold **P1 Start + Coin** | Open the Helper |
| Power-on | Hold **P2 Start + Coin** | Open the games list picker |
| Power-on | Hold **P1 A + B + C** | Open USB update confirmation when a supported updater is present |
| Carousel | Hold **P1 Down + Left**, then press an action button | Open the live game-list switcher |
| Carousel in Genre order | **P2 Left / Right** | Jump to the previous or next genre |
| In a game | Hold **Start + Coin** on one panel | Open the in-game menu |
| In a game | Hold **P1 Start + Coin + D** for ½ second | Quit the current game |
| In a game | Hold **P1 Start + Coin + A** for ½ second | Restart the current game |
| In a game | Hold **P1 Start** by itself | Open Service Mode where enabled and supported |
| In a game | Hold **Coin** for about ⅔ second, then press an action button on that panel | Change or activate that button’s autofire |
| Arcade mode | Hold **Start + Coin** on **both panels** for 2 seconds | Restart the CHA |
| Arcade mode | Hold **Start + D** on **both panels** for 2 seconds | Safe restart |
| Arcade mode | Hold **Coin + D** on **both panels** for 2 seconds | Safe shutdown |
| Arcade mode | Hold **Start + Coin + D** on **both panels** for 2 seconds | Open the FEL recovery confirmation |

In system shortcuts **A** and **D** refer to the printed button letters. The in-game **Autofire** and **Button remapping** screens use the layout labels **X/Y/Z** for the top row and **A/B/C** for the bottom row.
