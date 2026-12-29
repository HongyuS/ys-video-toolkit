#!/usr/bin/env python3
"""Generate the SVG layers of the Celestia app icon (Liquid Glass / Icon Composer).

The scene is redrawn from the in-game view of the Celestia tower inside its rotunda:

* One pinhole camera, fitted to the reference screenshot (see ``fit_camera.py``):
  vertical FOV ~45 deg, pitch 41.7 deg, tower axis 10 units in front of the lens.
* The tower is a stack of coaxial frustums whose heights/radii were solved from the
  screenshot silhouette, then projected with that camera, so its perspective matches.
* The crest is measured point by point on the screenshot (see ``measure_crest.py``).
* The hall is reduced to a dark wall, faint tier ledges, a soft oculus and lamp glows.

Usage:  uv run generate_icon.py [--out DIR]
        (default DIR = ../../Resources/Celestia.icon/Assets)
``icon.json`` inside the .icon bundle (groups, glass, shadows) is maintained by hand.
"""
import argparse
import math
import random
from pathlib import Path

import numpy as np

DEFAULT_OUT = Path(__file__).resolve().parents[2] / "Resources" / "Celestia.icon" / "Assets"
SIZE = 1024

# ---------------------------------------------------------------- camera (fitted)
CAM = np.array([0.0, -10.0, 0.0])
PITCH = math.radians(41.7)
FOCAL = 1236.0
FWD = np.array([0.0, math.cos(PITCH), math.sin(PITCH)])
UP = np.array([0.0, -math.sin(PITCH), math.cos(PITCH)])
RIGHT = np.array([1.0, 0.0, 0.0])


def proj(p):
    p = np.atleast_2d(np.asarray(p, float))
    d = p - CAM
    zc = d @ FWD
    assert (zc > 0.5).all(), "point behind camera"
    return np.stack([SIZE / 2 + FOCAL * (d @ RIGHT) / zc, SIZE / 2 - FOCAL * (d @ UP) / zc], 1)


def depth(p):
    return float((np.asarray(p, float) - CAM) @ FWD)


def circle(r, z, n=240):
    a = np.linspace(0, 2 * math.pi, n, endpoint=False)
    return np.stack([r * np.cos(a), r * np.sin(a), np.full_like(a, z)], 1)


def hull(pts):
    pts = sorted(map(tuple, np.round(pts, 2)))
    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lo, hi = [], []
    for p in pts:
        while len(lo) >= 2 and cross(lo[-2], lo[-1], p) <= 0:
            lo.pop()
        lo.append(p)
    for p in reversed(pts):
        while len(hi) >= 2 and cross(hi[-2], hi[-1], p) <= 0:
            hi.pop()
        hi.append(p)
    return np.array(lo[:-1] + hi[:-1])


def d_poly(xy):
    return "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in xy) + " Z"


def mix(c1, c2, t):
    a = [int(c1[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(c2[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{round(x + (y - x) * t):02X}" for x, y in zip(a, b, strict=True))


class Doc:
    def __init__(self):
        self.defs, self.body, self.n = [], [], 0

    def gid(self):
        self.n += 1
        return f"g{self.n}"

    def hgrad(self, xy, stops):
        g = self.gid()
        x0, x1 = xy[:, 0].min(), xy[:, 0].max()
        s = "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops)
        self.defs.append(f'<linearGradient id="{g}" gradientUnits="userSpaceOnUse" '
                         f'x1="{x0:.1f}" y1="0" x2="{x1:.1f}" y2="0">{s}</linearGradient>')
        return f"url(#{g})"

    def add(self, s):
        self.body.append(s)

    def path(self, d, fill, extra=""):
        self.body.append(f'<path d="{d}" fill="{fill}"{extra}/>')

    def render(self):
        return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {SIZE} {SIZE}" '
                f'width="{SIZE}" height="{SIZE}">\n<defs>{"".join(self.defs)}</defs>\n'
                + "\n".join(self.body) + "\n</svg>\n")


# ---------------------------------------------------------------- tower
# Back-lit stone: silhouette edges catch warm rim light, the core stays in shadow,
# undersides (facing the camera, away from the light) are darkest. Higher = closer to light.
STONE = ["#F0C79C", "#A2806E", "#7B5E52", "#A2806E", "#F0C79C"]
GOLD = ["#F7C462", "#B57A34", "#8A5524", "#B57A34", "#F7C462"]
RECESS = ["#5E4640", "#3E2D29", "#2F221F", "#3E2D29", "#5E4640"]
UNDER = {"stone": "#4A3934", "gold": "#7A4A20", "recess": "#2A1E1B"}
MATS = {"stone": STONE, "gold": GOLD, "recess": RECESS}
LIGHT = "#FFE6B8"


def lit(colors, z):
    k = min(max((z - 4.0) / 6.5, 0.0), 1.0) * 0.5
    return [(o, mix(c, LIGHT, k * (0.6 if i in (0, 4) else 1.0)))
            for i, (o, c) in enumerate(zip((0, 0.1, 0.5, 0.9, 1), colors, strict=True))]


def frustum(doc, z0, z1, r0, r1, mat, cap=True):
    xy = hull(proj(np.vstack([circle(r0, z0), circle(r1, z1)])))
    bottom = proj(circle(r0, z0))
    fill = doc.hgrad(xy, lit(MATS[mat], (z0 + z1) / 2))
    if z0 > CAM[2]:
        doc.path(d_poly(xy) + " " + d_poly(bottom[::-1]), fill, ' fill-rule="evenodd"')
        if cap:
            doc.path(d_poly(bottom), mix(UNDER[mat], LIGHT, min(max((z0 - 4) / 6.5, 0), 1) * 0.15))
    else:
        doc.path(d_poly(xy), fill)


COL_RING, COL_R = 1.05, 0.10   # colonnade ring radius, column shaft radius


def tower():
    doc = Doc()
    # top -> bottom (camera below: lower parts occlude upper parts)
    for za, zb, ra, rb in ((10.42, 10.56, 0.30, 0.08), (10.21, 10.42, 0.66, 0.30)):
        frustum(doc, za, zb, ra, rb, "stone", cap=False)
    frustum(doc, 10.08, 10.21, 0.78, 0.78, "gold")                 # lantern cornice
    frustum(doc, 8.70, 10.08, 0.62, 0.62, "stone", cap=False)      # lantern drum
    frustum(doc, 8.10, 8.66, 1.55, 1.47, "stone")                  # bulb crown
    frustum(doc, 7.55, 8.10, 1.24, 1.55, "stone", cap=False)       # bulb flare (underside slope)
    frustum(doc, 7.36, 7.55, 1.37, 1.37, "gold")                   # gold ring
    frustum(doc, 7.02, 7.36, 1.24, 1.24, "gold")                   # recessed gold band
    frustum(doc, 6.86, 7.02, 1.31, 1.31, "gold")                   # gold ring
    frustum(doc, 6.30, 6.86, 1.20, 1.20, "stone", cap=False)       # drum
    frustum(doc, 6.15, 6.30, 1.52, 1.52, "gold")                   # balcony slab
    # colonnade: 8 columns on r=1.05, one facing the camera (5 visible, as in the reference;
    # fitted to the screenshot: centre/mid/outer column x offsets 0/84/115 px, tops 662/685/737)
    cols = []
    for k in range(8):
        a = -math.pi / 2 + k * 2 * math.pi / 8
        c = (COL_RING * math.cos(a), COL_RING * math.sin(a))
        cols.append((depth([c[0], c[1], 5.5]), c))
    cols.sort(key=lambda t: -t[0])
    core_d = depth([0, 0, 5.5])

    def column(c):
        def ring(r, z):
            p = circle(r, z, 40)
            p[:, 0] += c[0]
            p[:, 1] += c[1]
            return p
        # Same rule as the frustum stack: the camera is below, so the capital (higher) is drawn
        # first and the shaft (lower) over it. The shaft's top rim then shows as an upward
        # bulge against the capital's visible underside.
        rc = COL_R * 1.3
        xy = hull(proj(np.vstack([ring(rc, 6.0), ring(rc, 6.15)])))
        under = proj(ring(rc, 6.0))
        doc.path(d_poly(xy) + " " + d_poly(under[::-1]), doc.hgrad(xy, lit(GOLD, 6.1)), ' fill-rule="evenodd"')
        doc.path(d_poly(under), mix(UNDER["gold"], LIGHT, 0.12))
        xy = hull(proj(np.vstack([ring(COL_R, 4.85), ring(COL_R, 6.0)])))
        doc.path(d_poly(xy), doc.hgrad(xy, lit(STONE, 5.5)))

    for d, c in cols:
        if d > core_d:
            column(c)
    frustum(doc, 4.85, 6.15, 0.86, 0.86, "recess", cap=False)
    for d, c in cols:
        if d <= core_d:
            column(c)
    frustum(doc, 4.70, 4.85, 1.70, 1.70, "stone")                  # gallery floor rim
    frustum(doc, 3.66, 4.70, 1.80, 1.69, "stone", cap=False)       # upper body
    frustum(doc, 4.18, 4.30, 1.76, 1.75, "recess", cap=False)      # groove
    frustum(doc, 3.55, 3.66, 2.03, 2.03, "gold")                   # ramp lip (ring)
    frustum(doc, 0.0, 3.55, 2.12, 1.96, "stone", cap=False)        # lower body
    return doc.render()


# ---------------------------------------------------------------- crest
# Measured on the reference screenshot (crop origin = screenshot (640,100), see measure_crest.py
# and its gridded crops). The screenshot's crest sits ~4 px right of the tower axis; it is
# centred on the axis here. Crop coords -> icon: x = 512 + (x - 364) * K, y = (y + 100) * K.
K = 1024 / 1125
AXIS = 364.0
# ring = true ellipse fitted to its visible outer edge (ry/rx ~ 0.87 in the screenshot)
RING = dict(cx=364.0, cy=335.0, rx=188.0, ry=164.0, t=14.0)
HORN_TIP = (300.0, 172.0)
HORN_INNER = [(300, 172), (312, 188), (323, 205), (330, 222), (335, 240),      # down to inner spike
              (322, 223), (300, 219), (276, 224), (256, 234), (241, 247),       # underside
              (236, 262), (232, 312), (199, 300)]                                # barb
BLADE_R = [(364, 23), (367, 50), (370, 90), (374, 100), (384, 106), (380, 113),  # spire + collar
           (392, 122), (408, 128), (421, 134), (404, 138), (386, 139), (372, 141),  # guard arm
           (366, 150), (378, 163), (380, 170), (372, 182), (367, 192),          # diamond
           (374, 200), (388, 207), (395, 212), (380, 228), (371, 247), (364, 264)]  # lower point
WING_L = [(38, 349), (62, 344), (96, 336), (100, 343), (103, 351), (116, 347), (128, 345),
          (140, 352), (151, 347), (156, 340), (160, 346), (178, 342), (200, 349), (203, 357),
          (199, 366), (176, 369), (157, 369), (147, 373), (139, 379), (147, 384), (155, 391),
          (141, 396), (118, 396), (101, 389), (97, 378), (99, 360), (93, 366), (72, 367), (56, 362)]


def c2i(pts):
    p = np.asarray(pts, float)
    return np.stack([512 + (p[:, 0] - AXIS) * K, (p[:, 1] + 100) * K], 1)


def mirror_pts(pts):
    return [(2 * AXIS - x, y) for x, y in pts]


def ell(rx, ry, a):
    return RING["cx"] + rx * np.cos(a), RING["cy"] + ry * np.sin(a)


def ell_angle(x, y, rx, ry):
    return math.atan2((y - RING["cy"]) / ry, (x - RING["cx"]) / rx)


def crest():
    doc = Doc()
    rx, ry, t = RING["rx"], RING["ry"], RING["t"]
    # ring: annulus from the left horn tip, around the bottom, to the right horn tip
    a_l = ell_angle(*HORN_TIP, rx, ry)                    # ~ -110 deg (screen coords, y down)
    a_r = math.pi - a_l
    a = np.linspace(a_r - 2 * math.pi, a_l + 2 * math.pi, 240)   # clockwise through the bottom
    outer = np.stack(ell(rx, ry, a), 1)
    inner = np.stack(ell(rx - t, ry - t, a[::-1]), 1)
    ring = np.vstack([outer, inner])

    def horn(side):
        # outer edge follows the ring ellipse from the flank up to the tip, then the measured
        # inner contour (spike + underside + barb) comes back down
        # measured outer edge: leaves the ring around y=300 and swells outward up to the tip
        edge = [(181, 300), (188, 280), (198, 257), (222.7, 218.6), (258.4, 188.4), (283, 177), (301, 166)]
        pts = edge + HORN_INNER[1:]
        return pts if side < 0 else mirror_pts(pts)

    doc.defs.append('<linearGradient id="cg" gradientUnits="userSpaceOnUse" x1="0" y1="110" x2="0" y2="500">'
                    '<stop offset="0" stop-color="#FFE291"/><stop offset="0.45" stop-color="#F3B556"/>'
                    '<stop offset="1" stop-color="#C47A30"/></linearGradient>')
    fill = "url(#cg)"
    shade = '#9A5A1E" fill-opacity="0.30'          # facet away from the light
    doc.path(d_poly(c2i(ring)), fill)
    for side in (-1, 1):
        doc.path(d_poly(c2i(horn(side))), fill)
        w = WING_L if side < 0 else mirror_pts(WING_L)
        doc.path(d_poly(c2i(w)), fill)
    blade = BLADE_R + mirror_pts(BLADE_R[::-1])[1:-1]
    doc.path(d_poly(c2i(blade)), fill)
    # facets: right half of the blade, the underside of each horn, the lower blade of each wing
    doc.path(d_poly(c2i(BLADE_R)), shade)
    for side in (-1, 1):
        f1 = [(301, 166), (335, 240), (322, 223), (300, 219), (290, 198)]
        f2 = [(38, 349), (99, 360), (93, 366), (72, 367), (56, 362)]
        f3 = [(103, 351), (140, 380), (155, 391), (141, 396), (118, 396), (101, 389), (97, 378)]
        for f in (f1, f2, f3):
            doc.path(d_poly(c2i(f if side < 0 else mirror_pts(f))), shade)
    return doc.render()


# ---------------------------------------------------------------- hall
R_WALL = 44.0        # rotunda wall radius (tower axis at the centre)


LIGHT_Z = (41.0, 140.0)   # wall heights over which the top light fades in
LIGHT_STEPS, LIGHT_PEAK = 160, 0.72   # many faint steps -> no visible banding


def oculus():
    """Light from the skylight directly above the tower (the opening itself is out of frame).

    The glow is a stack of translucent regions, each bounded by a projected wall ring (the
    same family of curves as the ledges behind), so its falloff follows the hall's
    perspective: brightest towards the top, fading down the wall. A ring at z >= ~39 lies
    entirely in front of the camera and projects to a closed curve around the zenith.
    """
    doc = Doc()
    z0, z1 = LIGHT_Z
    t = np.linspace(0, 1, LIGHT_STEPS)
    w = np.minimum(t / 0.4, 1.0) ** 2           # ease in: the lower edge of the glow has no seam
    a = w * -math.log(1 - LIGHT_PEAK) / w.sum()  # stacked opacity reaches LIGHT_PEAK at the top
    for ti, ai in zip(t, a, strict=True):
        if ai < 1e-4:
            continue
        z = z0 + (z1 - z0) * ti
        doc.path(d_poly(proj(circle(R_WALL, z, 120))), "#F7D7A6", f' fill-opacity="{ai:.4f}"')
    # shaft falling straight down onto the crest and the top of the tower (behind them)
    doc.defs.append('<radialGradient id="beam" cx="0.5" cy="0.5" r="0.5">'
                    '<stop offset="0" stop-color="#FFE4B4" stop-opacity="0.32"/>'
                    '<stop offset="0.5" stop-color="#E7AE78" stop-opacity="0.11"/>'
                    '<stop offset="1" stop-color="#B07450" stop-opacity="0"/></radialGradient>')
    doc.add('<ellipse cx="512" cy="330" rx="230" ry="430" fill="url(#beam)"/>')
    return doc.render()


def visible_ring(r, z, n=360, min_depth=2.0):
    a = np.linspace(-math.pi / 2, 1.5 * math.pi, n)
    p = np.stack([r * np.cos(a), r * np.sin(a), np.full_like(a, z)], 1)
    return p[(p - CAM) @ FWD > min_depth]


# ledge heights; niches sit between them. The wall keeps rising out of frame, its lamps
# growing sparser and dimmer with height.
TIERS = tuple(19.0 + 10.0 * i for i in range(12))


def lamp_density(z):
    """Fraction of lit niches: full in the lower galleries, thinning out towards the top."""
    return 0.68 - 0.60 * min(max((z - 35.0) / 60.0, 0.0), 1.0)


def lamp_brightness(z):
    return min(1.0, math.exp(-(z - 35.0) / 35.0))


def galleries():
    doc = Doc()
    doc.defs.append('<linearGradient id="wall" x1="0" y1="0" x2="0" y2="1">'
                    '<stop offset="0" stop-color="#2B1E1A"/><stop offset="0.45" stop-color="#231815"/>'
                    '<stop offset="1" stop-color="#130D0C"/></linearGradient>')
    doc.add(f'<rect width="{SIZE}" height="{SIZE}" fill="url(#wall)"/>')
    for z in TIERS[:-1]:
        f = lamp_brightness(z)
        a, b = proj(visible_ring(R_WALL, z)), proj(visible_ring(R_WALL - 1.2, z))
        doc.path(d_poly(np.vstack([a, b[::-1]])), "#E8B48C", f' fill-opacity="{0.07 * f:.3f}"')
        a2 = proj(visible_ring(R_WALL, z - 0.9))
        doc.path(d_poly(np.vstack([a2, a[::-1]])), "#000000", f' fill-opacity="{0.12 * f:.3f}"')
    # Lamps sit in a regular niche grid (as in the reference): 2 niche rows per tier, the same
    # columns in both rows, tiers offset by half a niche; lit fraction and brightness fall off
    # with height (lamp_density / lamp_brightness), size/brightness also vary per lamp.
    doc.defs.append('<radialGradient id="lampR"><stop offset="0" stop-color="#FFF1BE"/>'
                    '<stop offset="0.22" stop-color="#FFB45A"/><stop offset="0.5" stop-color="#EE5A2C" stop-opacity="0.85"/>'
                    '<stop offset="1" stop-color="#D8401E" stop-opacity="0"/></radialGradient>')
    doc.defs.append('<radialGradient id="lampY"><stop offset="0" stop-color="#FFFCE6"/>'
                    '<stop offset="0.25" stop-color="#FFE08A"/><stop offset="0.55" stop-color="#FFB040" stop-opacity="0.7"/>'
                    '<stop offset="1" stop-color="#FF9A30" stop-opacity="0"/></radialGradient>')
    doc.defs.append('<radialGradient id="glow"><stop offset="0" stop-color="#FF9A48" stop-opacity="0.32"/>'
                    '<stop offset="1" stop-color="#FF7A30" stop-opacity="0"/></radialGradient>')
    rnd = random.Random(23)
    n_col = 72
    lamps = []
    for ti in range(len(TIERS) - 1):
        z0, z1 = TIERS[ti], TIERS[ti + 1]
        rows = (z0 + 0.22 * (z1 - z0), z0 + 0.66 * (z1 - z0))
        off = 0.5 * (ti % 2)
        for z in rows:
            for k in range(n_col):
                if rnd.random() > lamp_density(z):
                    continue
                a = 2 * math.pi * (k + off) / n_col
                p = np.array([R_WALL * math.cos(a), R_WALL * math.sin(a), z])
                dz = depth(p)
                if dz < 6:
                    continue
                sx, sy = proj(p)[0]
                if not (-40 < sx < SIZE + 40 and -40 < sy < SIZE + 40):
                    continue
                lamps.append((dz, sx, sy, z))
    lamps.sort(key=lambda t: (-round(t[0], 6), t[1]))   # far -> near; x breaks exact ties
    for dz, sx, sy, z in lamps:
        size = FOCAL * 0.34 / dz * math.exp(rnd.gauss(0, 0.3))
        alpha = lamp_brightness(z) * rnd.uniform(0.75, 1.0)
        yellow = rnd.random() < 0.22
        if yellow:
            size *= 1.25
        doc.add(f'<circle cx="{sx:.1f}" cy="{sy:.1f}" r="{size * 3.2:.1f}" fill="url(#glow)" opacity="{alpha:.2f}"/>')
        doc.add(f'<circle cx="{sx:.1f}" cy="{sy:.1f}" r="{size * 1.6:.1f}" fill="url(#{"lampY" if yellow else "lampR"})" '
                f'opacity="{alpha:.2f}"/>')
    return doc.render()


def sparkles():
    doc = Doc()
    # light from above pooling around the top of the tower (overlay; tower art untouched)
    doc.defs.append('<radialGradient id="spill" cx="0.5" cy="0.5" r="0.5">'
                    '<stop offset="0" stop-color="#FFF0D2" stop-opacity="0.38"/>'
                    '<stop offset="0.5" stop-color="#FFE2B0" stop-opacity="0.15"/>'
                    '<stop offset="1" stop-color="#FFD8A0" stop-opacity="0"/></radialGradient>')
    doc.add('<ellipse cx="512" cy="450" rx="260" ry="250" fill="url(#spill)"/>')
    doc.defs.append('<radialGradient id="sp"><stop offset="0" stop-color="#FFFFFF"/>'
                    '<stop offset="0.3" stop-color="#FFF4D8" stop-opacity="0.8"/>'
                    '<stop offset="1" stop-color="#FFE7B0" stop-opacity="0"/></radialGradient>')
    rnd = random.Random(5)
    for _ in range(32):
        x = rnd.gauss(540, 95)
        y = rnd.uniform(340, 620)
        if abs(x - 515) < 120 and y > 420:      # keep them off the tower face
            x += 160 if x > 515 else -160
        r = rnd.choice((3.5, 4.5, 6, 8))
        doc.add(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r}" fill="url(#sp)" opacity="0.85"/>')
    return doc.render()


LAYERS = (("skylight_oculus", oculus), ("rotunda_galleries", galleries),
          ("celestial_crest", crest), ("central_tower", tower), ("sparkles", sparkles))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT, help="output directory for the SVG layers")
    out = ap.parse_args().out
    out.mkdir(parents=True, exist_ok=True)
    for name, fn in LAYERS:
        path = out / f"{name}.svg"
        path.write_text(fn())
        print(f"{path}  {path.stat().st_size} bytes")


if __name__ == "__main__":
    main()
