"""Store page art: in-engine key art with the wordmark over it, at each store's sizes.

    python3 tools/store_art.py capture [-p PORT] [names...]   poses and captures the running debug game
    python3 tools/store_art.py compose [names...]             composites store/<store>/<name>.png

Capture needs the game running from the editor (debug build: the Automation Bridge and the
`third_angle.pose` command in main/main.script). Each art is drawn at twice its size, in tiles
small enough for the window, and stitched into store/raw/; compose scales it down and draws the
wordmark. Icons and the transparent logo need no capture."""
import argparse
import json
import math
import pathlib
import subprocess
import sys
import time
import urllib.request
import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import make_icons  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "store"
RAW = OUT / "raw"
SCULPTURE = ROOT / "tools" / "store_art" / "initials.lua"
FONT = ROOT / "assets" / "fonts" / "Outfit-Bold.ttf"
TITLE = "Third Angle"
INK, ACCENT = (33, 33, 38), (237, 84, 69)
TILE = (233, 231, 227)
ROOM = (204, 202, 198)
MAX_WINDOW = (1400, 780)
SUPERSAMPLE = 2
MARK_EM, MARK_GAP = 2, 0.35

# Each art: its size, where the board sits (camera insets, as fractions of the frame), the camera,
# and the wordmark: (centre x, centre y, font size), fractions of width, height and height, laid
# out as a row (mark beside the title) or a stack (mark above it).
POSE = {"yaw": 35, "pitch": -26, "zoom": 1}
WIDE = {"insets": {"left": 0.46, "right": 0.02, "top": 0.06, "bottom": 0.06}}
TALL = {"insets": {"left": 0.04, "right": 0.04, "top": 0.36, "bottom": 0.04}}
ARTS = {
    "steam/header_capsule": ((920, 430), WIDE, ("row", 0.25, 0.5, 0.1)),
    "steam/small_capsule": ((462, 174), {"insets": {"left": 0.62, "right": 0.0, "top": 0.02, "bottom": 0.02}},
                            ("stack", 0.3, 0.5, 0.27)),
    "steam/main_capsule": ((1232, 706), WIDE, ("row", 0.25, 0.5, 0.09)),
    "steam/vertical_capsule": ((748, 896), TALL, ("stack", 0.5, 0.17, 0.075)),
    "steam/library_capsule": ((600, 900), TALL, ("stack", 0.5, 0.17, 0.065)),
    "steam/library_header": ((920, 430), WIDE, ("row", 0.25, 0.5, 0.1)),
    "steam/library_hero": ((3840, 1240), {"insets": {"left": 0.3, "right": 0.3, "top": 0.08, "bottom": 0.08}}, None),
    "steam/page_background": ((1438, 810), {"insets": {"left": 0.5, "right": 0.0, "top": 0.1, "bottom": 0.1}}, None),
    "itch/cover": ((1260, 1000), {"insets": {"left": 0.06, "right": 0.06, "top": 0.3, "bottom": 0.04}},
                   ("row", 0.5, 0.15, 0.085)),
    "itch/banner": ((1920, 600), {"insets": {"left": 0.5, "right": 0.06, "top": 0.06, "bottom": 0.06}},
                    ("row", 0.27, 0.5, 0.13)),
    "google_play/feature_graphic": ((1024, 500), WIDE, ("row", 0.25, 0.5, 0.1)),
}
ICONS = {"apple/app_icon": 1024, "google_play/app_icon": 512, "steam/community_icon": 184}
LOGO = ("steam/library_logo", (1280, 720))
BACKGROUND = ("itch/background", 97)
FADED = {"steam/page_background": 0.55}


def bridgeCall(port, method, path, body=None, params=""):
    url = f"http://127.0.0.1:{port}/automation-bridge/v2/{path}{params}"
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=10) as res:
        reply = json.load(res)
    if not reply.get("ok"):
        raise RuntimeError(f"{method} {path}: {reply.get('error')}")
    return reply["data"]


def findPort():
    """The port of a running dmengine that answers the bridge's health check."""
    listing = subprocess.run(["ss", "-ltnpH"], capture_output=True, text=True).stdout
    for line in listing.splitlines():
        pid = line.partition("pid=")[2].partition(",")[0]
        if not pid or "dmengine" not in str(pathlib.Path(f"/proc/{pid}/exe").resolve()):
            continue
        port = line.split()[3].rsplit(":", 1)[1]
        try:
            bridgeCall(port, "GET", "health")
            return port
        except Exception:
            continue
    sys.exit("no running game with the Automation Bridge found; run it from the editor or pass -p")


def tiling(size):
    """The tile grid and tile size that draw the art at SUPERSAMPLE times its size in windows
    that fit on the screen."""
    w, h = size[0] * SUPERSAMPLE, size[1] * SUPERSAMPLE
    n = max(1, math.ceil(max(w / MAX_WINDOW[0], h / MAX_WINDOW[1])))
    return n, (math.ceil(w / n), math.ceil(h / n))


def backbuffer(port, want):
    """Waits for the backbuffer to settle near want and returns its size."""
    got = None
    for _ in range(40):
        size = bridgeCall(port, "GET", "screen")["backbuffer"]
        size = size["width"], size["height"]
        if size == got or abs(size[0] - want[0]) <= 2 and abs(size[1] - want[1]) <= 2:
            return size
        got = size
        time.sleep(0.1)
    return got


def resizeWindow(port, w, h):
    """Sizes the backbuffer to w by h and returns the size it reached, which may be a pixel off.
    The bridge sizes the window in units that may differ from backbuffer pixels (display
    scaling), so a first request measures the ratio and a second corrects for it."""
    request = w, h
    for _ in range(3):
        bridgeCall(port, "PUT", "screen", {"width": request[0], "height": request[1]})
        got = backbuffer(port, (w, h))
        if abs(got[0] - w) <= 2 and abs(got[1] - h) <= 2:
            return got
        request = round(request[0] * w / got[0]), round(request[1] * h / got[1])
    sys.exit(f"the window did not reach {w}x{h} (got {got[0]}x{got[1]}); lower MAX_WINDOW")


def command(port, name, data):
    """Runs a named Lua command registered in the game and waits for it."""
    accepted = bridgeCall(port, "POST", "commands", {"name": name, "data": json.dumps(data), "timeout_ms": 10000})
    command_id = accepted.get("id", accepted.get("command_id"))
    for _ in range(200):
        status = bridgeCall(port, "GET", "commands", params=f"?id={command_id}")
        if status.get("state") == "completed":
            return
        if status.get("state") in ("failed", "cancelled", "timed_out"):
            raise RuntimeError(f"{name} {status.get('state')}: {status.get('error')}")
        time.sleep(0.05)


def pose(port, spec):
    command(port, "third_angle.pose", dict(POSE, **spec, source=SCULPTURE.read_text()))


def screenshot(port, after_frames=20):
    receipt = bridgeCall(port, "GET", "screenshot", params=f"?after_frames={after_frames}")
    capture = receipt["capture_id"]
    for _ in range(400):
        status = bridgeCall(port, "GET", "screenshot/status", params=f"?capture_id={capture}")
        if status["state"] == "complete":
            return Image.open(status["path"]).convert("RGB")
        if status["state"] == "failed":
            raise RuntimeError(f"screenshot failed: {status.get('failure_reason')}")
        time.sleep(0.05)
    raise RuntimeError("screenshot timed out")


def capture(port, names):
    RAW.mkdir(parents=True, exist_ok=True)
    for name in names:
        size, spec, _ = ARTS[name]
        n, tile = tiling(size)
        tw, th = resizeWindow(port, *tile)
        whole = Image.new("RGB", (n * tw, n * th))
        for i in range(n):
            for j in range(n):
                pose(port, dict(spec, tile={"n": n, "i": i, "j": j}))
                whole.paste(screenshot(port), (i * tw, (n - 1 - j) * th))
        path = RAW / (name.replace("/", "-") + ".png")
        whole.save(path)
        print(f"{name}: {n}x{n} tiles of {tw}x{th} -> {path.relative_to(ROOT)}")
    resizeWindow(port, 1280, 720)


def tinted(mask, rgb):
    layer = Image.new("RGBA", mask.size, rgb + (0,))
    layer.putalpha(mask.getchannel("A"))
    return layer


def markAt(height):
    ss = max(4, -(-height * 2 // make_icons.SIZE))
    ink, accent = make_icons.draw_mark(ss)
    size = (height * 2, height)
    mark = tinted(ink.resize(size, Image.LANCZOS), INK)
    mark.alpha_composite(tinted(accent.resize(size, Image.LANCZOS), ACCENT))
    return mark


def wordmark(em, layout):
    """The mark and the title as one transparent image, em being the title's font size: in a row
    as on the main menu (the mark one em tall, the title beside it), or stacked."""
    font = ImageFont.truetype(str(FONT), em)
    x0, _, x1, descent = font.getbbox(TITLE, anchor="ls")
    cap = -font.getbbox("H", anchor="ls")[1]
    text_w = x1 - x0
    if layout == "row":
        mark = markAt(em)
        baseline = (em + cap) // 2
        pad = max(0, baseline + descent - em)
        w, h = round(em * (MARK_EM + MARK_GAP)) + text_w, em + 2 * pad
        img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        img.alpha_composite(mark, (0, pad))
        ImageDraw.Draw(img).text((round(em * (MARK_EM + MARK_GAP)) - x0, pad + baseline), TITLE, font=font, fill=INK,
                                 anchor="ls")
        return img
    mark = markAt(round(em * 1.6))
    baseline = mark.height + round(em * 0.45) + cap
    w, h = max(mark.width, text_w), baseline + descent
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    img.alpha_composite(mark, ((w - mark.width) // 2, 0))
    ImageDraw.Draw(img).text(((w - text_w) // 2 - x0, baseline), TITLE, font=font, fill=INK, anchor="ls")
    return img


def placeWordmark(img, logo):
    layout, cx, cy, em = logo
    mark = wordmark(round(em * img.height), layout)
    img.alpha_composite(mark, (round(cx * img.width - mark.width / 2), round(cy * img.height - mark.height / 2)))


def save(img, name):
    path = OUT / f"{name}.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    if img.getextrema()[3][0] == 255:
        img = img.convert("RGB")
    img.save(path)
    print(f"{path.relative_to(ROOT)}  {img.width}x{img.height}")


def composeArt(name):
    size, _, logo = ARTS[name]
    raw = RAW / (name.replace("/", "-") + ".png")
    if not raw.exists():
        print(f"{name}: no capture in {raw.relative_to(ROOT)}; run capture first")
        return
    img = Image.open(raw).convert("RGBA").resize(size, Image.LANCZOS)
    if name in FADED:
        img = Image.blend(img, Image.new("RGBA", size, ROOM + (255,)), FADED[name])
    if logo:
        placeWordmark(img, logo)
    save(img, name)


def icon(side):
    """The app icon, full bleed and opaque: stores mask the corners themselves."""
    img = Image.new("RGBA", (side, side), TILE + (255,))
    mark = markAt(round(side * 0.42))
    img.alpha_composite(mark, ((side - mark.width) // 2, (side - mark.height) // 2))
    return img


def background(cell):
    """A seamless tile of the room's isometric lattice (materials/background.fp), two periods each
    way: vertical lines `cell` pixels apart and lines at 30 and 150 degrees through their joints."""
    w, h = 4 * cell, round(4 * cell / math.sqrt(3))
    y, x = np.mgrid[0:h, 0:w] + 0.5
    along = np.stack((x, 0.5 * x + 0.866 * y, -0.5 * x + 0.866 * y)) / cell
    d = (np.abs((along + 0.5) % 1 - 0.5) * cell).min(axis=0)
    lines = np.clip(1.25 - d, 0, 1)[..., None] * 0.22
    rgb = np.array(ROOM) * (1 - lines) + 153 * lines
    return Image.fromarray(rgb.round().astype(np.uint8)).convert("RGBA")


def compose(names):
    for name in names:
        if name in ARTS:
            composeArt(name)
        elif name in ICONS:
            save(icon(ICONS[name]), name)
        elif name == LOGO[0]:
            w, h = LOGO[1]
            img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
            mark = wordmark(round(w * 0.9 / 7.7), "row")
            img.alpha_composite(mark, ((w - mark.width) // 2, (h - mark.height) // 2))
            save(img, name)
        elif name == BACKGROUND[0]:
            save(background(BACKGROUND[1]), name)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("step", choices=("capture", "compose"))
    parser.add_argument("-p", "--port")
    parser.add_argument("names", nargs="*")
    args = parser.parse_args()
    if args.step == "capture":
        capture(args.port or findPort(), args.names or list(ARTS))
    else:
        compose(args.names or [*ARTS, *ICONS, LOGO[0], BACKGROUND[0]])


if __name__ == "__main__":
    main()
