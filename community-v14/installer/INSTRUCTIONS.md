# Install and maintain CHA Community Update v14.1.3

Use a FAT32 USB stick and the CHA's usual power supply. Keep a verified full device image and copies of any FEL backups. The factory install targets the December 2021 1.71 firmware layout on H3 with 4 GB internal eMMC.

## First install from factory

Follow the [three-file factory install](FACTORY-ALL-IN-ONE.md). The [upstream Choko v13.3.0 package](https://github.com/ChokoGroup/Choko-Hack/releases/tag/v13.3.0) describes the Windows FEL driver and physical button.

## Upgrade from Choko v13.3.0 or update an existing v14 installation

1. Extract the release ZIP. Copy the **CHA_MOD** folder to the root of your USB stick. If replacing older files, keep existing FEL and storage backups.
2. Boot with the stick inserted. Hold **P2 Start + Coin** at power-on to open the games list, or enter **Helper → Select games list**.
3. Select **(USB) CHA_MOD**. Choose **Upgrade to v14** on v13.3.0 or **Update v14** on v14.0.0, v14.1.0, v14.1.1 or v14.1.2. Move the P1 stick to **Yes**, then press an action button.
4. If offered **Maximise built-in storage?**, choose **Yes** to gain room for games without a USB stick or **No** to keep your present layout. Leave the CHA powered through its restarts.
5. After the carousel loads, verify the Helper opens with **P1 Start + Coin** on the next boot. You can remove the USB after shutdown.

Users on a v14 release candidate or USB trace test build can install this release through **Update v14**. The updater and Helper report the installed version as **14.1.3**. With the release updater on the stick, hold **P1 A + B + C** while powering on to open the confirmation directly. Release the buttons before selecting Yes.

On eMMC with v13.3.0, the updater selects the FEL patch by the exact bootloader fingerprint. Hardware testing confirmed successful installation of the v14.1.2 patch on Choko's pre-expanded U-Boot 2021.04 image. Keep a complete backup and access to the physical FEL button when updating the bootloader. The eMMC upgrade stops before writing on unrecognised bootloaders.

### Upgrade or update an SD installation

Boot Choko from the SD card, then use the same **CHA_MOD** USB procedure. The installer checks that the running Linux root and its mounted boot partition are on the same card. The SD software upgrade keeps both bootloaders unchanged. Games imported to **Internal** go to the system currently running from the SD card. Storage expansion and **Restart in FEL Mode** on SD are unavailable in this build. The factory procedure remains for eMMC.

## Expand storage later

Keep **CHA_MOD** on the stick and use **Helper → Tools → Expand internal storage** or **(USB) CHA_MOD → Expand storage**. The supported 512 MiB Linux partition grows to about 3.52 GiB. The 10 MiB FAT boot partition stays the same. Already expanded units skip expansion. The upgrade checks the active FEL loader and saves a backup to USB if it needs patching.

## Undo and recovery

If you originally upgraded from v13.3.0, choose **(USB) CHA_MOD → Undo upgrade** and retain the FEL backup. Undo restores managed installation files and the loader when applicable. A full image restore is needed to reverse a storage expansion or restore a factory-install image. Use **Helper → Restart in FEL Mode** on supported installations. If the unit cannot boot, use physical FEL and your verified image.

## First use

Choose a default list in Helper settings. Guides for [game lists](../docs/GAME-LISTS.md), [features](../docs/FEATURES.md), and [shortcuts](../docs/SHORTCUTS.md) are included with the release source. The Windows Game List Manager is a separate download.
