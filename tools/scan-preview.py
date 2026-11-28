#!/usr/bin/env python3
"""
scan-preview.py -- show what a gel turns into, without opening Slit Scan.

    python3 tools/scan-preview.py gel.jpg -o preview.jpg

A rough stand-in for the real scanner: it sweeps a slit across the gel,
stacks the slivers into a strip, stretches the strip into perspective
and mirrors it. Good enough to tell a gel that will stream well from
one that will not, which is all it is for.
"""

import argparse
import numpy as np
from PIL import Image


def scan(gel, out_w, out_h, slit=3, spacing=0, perspective=10.0,
         sweep=0.05, fps=30, slits_per_second=30, seconds=None,
         horizontal=False):
    img = np.asarray(Image.open(gel).convert('RGB'), dtype=np.float32)
    if horizontal:                      # a horizontal scan is the same
        img = np.rot90(img, 1)          # thing with the gel turned
    gh, gw = img.shape[:2]

    half = out_w // 2
    step = slit + spacing
    n = max(1, half // step)            # how many slivers fit in a half

    # Where the slit sits for each sliver: it crosses the gel at `sweep`
    # gel-widths a second, one sliver every 1/slits_per_second.
    if seconds is None:
        seconds = n / slits_per_second
    xs = np.linspace(0.0, sweep * seconds * gw, n) % max(1, gw - slit)

    # Each sliver, resampled to the output height.
    rows = np.linspace(0, gh - 1, out_h).astype(np.int32)
    slivers = np.empty((n, out_h, 3), dtype=np.float32)
    for i, x in enumerate(xs):
        x0 = int(x)
        slivers[i] = img[rows, x0:x0 + slit].mean(axis=1)

    # Newest at the centre, oldest at the edge; the older a sliver is,
    # the taller it is drawn, which is the perspective.
    halfimg = np.zeros((out_h, half, 3), dtype=np.float32)
    centre = out_h / 2.0
    for j in range(half):
        i = min(n - 1, j // step)
        f = 1.0 + (perspective - 1.0) * (j / max(1, half - 1))
        src = (np.arange(out_h) - centre) / f + centre
        src = np.clip(src, 0, out_h - 1)
        lo = np.floor(src).astype(np.int32)
        hi = np.minimum(lo + 1, out_h - 1)
        t = (src - lo)[:, None]
        halfimg[:, j] = slivers[i][lo] * (1 - t) + slivers[i][hi] * t

    full = np.concatenate([halfimg[:, ::-1], halfimg], axis=1)
    if full.shape[1] < out_w:
        full = np.pad(full, ((0, 0), (0, out_w - full.shape[1]), (0, 0)))
    out = np.clip(full[:, :out_w], 0, 255).astype(np.uint8)
    if horizontal:
        out = np.rot90(out, -1)
    return Image.fromarray(out)


def main():
    p = argparse.ArgumentParser()
    p.add_argument('gel')
    p.add_argument('-o', '--out', default='preview.jpg')
    p.add_argument('--width', type=int, default=1280)
    p.add_argument('--height', type=int, default=800)
    p.add_argument('--slit', type=int, default=3)
    p.add_argument('--spacing', type=int, default=0)
    p.add_argument('--perspective', type=float, default=10.0)
    p.add_argument('--sweep', type=float, default=0.05)
    p.add_argument('--seconds', type=float, default=None)
    p.add_argument('--horizontal', action='store_true')
    a = p.parse_args()
    scan(a.gel, a.width, a.height, a.slit, a.spacing, a.perspective,
         a.sweep, seconds=a.seconds, horizontal=a.horizontal).save(a.out, quality=92)
    print(a.out)


if __name__ == '__main__':
    main()
