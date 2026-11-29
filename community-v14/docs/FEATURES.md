# Use the CHA Community Update

## Start and control the carousel

- Hold **P1 Start + Coin** during power-on to open the Helper. Release the buttons to start the countdown. Hold **P2 Start + Coin** for the games-list picker.
- In **Helper → Settings**, choose the default list, whether normal boot skips the list picker, and **Quick boot**. Quick boot uses the static Capcom screen while the carousel loads. Normal boot runs the original startup sequence.
- In the carousel, hold **P1 Down + Left** and press an action button on the Choko icon to switch lists. The icon appears when two compatible lists are available. Connect USB before starting the carousel.
- Use the carousel’s **Game Selection Order** to group games by genre. In that mode, **P2 Left/Right** jumps to a different genre and starts its music. Set **Random starting title** or **Carousel scrolling sound** in Advanced settings.
- In **Advanced settings**, set the font size, Golden UI, resolution, menu input timeout, boot input wait and **USB Delay (s)** from 0 to 10 seconds (default 7). **In-game menu delay** defaults to 150 ms.
- **Portrait bezel** selects Ribbed cabinet, Classic arcade or Modern circuit for supported vertical games. **Force Portrait Arcade Bezel** defaults to Off and follows the CHA Display Settings bezel switch. Turn it On to show the chosen portrait bezel even with the CHA bezel switched off.

## Manage lists, networking, and controls

- **Game list manager** edits list defaults and per-game cores, badges, genres, and button profiles. Use **Tools** to import games, manage cores, fetch missing media, restore the original 16-game list or expand storage. See [Game lists and cores](GAME-LISTS.md).
- **Wi-Fi** in Helper settings enables or disables the radio. Configure the connection in the carousel’s Wi-Fi settings. Online leaderboard availability depends on the service. Failed responses are skipped to let the carousel continue.
- Use **USB joystick mode** in the Helper, or power the CHA only from USB EXT attached to a computer with HDMI disconnected. XInput is the default. Choose Standard HID under **USB joystick protocol** in Advanced settings and re-enter joystick mode to switch. See [USB controller setup](XINPUT.md).
- **Restart**, **Shutdown**, and **Restart in FEL Mode** are available in the Helper. **System shortcuts** lists the button combinations. Use the physical FEL button for recovery if booting to the Helper is unavailable.
- Use **Helper → Eject USB drive** before removing a mounted stick. Wait for the safe-to-remove message, then unplug the stick before leaving the Helper.
- **Launch in diagnostic mode** records startup and crash information. The **Performance overlay** can be Off, Compact or Full. Available readings depend on the game, core, and system sensors.


## Change game options

Hold **Start + Coin** in a game and select **Game Options**. Enable it from **Helper → Settings → Advanced settings → Enable game options and service menu** if needed. This also enables the long press of P1 Start for games with Service Mode support. The available switches depend on the ROM and its core. The option handler recognises the factory FinalBurn Alpha, FBNeo and the dedicated CPS-3 core.

**Game Options → Autofire** is available for supported cores even when the game has no DIP switches or service menu. Choose **Off**, **Hold** or **Toggle** for each button and a speed from 1 to 9. **Hold** repeats while the button is held. **Toggle** starts repeating on one press and stops on the next. **Save and Exit** stores both players' settings for that game. Toggle starts idle each time the game launches.

During play, hold your own **Insert Coin** for about two-thirds of a second (667 ms) and then press an action button to switch it between Off and Hold, or to start or stop an existing Toggle. A six-button indicator appears at the top left for Player 1 or top right for Player 2. The top row represents X/Y/Z and the bottom row A/B/C. Red means autofire is active, and white means it is off. You can tap several buttons during one Coin hold. The indicator disappears on release. With the shortcut active, a short Coin tap gives a credit on release. Holds of 667 ms or more are consumed, even if you press no action button. Save Off and Hold changes with **Game Options → Save and Exit**.

**Reset to default** on the Autofire screen sets all six buttons to Off and speed to 5 for both players in the current game. Apply it with **Save and Exit**.

**Reset to default** on the main Game Options screen clears the current game's DIP switch overrides and resets both players' autofire and button mappings. Apply it with **Save and Exit**. Settings saved inside the arcade game's Service Menu have their own reset controls.

**Game Options → Button remapping** uses the stock control labels for both panels. The top row is **X, Y, Z** and the bottom row is **A, B, C**. Each player can map a physical button to any of the six inputs in the current profile. **Reset to default** restores that profile's mappings for both players in the current game. Apply it with **Save and Exit**. Autofire applies to the physical button before remapping. For a three-button game, map X→A, Y→B, and Z→C and enable autofire only for X, Y, and Z.

## Hardware support

Restart in FEL Mode is available with the verified H3 eMMC patch. If the updater cannot identify your bootloader, follow the recovery instructions for your hardware. A matching, already patched unit skips the bootloader write. [Install and recovery](../installer/INSTRUCTIONS.md)
