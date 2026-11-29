# CHA Bootloader Report

Use this USB tool to identify the bootloader on a Capcom Home Arcade when the Choko v14 installer rejects the FEL layout. It runs from the normal Choko games-list picker and reads the first MiB of the disk that holds the running system.

1. [Download CHA-Bootloader-Report.zip](CHA-Bootloader-Report.zip?raw=true).
2. Extract the **CHA Bootloader Report** folder to the root of a USB stick. The stick should contain `CHA Bootloader Report/usb_exec.sh`.
3. Insert the stick in the CHA, boot normally and select **(USB) CHA Bootloader Report** from Choko’s games-list picker.
4. When the report is saved, press an action button or Coin to return. Safely remove the stick and share `CHA Bootloader Report/bootloader-report-1.txt`. Repeat runs create numbered reports. Include the exact installer ZIP filename and, if available, the filename of the system image used.

The text report includes the boot device type, partition starting sectors, U-Boot version strings and the same boot-area SHA-256 fingerprint used by the v14 installer. It saves the report to the USB stick. Internal storage is opened for reading. Physical or software FEL mode is unnecessary.

Expanding an existing Linux partition in place preserves its bootloader. Flashing a complete pre-expanded image installs the bootloader included in that image, which can differ from the one the v14 installer expects.
