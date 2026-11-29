# Use the CHA as two USB controllers

## Choose a controller protocol

Open **Helper → Settings → Advanced settings → USB joystick protocol**. **XInput** is the default for games that expect Xbox-style controllers. Choose **Standard HID** for standard USB game controllers. The choice applies the next time you enter joystick mode. If the XInput connection cannot start on supported units, Choko retries with Standard HID.

XInput tries the Raw Gadget driver on the running kernel without checking the boot image’s checksum. If the driver or USB setup fails, the CHA uses Standard HID and shows the startup reason. The current boot’s details are in `/run/cha-xinput.log`.

## Connect to a computer

- **Automatic**. Disconnect HDMI and normal power, then connect only **USB EXT** to your computer with a USB data cable. Choko starts joystick mode automatically.
- **Manual**. Boot the CHA with normal power and HDMI. Open the Helper, connect **USB EXT** to your computer and choose **USB joystick mode**.
- **Player order**. Use **Swap USB player 1 / 2** to reverse the panel assignments. Windows games may display the zero-based controller slots differently.

## XInput mapping

The left and right panels appear as separate controllers. The XInput USB descriptors identify the device as **Capcom Home Arcade (XInput)** and name its two controller interfaces **Capcom Home Arcade - Player 1** and **Capcom Home Arcade - Player 2**. Windows may display its own driver name or a saved label in the legacy Game Controllers window. The joystick acts as a digital D-pad.

| CHA button | Xbox input |
| --- | --- |
| A, B, C | A, B, RT |
| D, E, F | X, Y, RB |
| Start, Insert Coin | Start, Back |

Button C sends a full right-trigger press while held. Test both panels in your game or in the Windows game controller settings.

For component sources and build instructions, see [source and notices](THIRD-PARTY.md).
