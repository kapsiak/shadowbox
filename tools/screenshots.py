"""Store screenshots: real screens staged in the running debug game and captured as is.

    python3 tools/screenshots.py [-p PORT] [-s desktop,apple,google_play] [shots...]

Writes store/screenshots/<set>/<nn>_<shot>.png. Each screen is staged through the bridge
command `third_angle.stage` (main/stage.lua): levels mid-solve, a rule card, the level select,
the menu. Phone sets force the touch interface at a phone's interface scale. The window must
fit on the screen: set the display to 100% scaling first, or shots come out smaller and are
scaled up."""
import argparse
import sys
import pathlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import store_art  # noqa: E402
from PIL import Image  # noqa: E402

OUT = store_art.OUT / "screenshots"
MAX_WINDOW = (2400, 1340)
PHONE_WIDTH_PT = 400

SHOTS = [
    ("menu", {"to": "menu"}),
    ("towers", {"to": "play", "level": "towers/spiral", "placed": 4}),
    ("glass", {"to": "play", "level": "glass/stained_glass", "placed": 4}),
    ("counting", {"to": "play", "level": "ledger/counting_house", "placed": 4}),
    ("overhead", {"to": "play", "level": "overhead/lock", "placed": 3}),
    ("parity", {"to": "play", "level": "parity/yoke", "placed": 2}),
    ("cathedral", {"to": "play", "level": "cathedral/arcade", "placed": 3}),
    ("rule_card", {"to": "play", "level": "glass/pane", "placed": 0, "card": "glass"}),
    ("chapters", {"to": "select"}, 150),
    ("chapter", {"to": "select", "chapter": "glass"}, 150),
]
SETS = {
    "desktop": ((1920, 1080), False),
    "apple": ((1290, 2796), True),
    "google_play": ((1080, 1920), True),
}


def windowFor(size):
    w, h = size
    scale = min(MAX_WINDOW[0] / w, MAX_WINDOW[1] / h, 1)
    return round(w * scale), round(h * scale)


def capture(port, set_name, shots):
    size, touch = SETS[set_name]
    w, h = store_art.resizeWindow(port, *windowFor(size))
    folder = OUT / set_name
    folder.mkdir(parents=True, exist_ok=True)
    for n, (name, stage, *wait) in enumerate(SHOTS, 1):
        if shots and name not in shots:
            continue
        stage = dict(stage, touch=True, scale=w / PHONE_WIDTH_PT) if touch else stage
        store_art.command(port, "third_angle.stage", stage)
        img = store_art.screenshot(port, wait[0] if wait else 60)
        if img.size != size:
            img = img.resize(size, Image.LANCZOS)
        path = folder / f"{n:02d}_{name}.png"
        img.save(path)
        print(f"{path.relative_to(store_art.ROOT)}  from {w}x{h}")
    store_art.command(port, "third_angle.stage", {"to": "menu"})


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("-p", "--port")
    parser.add_argument("-s", "--sets", default=",".join(SETS))
    parser.add_argument("shots", nargs="*")
    args = parser.parse_args()
    port = args.port or store_art.findPort()
    for set_name in args.sets.split(","):
        capture(port, set_name, args.shots)
    store_art.resizeWindow(port, 1280, 720)


if __name__ == "__main__":
    main()
