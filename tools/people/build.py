"""Bake the MakeHuman hm08 neutral face onto the near head's rest coordinates.

blender -b --factory-startup -t 2 --python-exit-code 1 --python build.py -- INPUT.obj OUTPUT.gd

The source header explicitly releases the mesh under CC0 in September 2020.
"""

import hashlib
import sys
from pathlib import Path

from mathutils.bvhtree import BVHTree

SOURCE = ("https://raw.githubusercontent.com/makehumancommunity/mpfb2/"
          "30c159e4632ce72a6c0c6ec9650987cf432608cc/src/mpfb/data/3dobjs/base.obj")
SHA256 = "8e761e6624b8f54536409135d1636da63b32486a90d4897f84e121d144f6fb4c"
# OBJ is Y-up, facing +Z. Joint cube centres give the eye line and spacing.
# Body vertices 991 and 881 (zero-based) span chin to crown.
EYE_X, EYE_Y, EYE_Z = 0.30775, 7.28415, 1.24535
UNIT = (8.4913 - 6.1555) / 230.0  # OBJ units per mm of canonical height
XS = range(12, 65, 4)
YS = range(-52, 41, 4)


def head_bvh(path):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != SHA256:
        raise ValueError(f"Expected unmodified hm08 base.obj from {SOURCE}")
    vertices, faces = [], []
    body = False
    for line in data.decode("utf-8").splitlines():
        if line.startswith("v "):
            vertices.append(tuple(map(float, line.split()[1:])))
        elif line.startswith("g "):
            body = line.strip() == "g body"
        elif body and line.startswith("f "):
            face = [int(item.split("/")[0]) - 1 for item in line.split()[1:]]
            if all(vertices[i][1] > 6.45 for i in face):
                faces.append(face)
    if not faces:
        raise ValueError("Missing body head faces")
    # Discard the rest of the body and all helper geometry before tessellation.
    index = {i: k for k, i in enumerate(sorted({i for face in faces for i in face}))}
    return BVHTree.FromPolygons([vertices[i] for i in index],
                                [[index[i] for i in face] for face in faces])


def project(tree, x, y):
    depths = []
    for sign in (-1, 1):
        origin = (sign * x * EYE_X / 32.0, EYE_Y + y * UNIT, 2.0)
        hit = tree.ray_cast(origin, (0, 0, -1))[0]
        if hit is None:
            raise ValueError(f"No facial surface at ({sign * x}, {y}) mm")
        depth = (hit.z - EYE_Z) / UNIT
        if not -35.0 < depth < 45.0:
            raise ValueError(f"Unexpected depth {depth} at ({sign * x}, {y}) mm")
        depths.append(depth)
    return sum(depths) / 2.0


def contour(tree, x, y):
    # The central aperture exposes the back of the socket. Bridge the two
    # skin margins at ±6 mm with a shallow arc fading toward both corners.
    if 20 < x < 48 and abs(y) < 6:
        t = y / 6.0
        chord = ((1 - t) * project(tree, x, -6) + (1 + t) * project(tree, x, 6)) / 2
        return chord + 1.35 * (1 - t * t) * (1 - ((x - 32) / 16) ** 2) ** 2
    return project(tree, x, y)


def bake(source, output):
    tree = head_bvh(source)
    grid = [[contour(tree, x, y) for x in XS] for y in YS]
    for y, row in zip(YS, grid):
        if abs(y) <= 8:
            lid = [d for x, d in zip(XS, row) if 20 <= x <= 44]
            if min(lid) < 9 or any(abs(a - b) > 4 for a, b in zip(lid, lid[1:])):
                raise ValueError(f"Broken lid contour at {y} mm")
    rows = ["\t" + ", ".join(f"{d:.2f}" for d in row) + "," for row in grid]
    output.write_text(
        f"# Generated from MakeHuman hm08 (CC0) by build.py\n# {SOURCE}\n# SHA256 {SHA256}\n"
        "extends RefCounted\n\n"
        "# Millimetres forward of the eye centres. Y -52..40, X 12..64, step 4 mm.\n"
        "const DEPTH: Array[float] = [\n" + "\n".join(rows) + "\n]\n",
        encoding="utf-8",
    )


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(args) != 2:
        raise SystemExit("Usage: blender -b --python build.py -- INPUT.obj OUTPUT.gd")
    bake(Path(args[0]), Path(args[1]))
