"""Generate badge metadata for a CHA game list, with optional per-ROM overrides."""

import argparse
from pathlib import Path
import re


GENRES = {"S": "Shooter", "B": "Beat 'em up", "Z": "Puzzle", "F": "Fighter",
          "P": "Platformer", "R": "Sports"}
SYSTEMS = {"1": "cps1", "2": "cps2"}
SYSTEM_ID = re.compile(r"[a-z0-9_-]{1,23}")
YEAR = re.compile(r"[0-9]{4}")


def read_overrides(path):
    entries = {}
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        if not line or line.startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) != 4:
            raise ValueError(f"Expected four tab-separated columns in {line!r}")
        rom, system, genre, year = fields
        if rom in entries:
            raise ValueError(f"Duplicate override for {rom}")
        entries[rom] = (system, genre, year)
    return entries


def tags_for(game_list, overrides):
    result = {}
    for line_number, line in enumerate(game_list.read_text(encoding="utf-8-sig").splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        fields = line.split(maxsplit=8)
        if len(fields) != 9:
            raise ValueError(f"Invalid game entry on line {line_number}")
        _, system_code, category, year, _, rom, _, _, _ = fields
        system = "megadrive" if rom.startswith("md_") else SYSTEMS.get(system_code)
        tag = overrides.get(rom, (system, GENRES.get(category), year))
        system, genre, year = tag
        if not system or not SYSTEM_ID.fullmatch(system) or not genre or not YEAR.fullmatch(year):
            raise ValueError(f"Add a valid override for {rom} on line {line_number}")
        if (len(rom.encode()) >= 160 or len(genre.encode()) >= 64
                or any(ord(char) < 32 for char in rom + genre)):
            raise ValueError(f"ROM name or genre is outside the frontend limits on line {line_number}")
        if rom in result and result[rom] != tag:
            raise ValueError(f"Conflicting tags for {rom}")
        result[rom] = tag
    if len(result) > 256:
        raise ValueError("The current frontend build supports up to 256 metadata entries per file")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game_list", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--overrides", type=Path)
    args = parser.parse_args()
    try:
        overrides = read_overrides(args.overrides) if args.overrides else {}
        tags = tags_for(args.game_list, overrides)
        with args.output.open("x", encoding="utf-8", newline="\n") as file:
            file.write("# ROM\tsystem badge\tgenre\tyear\n")
            for rom, tag in tags.items():
                file.write("\t".join((rom, *tag)) + "\n")
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Wrote {len(tags)} tags to {args.output}")


if __name__ == "__main__":
    main()
