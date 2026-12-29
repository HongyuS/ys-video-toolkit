#!/usr/bin/env python3
"""Fit the icon camera and the tower / oculus dimensions to the reference screenshot.

All inputs are pixel measurements read off the reference screenshot after cropping it to a
square around the tower axis (2000x1125 screenshot, crop x = 437..1562, scaled to 1024 px).

* Camera: vertical lines (hall pillars) converge ~875 px above the canvas centre line. With
  an assumed in-game vertical FOV of 45 deg (focal 1236 px on the 1024 canvas) this gives
  a pitch of ~41.7 deg. The tower axis is placed 10 units in front of the lens (sets scale).
* Each tower tier: the top of its silhouette (the near point of its rim, apex_y) and its
  half width (hw) -> solve height z and radius r.
* Oculus: far edge at y = 290 on the axis and y ~ 115 at the canvas edge -> radius and height.

The resulting numbers are hard-coded in generate_icon.py; re-run this after re-measuring.
Usage:  uv run fit_camera.py
"""
import math

import numpy as np

FOCAL = 1236.0
PITCH = math.radians(41.7)
DIST = 10.0
FWD = np.array([0.0, math.cos(PITCH), math.sin(PITCH)])
UP = np.array([0.0, -math.sin(PITCH), math.cos(PITCH)])
CAM = np.array([0.0, -DIST, 0.0])

# (name, apex_y, half_width) measured on the 1024 px square crop
TIERS = [
    ("lantern cap", 378, 67), ("bulb top", 432, 138), ("bulb max", 470, 150),
    ("gold ring", 525, 135), ("bulb bottom", 600, 125), ("balcony", 630, 155),
    ("column ring", 668, 115), ("body top", 772, 195), ("body mid", 840, 205), ("ramp", 905, 250),
]
OCULUS_AXIS_Y, OCULUS_EDGE_Y = 290.0, 115.0


def proj(p):
    d = np.asarray(p, float) - CAM
    zc = d @ FWD
    return 512 + FOCAL * d[..., 0] / zc, 512 - FOCAL * (d @ UP) / zc


def bisect(f, lo, hi, n=60):
    """Find x in [lo, hi] with f(x) changing sign (f increasing -> False below, True above)."""
    for _ in range(n):
        mid = (lo + hi) / 2
        lo, hi = (lo, mid) if f(mid) else (mid, hi)
    return (lo + hi) / 2


def solve_tier(apex_y, hw):
    r = 1.0
    a = np.linspace(-math.pi, math.pi, 721)
    for _ in range(50):
        z = bisect(lambda m, r=r: proj([0, -r, m])[1] <= apex_y, -20, 60)
        x, _ = proj(np.stack([np.cos(a) * r, np.sin(a) * r, np.full_like(a, z)], 1))
        r *= hw / (x.max() - 512)
    return z, r


def solve_oculus():
    best = None
    for ro in np.arange(15, 60, 0.5):
        h = bisect(lambda m, ro=ro: proj([0, ro, m])[1] <= OCULUS_AXIS_Y, 0, 200)
        a = np.linspace(0, math.pi, 2001)
        pts = np.stack([ro * np.cos(a), ro * np.sin(a), np.full_like(a, h)], 1)
        pts = pts[(pts - CAM) @ FWD > 0.5]
        x, y = proj(pts)
        err = abs(y[np.argmin(abs(x))] - OCULUS_EDGE_Y)
        if best is None or err < best[0]:
            best = (err, ro, h)
    return best


def main():
    print(f"vertical vanishing point y = {512 - FOCAL / math.tan(PITCH):.0f}")
    for name, apex_y, hw in TIERS:
        z, r = solve_tier(apex_y, hw)
        print(f"{name:12s} z={z:6.2f}  r={r:5.2f}")
    err, ro, h = solve_oculus()
    print(f"oculus radius={ro:.1f}  height={h:.1f}  (edge error {err:.2f} px)")


if __name__ == "__main__":
    main()
