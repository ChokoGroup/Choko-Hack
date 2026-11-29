# CHA controller shortcuts

P1 and P2 are the left and right CHA panels. Coin means the panel’s **Insert Coin** button. A and D refer to the printed letters on the panel.

| Where | Buttons | Action |
|---|---|---|
| At boot | Hold **P1 Start + Coin** | Open the Helper immediately. Menu input and the countdown start on release. |
| At boot | Hold **P2 Start + Coin** | Open the games list, even if normal boot skips it |
| At boot | Hold **P1 A + B + C** | Open the update confirmation from a USB stick with `CHA_MOD` at its root |
| In a game | **Start + Coin** on one player | Open the in-game menu. Set the delay to 50, 150, 300, or 500 ms in Advanced settings. |
| In a game | Hold **P1 Start + Coin + D** for 0.5 seconds | Quit the game |
| In a game | Hold **P1 Start + Coin + A** for 0.5 seconds | Restart the game |
| In a game | Hold **P1 Start** by itself | Open Service Mode when enabled and supported. The hold is measured in game frames. |
| In a game | Hold **Coin** for about two-thirds of a second (667 ms), then press an action button on the same panel | Switch that button between Off and Hold, or start or stop its existing Toggle mode. Coin holds of 667 ms or more are consumed. Short taps insert a credit on release. |
| Carousel | **P1 Down + Left**, then an action button | Open the Choko game-list switcher when at least two supported lists are available. |
| Carousel in Genre order | **P2 Left / Right** | Jump to the previous or next genre |
| Arcade mode | Hold **Start + Coin** on both panels for 2 seconds | Restart the CHA |
| Arcade mode | Hold **Start + D** on both panels for 2 seconds | Safe restart |
| Arcade mode | Hold **Coin + D** on both panels for 2 seconds | Safe shutdown |
| Arcade mode | Hold **Start + Coin + D** on both panels for 2 seconds | Open the Restart in FEL Mode confirmation |

Release the buttons after a shortcut. The three-button game shortcuts use P1 alone. During USB joystick mode the controls are for the PC. For the PC button mapping and **Swap USB player 1 / 2**, see [USB XInput](XINPUT.md).

The FEL chord opens a confirmation. Software FEL requires the verified bootloader patch. The combined factory installer and the USB upgrade apply it on supported units. For game settings, the in-game **Game Options** entry displays any DIP or other options the active core exposes. The Advanced setting **Enable game options and service menu** controls this access and the Hold P1 Start shortcut.

This list is also on the CHA under **Helper → System shortcuts**.

Hold all three P1 action buttons while powering on. The confirmation appears while the buttons are held, and accepts input after they are released. With no supported USB update, the CHA continues normal startup. The shortcut is available once this version of Choko is installed.
