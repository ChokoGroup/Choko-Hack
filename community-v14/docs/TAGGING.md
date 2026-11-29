# Game tags and system badges

The badge loader matches the ROM field in the active `games.txt` exactly. The metadata file has four tab-separated fields:

| Field | Example |
|---|---|
| ROM key | `sfiii3.zip` or `md_sonic` |
| System badge ID | `cps3` or `megadrive` |
| Genre | `Fighter`, `Platformer`, or `RPG` |
| Year | `1999` |

From the repo, generate metadata for your own list:

```sh
python3 tools/tag-games.py /path/to/games.txt metadata.tsv --overrides examples/game-tags.tsv
```

The tool uses stock genre and CPS system fields as a starting point. Legacy lists often reused the CPS‑II code for unrelated hardware. Add overrides to label Neo Geo, CPS‑III, Cave, Irem, Konami, Sega System 16, and other entries correctly. Override keys should match those in your own list. The example shows the format. A missing override for an unknown legacy tag is reported with the line number. The current renderer supports up to 256 rows per metadata file. A selector can set `CHA_METADATA_FILE` to a list-specific metadata file before launching the frontend.

Use `arcade-classic` or `console-classic` as a system badge ID when there is no dedicated badge for the hardware. Assign the appropriate ID in the metadata override for that ROM.

The v14 installer and USB updater install the PNGs from [assets/system-badges](../assets/system-badges). To regenerate them, use the exact stock CP2 tile from your CHA and a local copy of the Arial Black font:

```sh
python3 tools/make-badges.py /path/to/CP2.png /path/to/ariblk.ttf build/badges
```

The installer places the badges in `/opt/capcom/cha-metadata/systems/`. For a local override, use `CHA_BADGE_DIR`. The stock CPS‑I and CPS‑II art stay on the unit. The main letters use the stock solid fill blue and leave a little space at the rounded corners. The generator keeps the corrected CPS‑III numeral shape.

Select **Genre** in Game Selection Order to use the tag when grouping titles. P2 Left/Right jumps to a genre. The native carousel handles the new tile's music and honors the scroll sound setting.
