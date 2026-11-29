"""Select the 16 original CHA entries from an owner's existing games.txt."""

import argparse
from pathlib import Path


ORIGINAL = (
    "1944", "avsp", "armwar", "captcomm", "csclub", "cybots", "dstlku", "ecofghtru",
    "ffight", "ghouls", "gigawing", "megaman", "progear", "sf2hf", "strider", "spf2t",
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game_list", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    selected = {}
    keys = {name + ".zip" for name in ORIGINAL}
    try:
        for line in args.game_list.read_text(encoding="utf-8-sig").splitlines():
            if not line.strip() or line.startswith("#"):
                continue
            fields = line.split(maxsplit=8)
            if len(fields) != 9:
                raise ValueError("Unexpected games.txt entry")
            rom = fields[5]
            if rom in keys:
                if rom in selected:
                    raise ValueError(f"Duplicate entry for {rom}")
                selected[rom] = line
        if keys - selected.keys():
            raise ValueError("Missing stock entries: " + ", ".join(sorted(keys - selected.keys())))
        with args.output.open("x", encoding="utf-8", newline="\n") as file:
            for name in ORIGINAL:
                file.write(selected[name + ".zip"] + "\n")
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Wrote the original 16-game list to {args.output}")


if __name__ == "__main__":
    main()
