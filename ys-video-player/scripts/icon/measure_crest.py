#!/usr/bin/env python3
"""Measurement aid for the crest outline (needs OpenCV: ``uv run --group measure``).

1. Colour-segments the gold crest from the reference screenshot (Lab b* plus HSV saturation
   for the pale blade facets), removes the tower, mirror-averages it about the blade axis.
2. Writes the mask and gridded, enlarged crops (screenshot + mask, 10 px grid, labels every
   50 px) so the outline can be read off point by point.

The points in generate_icon.py (BLADE_R, HORN_INNER, WING_L, RING ...) are in the same
"crop" coordinate system used here: origin = screenshot pixel (640, 100).

Usage:  uv run --group measure measure_crest.py --ref <screenshot.jpg> [--out DIR]
The reference screenshot is 2000x1125 with the tower axis at x ~ 1000.
"""
import argparse
import tempfile
from pathlib import Path

import cv2
import numpy as np

X0, Y0, X1, Y1 = 640, 100, 1360, 560


def crest_mask(img):
    crop = img[Y0:Y1, X0:X1]
    hsv = cv2.cvtColor(crop, cv2.COLOR_BGR2HSV).astype(np.float32)
    lab = cv2.cvtColor(crop, cv2.COLOR_BGR2LAB).astype(np.float32)
    s, b = hsv[..., 1], lab[..., 2]
    h, w = s.shape
    yy, xx = np.mgrid[0:h, 0:w]
    score = np.clip((b - 150) / 12, 0, 1)
    blade_zone = (np.abs(xx - 364) < 60) & (yy < 200)
    score = np.where(blade_zone, np.maximum(score, np.clip((s - 75) / 30, 0, 1)), score)
    score[yy > 445] = 0
    tower = ((xx > 282) & (xx < 448) & (yy > 296)) | (((xx - 360) / 145.0) ** 2 + ((yy - 470) / 95.0) ** 2 < 1)
    score[tower] = 0
    m = (score > 0.5).astype(np.uint8)
    n, lbl, stats, _ = cv2.connectedComponentsWithStats(m, 8)
    keep = np.zeros_like(m)
    for i in range(1, n):
        if stats[i, cv2.CC_STAT_AREA] > 400:
            keep[lbl == i] = 1
    score *= keep
    top = np.argwhere(keep[:60] > 0)
    axis = float(np.median(top[top[:, 0] <= top[:, 0].min() + 6][:, 1]))
    mirror = cv2.warpAffine(score, np.float32([[-1, 0, 2 * axis], [0, 1, 0]]), (w, h))
    return crop, (0.5 * (score + mirror) > 0.5).astype(np.uint8) * 255, axis


def gridded(src, x0, y0, x1, y1, scale):
    c = src[y0:y1, x0:x1]
    if c.ndim == 2:
        c = cv2.cvtColor(c, cv2.COLOR_GRAY2BGR)
    c = cv2.resize(c, None, fx=scale, fy=scale, interpolation=cv2.INTER_NEAREST)
    for x in range((x0 // 10 + 1) * 10, x1, 10):
        major = x % 50 == 0
        cv2.line(c, ((x - x0) * scale, 0), ((x - x0) * scale, c.shape[0]), (0, 0, 255) if major else (90, 90, 90), 1)
        if major:
            cv2.putText(c, str(x), ((x - x0) * scale + 2, 12), cv2.FONT_HERSHEY_SIMPLEX, 0.4, (0, 0, 255), 1)
    for y in range((y0 // 10 + 1) * 10, y1, 10):
        major = y % 50 == 0
        cv2.line(c, (0, (y - y0) * scale), (c.shape[1], (y - y0) * scale), (0, 0, 255) if major else (90, 90, 90), 1)
        if major:
            cv2.putText(c, str(y), (2, (y - y0) * scale - 2), cv2.FONT_HERSHEY_SIMPLEX, 0.4, (0, 0, 255), 1)
    return c


REGIONS = {"blade": (300, 20, 430, 270, 3), "horn": (180, 150, 380, 440, 3), "wing": (30, 300, 250, 420, 4)}


def main():
    ap = argparse.ArgumentParser(description="crest measurement aid")
    ap.add_argument("--ref", type=Path, required=True, help="reference screenshot (2000x1125)")
    ap.add_argument("--out", type=Path, default=Path(tempfile.gettempdir()) / "celestia-crest-measure")
    args = ap.parse_args()
    img = cv2.imread(str(args.ref))
    if img is None:
        raise SystemExit(f"cannot read {args.ref}")
    args.out.mkdir(parents=True, exist_ok=True)
    crop, mask, axis = crest_mask(img)
    cv2.imwrite(str(args.out / "mask.png"), mask)
    for name, (x0, y0, x1, y1, sc) in REGIONS.items():
        cv2.imwrite(str(args.out / f"{name}_mask.png"), gridded(mask, x0, y0, x1, y1, sc))
        cv2.imwrite(str(args.out / f"{name}_ref.png"), gridded(crop, x0, y0, x1, y1, sc))
    print(f"blade axis (crop x) = {axis:.1f}; images written to {args.out}")


if __name__ == "__main__":
    main()
