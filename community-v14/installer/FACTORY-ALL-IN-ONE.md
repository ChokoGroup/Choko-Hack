# First install from factory firmware 1.71

This procedure is for the verified December 2021 H3 CHA with 4 GB internal eMMC. Make a verified full image backup. Keep physical access to the FEL button until normal boot and software FEL have both been verified.

1. Connect with the physical FEL button held. On Windows, run **CHA_FEL_MODE/start.bat**. If necessary, bring the CHA disk online and assign a letter to the 10 MiB FAT boot volume. Cancel prompts to initialize or format the disk.
2. Save the original boot files to your computer. Copy all three files inside **FILES_TO_COPY_TO_CHA_DRIVE** into the CHA boot volume. Replace `boot.scr` when prompted, then safely eject the volume.
3. Disconnect USB EXT from the computer. Reconnect HDMI and normal power. At **Maximise built-in storage?**, choose **Yes** for more room for internal games or **No** to keep the current size. Confirm with a P1 action button. No is the default, and already expanded devices skip the choice.
4. Leave the CHA powered. Setup installs v14.1.3, the USB device tree and the verified software FEL patch, then restarts.
5. Check the carousel. On the next boot, hold **P1 Start + Coin** to open the Helper. You can use **Restart in FEL Mode** to enter recovery without opening the case.

For subsequent updates and storage expansion, see **01 - USB Upgrade and Maintenance.md** in the ZIP.
