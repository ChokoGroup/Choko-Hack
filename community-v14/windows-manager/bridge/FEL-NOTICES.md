# Windows FEL tool sources

The Windows manager launches a separate `sunxi-fel.exe` program and its `libusb-1.0.dll`. The warm-FEL patch accepts the exact H3 SCTLR value used by the CHA Helper software restart. The upstream checks remain in place for other CPU states.

| Component | Source |
| --- | --- |
| sunxi-tools, commit `34dfa20f8284273085666436e4cac09af19646c8` | [Source archive](https://codeload.github.com/linux-sunxi/sunxi-tools/tar.gz/34dfa20f8284273085666436e4cac09af19646c8) |
| libusb 1.0.27 | [Source](https://codeload.github.com/libusb/libusb/tar.gz/refs/tags/v1.0.27) · [MinGW binaries](https://github.com/libusb/libusb/releases/tag/v1.0.27) |
| zlib 1.3.1 | [Source](https://codeload.github.com/madler/zlib/tar.gz/refs/tags/v1.3.1) |
| DTC 1.7.2, libfdt | [Source](https://codeload.github.com/dgibson/dtc/tar.gz/refs/tags/v1.7.2) |

The [FEL source kit](https://github.com/musicbotlab/CHA-Community-Update/releases/download/v14.1.0-rc.1/CHA-Windows-FEL-beta.4-source.zip) includes the archives and their upstream notices, the warm-FEL patch and the Windows build script. Extract it and pass its folder to `build-fel.ps1 -SourceDirectory`. Use `-CompilerDirectory` to point at the w64devkit `bin` folder containing the 32-bit MinGW compiler and `patch.exe`. Pass the built tools to the app's `build.ps1 -FelToolsDirectory`.
