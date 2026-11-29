# Build CHA Community Update v14.1.2

Use the extracted upstream Choko v13.3.0 full pack, the CHA-compatible ARM outputs from tools/build-native.sh, and the XInput files from tools/build-xinput.sh. Build optional maintenance files with tools/build-storage.py and supply the factory-tool directory for the compact three-file factory installer.

```sh
python3 tools/build-v14.py \
  --upstream /path/to/Choko-Hack-v13.3.0-Full-Pack \
  --native build --xinput build/xinput-root \
  --storage build/storage --factory-tools build/factory-tools \
  build/CHA-Community-Update-v14.1.2.zip
```

Run the shell suites in tests and test the full installer on supported hardware. The release ZIP includes separate factory and USB paths, checksums are published alongside it, and users provide their own game files. See THIRD-PARTY.md for source and redistribution notices.
