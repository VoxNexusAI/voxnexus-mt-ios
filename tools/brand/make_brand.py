#!/usr/bin/env python3
"""Generates the app's brand resources, with the logo geometry of the Android app (voxnexus-mt-android).

* App/Resources/Fonts/song_serif.otf   Noto Serif CJK SC Regular (SIL Open Font License), cut down to the
                                       characters of the UI strings (App/Resources/Localizable.xcstrings).
                                       Rerun after editing the strings.
* App/Assets.xcassets/Mark.imageset    the logo: two pages leaning apart like an open book, the source language
                                       on the first (wen, "writing"), the target language on the second (A), and
                                       an arrow rising out of the fold. Colours of the Song painting "A Thousand Li
                                       of Rivers and Mountains": azurite and malachite. The letters are Noto Serif
                                       CJK SC Bold.
* App/Assets.xcassets/AppIcon.appiconset   1024 px app icon: default, dark and tinted; for the Mac app the
                                       default on the rounded square of the macOS icon grid, 16 to 1024 px

  python tools/brand/make_brand.py --serif /path/NotoSerifCJK-Regular.ttc#2 --bold /path/NotoSerifCJK-Bold.ttc#2
  python tools/brand/make_brand.py --check      # CI: the font covers the strings

Needs fonttools, skia-pathops and matplotlib (with Pillow).
"""

import argparse
import json
import math
import sys
from pathlib import Path

import pathops
from fontTools import subset
from fontTools.pens.basePen import decomposeQuadraticSegment, decomposeSuperBezierSegment
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.recordingPen import RecordingPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTCollection, TTFont

ROOT = Path(__file__).resolve().parents[2]
STRINGS = ROOT / "App" / "Resources" / "Localizable.xcstrings"
FONT = ROOT / "App" / "Resources" / "Fonts" / "song_serif.otf"
ASSETS = ROOT / "App" / "Assets.xcassets"

PAPER = "#FCFAF5"               # light page and icon background
GLYPH_COLOUR = "#FFFFFF"
FIRST_COLOUR = "#2F6DB5"        # azurite
SECOND_COLOUR = "#1FA392"       # malachite
VIEWPORT = 100.0
ICON = 1024
ICON_REACH = 0.36               # farthest point of the mark from the icon centre, as a share of the icon width
MAC_BODY = 824                  # macOS icon grid: an 824 px rounded square in the middle of the 1024 px canvas
MAC_RADIUS = 185
MAC_SIZES = (16, 32, 128, 256, 512)     # points; each at 1x and 2x
# punctuation used by the strings besides ASCII: middle dot, ellipsis, dashes, CJK punctuation
EXTRA = ("\u00b7\u2026\u2014\u2013\u201c\u201d\u2018\u2019\u00a0"
         "\uff0c\u3002\uff1a\uff1b\uff08\uff09\u3001\uff1f\uff01\u300a\u300b\u300c\u300d")


# ---------------------------------------------------------------------------------------------
# font subset

def load_face(spec):
    """'path.ttc#2' or 'path.otf' -> TTFont."""
    path, _, index = spec.partition("#")
    if path.endswith(".ttc"):
        return TTCollection(path, lazy=False).fonts[int(index or 0)]
    return TTFont(path)


def catalog_values(node):
    """Every string value in a node of the string catalog (string units and their variations)."""
    if isinstance(node, dict):
        unit = node.get("stringUnit")
        if isinstance(unit, dict) and "value" in unit:
            yield unit["value"]
        for key, value in node.items():
            if key != "stringUnit":
                yield from catalog_values(value)


def ui_characters():
    chars = set(chr(c) for c in range(0x20, 0x7F)) | set(EXTRA)
    catalog = json.loads(STRINGS.read_text(encoding="utf-8"))
    for value in catalog_values(catalog["strings"]):
        chars |= set(value)
    return {c for c in chars if not c.isspace() or c == " "}


def missing_glyphs(font, chars):
    cmap = font.getBestCmap()
    return sorted(c for c in chars if ord(c) not in cmap and not c.isspace())


def make_serif_subset(face_spec):
    font = load_face(face_spec)
    chars = ui_characters()
    missing = missing_glyphs(font, chars)
    if missing:
        sys.exit(f"the serif font has no glyph for: {''.join(missing)!r}")
    opts = subset.Options()
    opts.name_IDs = ["*"]           # keep the copyright and license records
    opts.name_languages = ["*"]
    opts.layout_features = ["kern", "liga", "palt", "vpal", "locl"]
    opts.hinting = False
    sub = subset.Subsetter(opts)
    sub.populate(unicodes=[ord(c) for c in chars])
    sub.subset(font)
    font.recalcTimestamp = False    # reproducible output
    FONT.parent.mkdir(parents=True, exist_ok=True)
    font.save(FONT)
    print(f"{FONT.relative_to(ROOT)}: {len(chars)} characters, {FONT.stat().st_size // 1024} KB")


def check_font():
    font = TTFont(FONT)
    missing = missing_glyphs(font, ui_characters())
    if missing:
        sys.exit(f"song_serif.otf lacks {''.join(missing)!r}: rerun tools/brand/make_brand.py with --serif")
    print("song_serif.otf covers every character of the UI strings")


# ---------------------------------------------------------------------------------------------
# the mark

def unit(v):
    n = math.hypot(*v)
    return (v[0] / n, v[1] / n)


def rounded_polygon(pts, radii):
    """Convex polygon (clockwise, y down) whose corners are circular arcs of the given radii."""
    corners = []
    for i, cur in enumerate(pts):
        prev, nxt = pts[i - 1], pts[(i + 1) % len(pts)]
        u1 = unit((prev[0] - cur[0], prev[1] - cur[1]))
        u2 = unit((nxt[0] - cur[0], nxt[1] - cur[1]))
        theta = math.acos(max(-1.0, min(1.0, u1[0] * u2[0] + u1[1] * u2[1])))
        r = radii[i]
        d = r / math.tan(theta / 2)
        k = 4 / 3 * math.tan((math.pi - theta) / 4) * r
        a = (cur[0] + u1[0] * d, cur[1] + u1[1] * d)
        b = (cur[0] + u2[0] * d, cur[1] + u2[1] * d)
        corners.append((a, (a[0] - u1[0] * k, a[1] - u1[1] * k), (b[0] - u2[0] * k, b[1] - u2[1] * k), b))
    p = pathops.Path()
    pen = p.getPen()
    pen.moveTo(corners[0][0])
    for i, (a, c1, c2, b) in enumerate(corners):
        if i:
            pen.lineTo(a)
        pen.curveTo(c1, c2, b)
    pen.closePath()
    return p


def copy(path):
    out = pathops.Path()
    path.draw(out.getPen())
    return out


def stroked(path, width, cap=pathops.LineCap.ROUND_CAP):
    out = copy(path)
    out.stroke(width, cap, pathops.LineJoin.ROUND_JOIN, 4)
    out.convertConicsToQuads()      # round caps and joins come out as conics, which boolean ops reject
    return out


def union(*paths):
    out = paths[0]
    for p in paths[1:]:
        out = pathops.op(out, p, pathops.PathOp.UNION)
    return out


def minus(a, b):
    return pathops.op(a, b, pathops.PathOp.DIFFERENCE)


def glyph(font, char, height, centre):
    """The glyph's outline scaled to [height] and centred on [centre] (y down)."""
    gs = font.getGlyphSet()
    g = gs[font.getBestCmap()[ord(char)]]
    bp = BoundsPen(gs)
    g.draw(bp)
    x0, y0, x1, y1 = bp.bounds
    s = height / (y1 - y0)
    out = pathops.Path()
    g.draw(TransformPen(out.getPen(), (s, 0, 0, -s, centre[0] - s * (x0 + x1) / 2, centre[1] + s * (y0 + y1) / 2)))
    return pathops.simplify(out)


def cubic(p, t):
    """Point and unit tangent of the cubic Bezier p at t."""
    u = 1 - t
    pt = tuple(u**3 * p[0][i] + 3 * u * u * t * p[1][i] + 3 * u * t * t * p[2][i] + t**3 * p[3][i] for i in (0, 1))
    d = tuple(3 * u * u * (p[1][i] - p[0][i]) + 6 * u * t * (p[2][i] - p[1][i]) + 3 * t * t * (p[3][i] - p[2][i])
              for i in (0, 1))
    return pt, unit(d)


def polygon(pts):
    p = pathops.Path()
    pen = p.getPen()
    pen.moveTo(pts[0])
    for q in pts[1:]:
        pen.lineTo(q)
    pen.closePath()
    return p


def arrow():
    """A brush-like arrow rising out of the fold: a pointed tail swelling into the shaft, then the head."""
    curve, n = ARROW, 48
    left, right = [], []
    for i in range(n + 1):
        t = i / n
        (x, y), (dx, dy) = cubic(curve, t)
        w = ARROW_SHAFT / 2 * t ** 0.55
        left.append((x - dy * w, y + dx * w))
        right.append((x + dy * w, y - dx * w))
    shaft = polygon(left + right[::-1])
    e, (dx, dy) = cubic(curve, 1.0)
    half, length = ARROW_HEAD
    base = (e[0] - dx * 0.6, e[1] - dy * 0.6)
    head = polygon([(base[0] - dy * half, base[1] + dx * half), (e[0] + dx * length, e[1] + dy * length),
                    (base[0] + dy * half, base[1] - dx * half)])
    return pathops.simplify(union(shaft, head))


# Two pages leaning apart like an open book: the source language on the first, the target language on the
# second, which lies on top; the arrow rises out of the fold towards the second. Design units, y down; the
# shapes are centred in a 100 x 100 box afterwards.
FIRST_PAGE = ((9, 28), (50, 22), (58, 87), (17, 68))
SECOND_PAGE = ((59, 27), (100, 34), (92, 70), (51, 88))
PAGE_RADII = (8, 8, 6, 8)
FOLD_GAP = 1.4
ARROW = ((46.5, 80.0), (45.0, 67.5), (49.0, 59.5), (57.0, 57.0))    # centre line of the shaft
ARROW_SHAFT = 5.6
ARROW_HEAD = (7.0, 9.0)                                             # half width, length
GLYPHS = (("\u6587", 26.0, (31.5, 47.5)), ("A", 23.5, (77.0, 53.0)))   # wen ("writing") and A


def mark_shapes(font):
    first = rounded_polygon(FIRST_PAGE, PAGE_RADII)
    second = rounded_polygon(SECOND_PAGE, (PAGE_RADII[1], PAGE_RADII[0], PAGE_RADII[3], PAGE_RADII[2]))
    first = minus(first, union(second, stroked(second, 2 * FOLD_GAP)))
    pages = union(first, second)
    marks = union(*(glyph(font, c, h, xy) for c, h, xy in GLYPHS), arrow())
    # centre everything in the 100 x 100 box
    x0, y0, x1, y1 = pages.bounds
    dx, dy = VIEWPORT / 2 - (x0 + x1) / 2, VIEWPORT / 2 - (y0 + y1) / 2
    first, second, marks = (moved(p, dx, dy) for p in (first, second, marks))
    return first, second, marks, minus(union(first, second), marks)


def moved(path, dx, dy):
    out = pathops.Path()
    path.draw(TransformPen(out.getPen(), (1, 0, 0, 1, dx, dy)))
    return out


def fmt(v):
    return f"{v:.3f}".rstrip("0").rstrip(".")


def svg_path(path):
    pen = SVGPathPen(None, ntos=fmt)
    path.draw(pen)
    return pen.getCommands()


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, separators=(",", " : ")) + "\n", encoding="utf-8")


def write_mark(shapes):
    first, second, marks, _ = shapes
    body = "".join(f'  <path fill="{colour}" d="{svg_path(p)}"/>\n'
                   for colour, p in ((FIRST_COLOUR, first), (SECOND_COLOUR, second), (GLYPH_COLOUR, marks)))
    d = ASSETS / "Mark.imageset"
    d.mkdir(parents=True, exist_ok=True)
    (d / "Mark.svg").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<!-- Generated by tools/brand/make_brand.py, do not edit. -->\n'
        '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" '
        f'viewBox="0 0 {fmt(VIEWPORT)} {fmt(VIEWPORT)}">\n'
        f'{body}</svg>\n', encoding="utf-8")
    write_json(d / "Contents.json", {
        "images": [{"filename": "Mark.svg", "idiom": "universal"}],
        "info": {"author": "xcode", "version": 1},
        "properties": {"preserves-vector-representation": True},
    })
    print(f"{d.relative_to(ROOT)}/Mark.svg")


def reach(shapes):
    """Distance of the farthest point of the pages from the centre of the viewport."""
    c = VIEWPORT / 2
    rec = RecordingPen()
    union(shapes[0], shapes[1]).draw(rec)
    far, last = 0.0, None
    for op, pts in rec.value:
        if op == "curveTo":
            pts = [cubic((last, *pts), i / 16)[0] for i in range(17)]
        far = max([far] + [math.hypot(x - c, y - c) for x, y in pts])
        last = pts[-1] if pts else last
    return far


def to_mpl(path, scale, offset):
    from matplotlib.path import Path as MPath
    rec = RecordingPen()
    path.draw(rec)
    verts, codes, start = [], [], None
    for op, pts in rec.value:
        pts = [(x * scale + offset, y * scale + offset) for x, y in pts]
        if op == "moveTo":
            start = pts[0]
            verts.append(pts[0])
            codes.append(MPath.MOVETO)
        elif op == "lineTo":
            verts.append(pts[0])
            codes.append(MPath.LINETO)
        elif op == "curveTo":
            for seg in decomposeSuperBezierSegment(pts):
                verts += list(seg)
                codes += [MPath.CURVE4] * 3
        elif op == "qCurveTo":
            for seg in decomposeQuadraticSegment(pts):
                verts += list(seg)
                codes += [MPath.CURVE3] * 2
        elif op == "closePath":
            verts.append(start)
            codes.append(MPath.CLOSEPOLY)
    return MPath(verts, codes)


def render(layers, background, out):
    """Draws (colour, path) layers into an ICON x ICON PNG; background None keeps it transparent."""
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib.patches import PathPatch
    from PIL import Image

    fig = plt.figure(figsize=(ICON / 100, ICON / 100), dpi=100)
    ax = fig.add_axes((0, 0, 1, 1))
    ax.set_xlim(0, ICON)
    ax.set_ylim(ICON, 0)
    ax.axis("off")
    fig.patch.set_alpha(0 if background is None else 1)
    if background is not None:
        fig.patch.set_facecolor(background)
    for colour, path in layers:
        ax.add_patch(PathPatch(path, facecolor=colour, lw=0))
    fig.savefig(out, dpi=100, transparent=background is None)
    plt.close(fig)
    img = Image.open(out)
    img = img.convert("RGB") if background is not None else img.convert("RGBA")   # the default icon has no alpha
    img.save(out, optimize=True)


def write_icons(shapes):
    first, second, marks, cut = shapes
    s = ICON * ICON_REACH / reach(shapes)
    o = ICON / 2 - s * VIEWPORT / 2
    d = ASSETS / "AppIcon.appiconset"
    d.mkdir(parents=True, exist_ok=True)
    colour = [(FIRST_COLOUR, to_mpl(first, s, o)), (SECOND_COLOUR, to_mpl(second, s, o)),
              (GLYPH_COLOUR, to_mpl(marks, s, o))]
    render(colour, PAPER, d / "AppIcon.png")
    render(colour, None, d / "AppIcon-Dark.png")
    render([("#FFFFFF", to_mpl(cut, s, o))], "#000000", d / "AppIcon-Tinted.png")
    mac = write_mac_icons(d)
    image = {"idiom": "universal", "platform": "ios", "size": "1024x1024"}
    write_json(d / "Contents.json", {
        "images": [
            dict(image, filename="AppIcon.png"),
            dict(image, filename="AppIcon-Dark.png", appearances=[{"appearance": "luminosity", "value": "dark"}]),
            dict(image, filename="AppIcon-Tinted.png", appearances=[{"appearance": "luminosity", "value": "tinted"}]),
        ] + mac,
        "info": {"author": "xcode", "version": 1},
    })
    print(f"{d.relative_to(ROOT)}: AppIcon.png, AppIcon-Dark.png, AppIcon-Tinted.png, AppIcon-Mac-*.png")


def write_mac_icons(d):
    """The Mac icon: the default icon on the rounded square of the macOS grid, transparent around it, in every size
    the asset catalog asks for. Returns the catalog entries."""
    from PIL import Image, ImageDraw, ImageFilter

    body = Image.open(d / "AppIcon.png").convert("RGBA").resize((MAC_BODY, MAC_BODY), Image.LANCZOS)
    mask = Image.new("L", (MAC_BODY, MAC_BODY), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, MAC_BODY - 1, MAC_BODY - 1), radius=MAC_RADIUS, fill=255)
    offset = (ICON - MAC_BODY) // 2
    # a soft shadow below the square, as macOS icons have, so the paper-white square stands out on light windows
    shade = Image.new("L", (ICON, ICON), 0)
    shade.paste(mask.point(lambda v: v * 0.3), (offset, offset + 10))
    icon = Image.new("RGBA", (ICON, ICON), (0, 0, 0, 0))
    icon.putalpha(shade.filter(ImageFilter.GaussianBlur(14)))
    icon.paste(body, (offset, offset), mask)
    entries, written = [], set()
    for points in MAC_SIZES:
        for scale in (1, 2):
            px = points * scale
            name = f"AppIcon-Mac-{px}.png"
            if px not in written:
                (icon if px == ICON else icon.resize((px, px), Image.LANCZOS)).save(d / name, optimize=True)
                written.add(px)
            entries.append({"idiom": "mac", "scale": f"{scale}x", "size": f"{points}x{points}", "filename": name})
    return entries


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--serif", help="Noto Serif CJK SC Regular, as path.otf or path.ttc#index (Debian: "
                                   "/usr/share/fonts/opentype/noto/NotoSerifCJK-Regular.ttc#2)")
    p.add_argument("--bold", help="Noto Serif CJK SC Bold for the letters of the logo (Debian: "
                                  "/usr/share/fonts/opentype/noto/NotoSerifCJK-Bold.ttc#2)")
    p.add_argument("--check", action="store_true", help="only check that the font covers the UI strings")
    a = p.parse_args()
    if a.check:
        check_font()
        return
    if not a.serif or not a.bold:
        sys.exit("--serif and --bold are required")
    make_serif_subset(a.serif)
    shapes = mark_shapes(load_face(a.bold))
    write_mark(shapes)
    write_icons(shapes)


if __name__ == "__main__":
    main()
