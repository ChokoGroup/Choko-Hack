# Community CHA update for review

I’ve been working on a community update against Choko Hack v13.3.0 and the CHA 1.71 frontend. It adds a reorganized Helper, automatic USB joystick mode with optional two-player Windows XInput, quick boot and gameplay shortcuts, genre navigation, extensible system badges and game tagging, Game Options and service input, on-demand diagnostics, and per-game emulator routing. It also includes a provisioned Reboot into FEL option for the verified internal H3 bootloader layout.

The working unit has been tested extensively. Windows recognized two independent XInput controllers with its built-in driver during both automatic and manual joystick mode on the development CHA. I’m preparing a Choko-discoverable USB update for other owners. The read-only compatibility checker and offline FEL delta validation are ready for review. Live apply/undo and a first install on an ordinary upstream unit are still pending.

The project source contains no game ROMs, soundtrack files, or personal library. The badge generator uses the owner's existing CHA artwork template, and tags are built from that owner's game list.

Would you prefer reviewing this as a separate companion project, or would it be useful to split it into a series of smaller pull requests? I’d especially welcome review of the startup integration, the badge and tagging format, and the bootloader recovery design before any writable package is offered.
