# CHA Game List Manager for Windows

**v0.1.0 beta 14** works with CHA Community Update v14.1.2. Extract the ZIP and open **CHA Game List Manager.exe** on Windows 10 or 11. The portable app uses the Windows .NET Framework. The editor itself needs no Windows administrator access.

## Open a collection

1. Select **Open pack** and choose the USB drive or its **CHA Choko Games Lists** folder. You can also work entirely in a folder on your computer.
2. Pick a list from the dropdown and click a column heading to sort the games. Use the filter to find titles, ROM names, tags, or cores.
3. Edit cells in place, or double-click a game and choose **Apply** after editing. Choose **Save** to write the list. The current row order becomes the catalogue order. Choko’s carousel order setting may reorder it on the arcade.

| Field | What to enter |
| --- | --- |
| Title and year | Display title and four-digit release year. Use 0000 for an unknown year. |
| System badge and genre | Choose what appears on the carousel and how the game is grouped in genre order. |
| ROM key | Archive filename such as `strider.zip`. An existing Mega Drive key such as `md_example` points to `example.zip`. |
| Core | Leave empty to inherit the list default. Use `factory` for the built-in core, `usb:filename.so` for a core on the stick, or `device:filename.so` for one already installed on the CHA. |
| Profile | The button layout letter. |
| Artwork and music | PNG and OGG filenames referenced by the catalogue. |

Choose **Edit game** or double-click a row to edit tags and core options, preview the carousel card, and choose replacement PNG cards, control diagrams, and OGG Vorbis tracks. **Play** previews a track before you apply changes. When only an alternate track exists, the main preview can play it too. **Cancel** discards changes made in the editor. **Apply** stages the changes, and **Save** writes them.

Right-click a column header to show the native system code, genre code and flags. Preserve existing codes unless you know which values to use. Blank flags save as `0`. Select several rows with Shift or Ctrl, then right-click a field to apply one value to all selected games. Core options use one `option=value` per line.

## Build and play a USB pack

1. Choose **New pack**, select a destination and name the first list. Use **Add ROMs** to select several ZIP archives at a time. The app puts recognized BIOS/support ZIPs in the ROM folder without adding carousel cards. Supply your own files and the correct BIOS for your core.
2. Set a **List default core** and any per-game overrides. **choko** follows the pack's core configuration, and **device** uses the CHA’s configured default. For a specific game, **factory** selects the built-in core on supported units. **Add USB core** accepts a CHA-compatible 32-bit ARM libretro shared library. Use a core built for the CHA’s Linux environment. The app checks the file format and can check references. Test actual ROM and core compatibility on the arcade.
3. Add your PNG cards and OGG music. Use **Validate** to check the list before saving. You can also fill in supported missing artwork and music on the CHA via **Helper → Tools → Fetch missing game media**.
4. Choose **Export to USB**, pick the drive and confirm the pack folder. The app creates the catalogue, launcher, ROM folders, metadata, media and core folders, and copies referenced files. Different files with the same shared name are protected during export. When editing an existing pack directly on the stick, **Save** is enough.
5. Safely eject the stick. Insert it in the CHA’s USB host port and open **Helper → Select games list**. Choose the **(USB)** entry. To keep the list on the CHA, use the on-device list manager’s USB import.

**Duplicate list** creates an editable copy. **Remove rows** removes games from the selected list and keeps their files. **New list** creates another list in the open pack.

**Rename list** changes the display name shown in Windows and on the CHA. For a connected internal list, choose **Save to CHA** to apply it. For a saved USB list, the display name is applied when you confirm it. The list ID and ROM folder stay the same.

## Clean up a USB stick

1. Choose **Clean up USB** and select the stick. In **USB files and folders**, select old updater ZIPs, diagnostics, or whole packs. The active `CHA_MOD` folder is protected.
2. Switch to **Game lists** to work within a pack. **Hide list** keeps its files and removes it from Choko v14's picker. **Restore hidden list** brings it back. **Preview and archive** also removes the listed ROMs and catalogue files and any artwork or music that can be identified as unused. Shared or uncertain media, BIOS files, saves and cores stay on the stick. Use **Hide list** for packs with custom launchers.
3. Use **Set archive folder** to choose an existing folder on a different drive. The manager remembers it for later sessions and shows it on each preview. Use **Change archive folder** whenever you want to switch destinations.
4. Review the exact files and select **Archive**. The manager verifies the copies before removing files from the stick. Keep the resulting archive if you may want to restore its files later.
5. Choose **Delete permanently** to remove the previewed files without an archive. A permanent game-list deletion includes that list’s ROM folder, BIOS and saves stored there, and list metadata. Shared pack files are retained. Completed archives with leftover USB list files appear as **Archived leftovers** and can be permanently removed.

## Edit lists on a connected CHA

**Open connected CHA** reads the main carousel and lists managed by Choko’s shared internal library on v14.0.0, v14.1.0, v14.1.1 and v14.1.2. Select a list in the dropdown to edit titles, years, system badges, genres, profiles, installed core assignments, core options, and row order. The preview pane displays card art and plays the available music tracks. Removing a row keeps its files and saves. Migrate older internal lists using the Helper first. Custom launchers use their own configuration.

1. Connect the CHA to Windows in FEL mode over **USB EXT**. Use **Helper → Restart in FEL Mode** or the physical FEL button. Connect only one CHA.
2. Click **Open connected CHA** and select the full v14.1.2 installer ZIP when prompted. The app starts the recovery tool over USB and reads a temporary **CHA_REPORT** drive created in the CHA’s RAM. The report contains the catalogue, installed core names, artwork and music previews.
3. On supported firmware with the Restart in FEL Mode patch, the manager sets up a temporary USB workspace. On save, it handles the recovery restarts over the existing USB connection. The drives exposed to Windows are in memory. The internal filesystem is opened for writes only for a confirmed edit.
4. Make an edit, click **Save to CHA**, and wait for **Saved and verified**. The manager reloads the list and you can save more edits or manage installed cores in the same session. Leave USB EXT connected while a save is in progress. When you finish, unplug USB EXT and boot the CHA normally.
5. If the app reports that it is using the original recovery mode, follow its prompt to enter FEL again before saving. An unrecognized kernel is available for browsing only.

Use **Add ROMs / BIOS** to stage new ZIP archives, replace the ROM version in the selected list, or set the list’s Neo Geo BIOS. Use **Edit game** to set tags and an installed core, stage replacement PNG cards, OGG soundtracks and control diagrams, and preview staged cards and tracks. Replacing files creates a separate shared-library entry for the selected list, preserving the existing files used by other lists.

Use **Browse** beside an artwork or music slot to choose local PNG or OGG files. **Clear** removes the selected artwork, main music or alternate music assignment. **Fetch missing media** uses the computer's internet connection and Choko's media index to stage files for the selected list. Existing assignments and files keep precedence. Clear a slot before using Fetch to replace its contents. Use **Save** for a USB pack or **Save to CHA** to place internal media in shared storage.

A direct save stages up to 64 MiB of new files. Save larger collections in batches or use the CHA’s USB import. Preview files share the temporary report’s space, and the preview pane identifies files omitted when space runs out.

### Remove an optional installed core

1. Use **Open connected CHA**, then choose **Manage installed cores**. The built-in core and the current device default are excluded.
2. Review the lists, per-game assignments, and the defaults they will inherit. The manager blocks removal when it finds a reference in a custom or legacy launcher or configuration. Handle those references yourself before trying again. Disconnected USB packs can also still reference an installed core.
3. Choose **Review removal**, reconnect the CHA in FEL, and confirm. The device rechecks the core and dependencies and verifies removal. Keep an installer or USB copy if you need to reinstall the removed core. Reopen the CHA to make further changes.

Use **Rename core** in the same screen to change an installed core's filename and update its internal list defaults, game overrides and device default where applicable. Detected manual dependencies block the change. Update any separate USB packs that explicitly reference the old CHA filename.

With a USB pack open, **Rename USB core** updates that pack's per-game choices, list defaults and standard pack core markers. References to cores stored on the CHA stay separate.

### Windows FEL setup

The connected editor runs directly on Windows. It uses the standard Choko **WinUSB driver for 1f3a:efe8**, Windows' built-in USB storage support and the recovery files from the official installer ZIP. The bundled FEL tool supports the CPU state left by the Helper's software FEL restart. If you already use the Choko Windows FEL tool, use the same driver. Otherwise see the [upstream FEL setup instructions](https://github.com/ChokoGroup/Choko-Hack/tree/v13.3.0/CHA_FEL_MODE). Keep the supplied `bridge` folder beside the app. Put the full installer ZIP path in a text file named `cha-device-release.txt` beside the app to skip the file prompt.

The connected editor targets the supported H3 CHA and standard 4 GB eMMC layout. If Windows shows **CHA_REPORT** in Disk Management alone, assign it a drive letter. Cancel any prompt offering to format it. Close any previously configured VM that captures the CHA's USB devices before opening the connected editor.

For saving, the app verifies the CHA's own kernel, device tree and USB modules. It starts that kernel in RAM so the CHA can update its checksum-enabled internal filesystem and report the result over USB. If it cannot verify those files, browsing remains available and saving is disabled.

The download includes the Automatic Lists launcher and its license. Supply your own games, BIOS files, cores and media. [Choko setup and shortcuts](../README.md)

The music preview decoder uses [stb_vorbis at the pinned source revision](https://github.com/nothings/stb/tree/6b5799bae8a1fe3792691ef4b72ae26434c3e799). Its notice is included in the ZIP.
