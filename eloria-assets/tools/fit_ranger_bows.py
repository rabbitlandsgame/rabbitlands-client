"""Separate the rest strings and fit draw shapes on all five imported bows.

Input is the original equipment GLB from 25fc16ae. Supply a fresh destination.
The grip and notches are measured on cross-sections of the actual limbs in
meters. The two halves bend symmetrically about the handle. The
living vine needs two extra rings through the grip. Each split edge uses the
original UV chart. The branch bow has only the live string.
"""

import argparse
import hashlib
from pathlib import Path

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.optimize import brentq

import equipment_authoring as ea
from fit_weapon_grips import connected_parts, section


# Neutral axis across the handle, limb and outer curve of each design.
HEIGHTS = [0, 0.08, 0.2, 0.3, 0.4, 0.45, 0.49, 0.54, 0.58, 0.62]
PROFILES = {
    "89b3af8d1876eff7405c7fb4cc133e743dcde4e3a22105b1de42ca1210afb18b": [
        -0.0203,
        -0.021,
        -0.047,
        -0.044,
        -0.013,
        0.012,
        0.033,
        0.064,
        0.077,
        0.061,
    ],
    "2c221a1eea53a89cbb221f7320fb7bdef415a9cb527fdfda5398ba6344df1b47": [
        -0.0315,
        -0.030,
        -0.083,
        -0.089,
        -0.053,
        -0.022,
        0.009,
        0.043,
        0.058,
        0.054,
    ],
}
NOTCH_Y = 0.58
DRAWS = {"Draw_1": 0.32, "Draw_2": 0.55, "Draw_3": 0.77}


# Cross sections of the branch, crescent and vine bows, in millimeters.
# Each row sets the original and fitted station along Y, original and fitted
# core X, and widths in X and Z, preserving the underlying texture charts.
# fmt: off
BRANCH = [
    (0, 0, 2, 0, 1.15, 1.25),
    (40, 44, 1, 0, 1.1, 1.21),
    (73, 81, 0, 0, 1.05, 1.1),
    (165, 187, -13, -17, 1, 1),
    (260, 300, 0, -23, 1, 1),
    (340, 391, 55, 30, .90, 1),
    (400, 471, 79, 55, .91, 1),
    (452, 545, 85, 86, 1, 1),
    (490, 580, 78, 108, 1, 1),
    (620, 704, 21, 51, 1, 1),
]
CRESCENT = [
    (-620, -738, 0, -74, .64, .90),
    (-440, -580, 281, 124, .64, .90),
    (-305, -451, 0, -45, .64, .90),
    (-177, -320, 0, -34, .65, .91),
    (-86, -234, 0, -24, .63, .91),
    (0, -159, 0, -16, .52, .74),
    (71, -100, -30, -12, .45, .67),
    (94, -67, -33, 0, .30, .54),
    (106, -44, -33, 0, .30, .53),
    (115, -27, -30, 0, .24, .49),
    (124, -10, -24, 0, .205, .47),
    (135, 10, -21, 0, .193, .46),
    (162, 60, -28, 0, .19, .45),
    (198, 120, -49, -19, .46, .79),
    (238, 193, -44, -27, .61, .86),
    (309, 316, -38, -22, .65, .90),
    (410, 496, 0, 28, .66, .90),
    (460, 580, 138, 124, .66, .90),
    (536, 657, 154, 142, .67, .90),
    (620, 730, 130, 136, .67, .90),
]
VINE = [
    (-620, -726, 0, -96, .78, .73),
    (-469, -580, 208, 121, .80, .75),
    (-412, -520, 125, 17.24, .79, .78),
    (-327, -413, 38, -10, .83, .79),
    (-218, -268, 11, -31, .80, .70),
    (-143, -158, 30, -22, .68, .61),
    (-98, -94, 55, -2, .38, .30),
    (-77, -64, 60, 0, .235, .213),
    (-52, -28, 60, 0, .24, .226),
    (-29, 8, 57, 0, .271, .28),
    (-10, 37, 53, 0, .27, .293),
    (10, 66, 44, 0, .27, .31),
    (65, 130, 6, -20, .51, .51),
    (181, 250, -57, -38, .76, .71),
    (310, 389, -62, -33, .82, .76),
    (412, 498, -1, 20, .82, .76),
    (488, 580, 62, 121, .82, .76),
    (620, 710, 10, 77, .82, .76),
]
SHAPED = {
    "4c5ae64176f95748dd6818271b281b10e387aaaaa68e4dd6fe31d5d36257ff47":
        (BRANCH, None, [0, 0, -.017, -.023, .031, .048, .061, .084, .108, .097]),
    "c76796c3124eb8ad35e3a2b2ceeb181bdc1caff08e6878d9e787119a858a66d6":
        (CRESCENT, 200, [0, 0, -.024, -.029, -.016, -.002, .006, .065, .124, .141]),
    "c8874cc6bc5b55d5c0e607e5d8461b894ebdff3ed5e52d2f050b5c4d114e81c4":
        (VINE, 460, [0, 0, -.025, -.036, -.028, -.011, .002, .063, .121, .134]),
}
# fmt: on


def custom_map(profile):
    key = np.array(profile, dtype=float)
    # Blend the translation itself. Interpolating the original and fitted
    # center lines independently can introduce a kink at the string nock.
    curves = PchipInterpolator(
        key[:, 0], np.column_stack([key[:, 1], key[:, 3] - key[:, 2] * key[:, 4], key[:, 4:]])
    )

    def warp(points):
        x, y, z = points.T * 1000.0
        if profile is BRANCH:
            q = curves(np.abs(y))
            q[:, 0] *= np.sign(y)
        else:
            q = curves(y)
        Y, offset, width, breadth = q.T
        X = x * width + offset
        Z = z * breadth
        # Retain the inlays and rounded vines, easing the widest relief
        # down into the fist. Leave the branch bow's round core alone.
        if profile is not BRANCH:
            radius = np.hypot(X, Z).clip(min=0.000001)
            weight = np.clip((abs(Y) - 49) / 34, 0, 1)
            diff = np.maximum(radius - 11, 0.0)
            soften = (
                (diff - 2.6 * np.tanh(diff / 2.6)) * 0.96 * (1 - weight * weight * (3 - 2 * weight)) / radius
            )
            X *= 1 - soften
            Z *= 1 - soften
        return np.column_stack((X, Y, Z)) * 0.001

    return warp


def bends(axis):
    """Integrate the rotated tangent, retaining the length of each strip.

    The grip is rigid and curvature tapers towards the tips. Solve for the
    tip angle for which the two string segments add to the braced length.
    """
    ys = np.linspace(0.0, 0.62, 1241)
    xs = PchipInterpolator(HEIGHTS, axis)(ys)
    u = np.clip((ys - 0.085) / (0.565 - 0.085), 0, 1)
    angle = u * u * (3 - 2 * u)
    tip = np.searchsorted(ys, NOTCH_Y - 1.0e-9)
    rest = xs + 1j * ys
    tangent = np.diff(rest)
    mid = (angle[:-1] + angle[1:]) * 0.5

    def curve(bend):
        return rest[0] + np.r_[0.0, np.cumsum(tangent * np.exp(-1j * bend * mid))]

    for name, draw in DRAWS.items():
        nock = rest[0] + draw
        bend = brentq(lambda a: abs(curve(a)[tip] - nock) - NOTCH_Y, 0.0, 1.45)
        moved = curve(bend)
        yield name, ys, rest, moved, -bend * angle, moved[tip] - rest[0]


def deform(points, normals, ys, rest, moved, angle):
    y = np.abs(points[:, 1]).astype(float)
    rotation = np.exp(1j * np.interp(y, ys, angle))
    sign = np.sign(points[:, 1])
    # Turn the original cross-section with the neutral axis. This also carries
    # split hard edges, inlays and the imported decorative tips.
    shift = np.interp(y, ys, moved - rest)
    shift += (points[:, 0] - np.interp(y, ys, rest.real)) * (rotation - 1)
    # Projecting horns beyond the end of the sampled axis are rigid.
    if y.max() > ys[-1] + 1e-6:
        shift += 1j * np.maximum(y - ys[-1], 0.0) * (rotation - 1)
    normal = (normals[:, 0] + 1j * sign * normals[:, 1]) * (rotation - 1)
    zero = np.zeros_like(y)
    return (
        np.column_stack([shift.real, sign * shift.imag, zero]).astype("<f4"),
        np.column_stack([normal.real, sign * normal.imag, zero]).astype("<f4"),
    )


def form_handle(vertices, grip):
    """Map the center section to the opening across the four finger pads.

    The string is a separate island. Keep the original relief and widen
    smoothly into the guard, fully outside the hand by 123 mm.
    """
    x, y, z = vertices.T
    arm = np.abs(y)
    offset = x - grip
    longbow = grip == -0.0203
    if longbow:
        # The longbow narrows at the middle.
        factor = PchipInterpolator(
            [0, 0.010, 0.025, 0.034, 0.043, 0.056, 0.068, 0.114],
            [1.505, 1.44, 1.297, 1.14, 0.918, 0.745, 0.76, 1.0],
        )(np.minimum(arm, 0.114))
        across = factor
        front = factor
    else:
        # Sunmane has a deep inlay and a wide metal collar.
        scale = PchipInterpolator(
            [0, 0.016, 0.030, 0.041, 0.052, 0.062, 0.075, 0.123],
            [0.568, 0.572, 0.525, 0.43, 0.336, 0.312, 0.411, 1.0],
        )(np.minimum(arm, 0.123))
        across = scale
        front = scale * (1.0 + 0.17 * np.clip(1.0 - arm / 0.062, 0, 1))
        offset = np.where(offset < 0.024, offset, 0.024 + (offset - 0.024) * 0.14)
        weight = np.clip((arm - 0.055) / 0.064, 0.0, 1.0)
        offset += ((x - grip) - offset) * weight * weight * (3.0 - 2.0 * weight)
    horizontal = offset * front
    vertical = z * across
    if not longbow:
        # Round off the projecting edges without flattening the carving.
        weight = np.clip((arm - 0.055) / 0.042, 0, 1)
        r = np.maximum(np.hypot(horizontal, vertical), 1.0e-7)
        diff = np.maximum(r - 0.0125, 0.0)
        width = (
            1
            - (0.95 * (diff - 0.0032 * np.tanh(diff / 0.0032)))
            * (1 - weight * weight * (3.0 - 2.0 * weight))
            / r
        )
        horizontal *= width
        vertical *= width
    return np.stack([horizontal + grip, y, vertical], axis=1)


def grip_surface(vertices, normals, warp):
    """Carry hard edges and smooth normals through the grip deformation."""
    v = vertices.astype(float)
    step = 1e-6
    gradient = np.stack(
        [(warp(v + axis) - warp(v - axis)) / (2 * step) for axis in np.eye(3) * step],
        axis=1,
    )
    if np.linalg.det(gradient).min() <= 0.0:
        raise ValueError("Folded bow handle")
    mapped = np.linalg.solve(gradient, normals[..., None])[:, :, 0]
    return warp(v), mapped / np.linalg.norm(mapped, axis=1, keepdims=True)


def fit(source: Path, output: Path):
    if output.exists():
        raise FileExistsError(output)
    digest = hashlib.sha256(source.read_bytes()).hexdigest()
    if digest not in PROFILES and digest not in SHAPED:
        raise ValueError("Expected one of the original imported bows")
    doc, binary = ea.read_glb(source)
    prim = doc["meshes"][0]["primitives"][0]
    attributes = {name: ea.accessor_array(doc, binary, idx) for name, idx in prim["attributes"].items()}
    vertices = attributes["POSITION"] = attributes["POSITION"].copy()
    attributes["NORMAL"] = attributes["NORMAL"].copy()
    faces = ea.accessor_array(doc, binary, prim["indices"]).reshape(-1, 3)
    if digest in SHAPED:
        shape, island, profile = SHAPED[digest]
        warp = custom_map(shape)
        if shape is VINE:
            # The original leaves cross the whole grip in one triangle.
            # Add two transverse cuts so the carving can taper on both sides.
            data = np.column_stack([vertices, attributes["NORMAL"], attributes["TEXCOORD_0"]]).astype(float)
            for height in (-0.075, 0.005):
                data, faces = section(data, faces, height)
            vertices = attributes["POSITION"] = data[:, :3].astype("<f4")
            attributes["NORMAL"] = data[:, 3:6].astype("<f4")
            attributes["TEXCOORD_0"] = data[:, 6:].astype("<f4")
        if island is None:
            serving = np.zeros(len(vertices), bool)
        else:
            serving = connected_parts(vertices, faces) == island
            # Both imported cords run diagonally. Keep the winding and
            # original end caps, straightening only the string center line.
            cord = vertices[serving].astype(float)
            y = cord[:, 1]
            t = (y - y.min()) / np.ptp(y)
            gradient = np.diag([1.0, 2 * NOTCH_Y / np.ptp(y), 1.0])
            for k in [0, 2]:
                slope, intercept = np.polyfit(y, cord[:, k], 1)
                cord[:, k] -= slope * y + intercept
                gradient[k, 1] = -slope
            cord[:, 0] += profile[-2]
            cord[:, 1] = (2 * t - 1) * NOTCH_Y
            vertices[serving] = cord
            n = attributes["NORMAL"][serving] @ np.linalg.inv(gradient)
            attributes["NORMAL"][serving] = n / np.linalg.norm(n, axis=1, keepdims=True)
    else:
        profile = PROFILES[digest]

        def warp(points):
            return form_handle(points, profile[0])

        # These two imports have separate UV seams on the nocking serving.
        serving = (np.abs(vertices[:, 1]) < 0.05) & (vertices[:, 0] > 0.04)
    string = serving[faces].any(axis=1)
    if np.intersect1d(faces[string], faces[~string]).size or (
        not string.any() and (digest not in SHAPED or SHAPED[digest][1] is not None)
    ):
        raise ValueError("String is not independent of the limbs")

    limb = np.unique(faces[~string])
    vertices[limb], attributes["NORMAL"][limb] = grip_surface(
        vertices[limb], attributes["NORMAL"][limb], warp
    )
    out = ea.EquipmentGLB()
    for field in ("asset", "images", "samplers", "textures", "materials"):
        out.doc[field] = doc[field]
    view = doc["bufferViews"][doc["images"][0]["bufferView"]]
    start = view.get("byteOffset", 0)
    out.doc["images"][0]["bufferView"] = out.view(binary[start : start + view["byteLength"]])
    tips = [(NOTCH_Y, profile[-2] - profile[0])]
    for part, selection in ((doc["nodes"][0]["name"], ~string), ("RestString", string)):
        if not selection.any():
            continue
        ids, indices = np.unique(faces[selection].ravel(), return_inverse=True)
        attrs = {
            name: out.accessor(
                values[ids],
                doc["accessors"][prim["attributes"][name]]["type"],
                target=34962,
                bounds=name == "POSITION",
            )
            for name, values in attributes.items()
        }
        surface = dict(
            prim, attributes=attrs, indices=out.accessor(indices.astype("<u2"), "SCALAR", target=34963)
        )
        mesh = {"name": part, "primitives": [surface]}
        if part != "RestString":
            mesh["extras"] = {"targetNames": list(DRAWS)}
            mesh["weights"] = [0.0] * len(DRAWS)
            surface["targets"] = []
            for _, ys, rest, moved, angle, tip in bends(profile):
                pos, normal = deform(vertices[ids], attributes["NORMAL"][ids], ys, rest, moved, angle)
                surface["targets"].append(
                    {
                        "POSITION": out.accessor(pos, "VEC3", target=34962, bounds=True),
                        "NORMAL": out.accessor(normal, "VEC3", target=34962),
                    }
                )
                tips.append((float(tip.imag), float(tip.real)))
        out.doc["scenes"][0]["nodes"].append(len(out.doc["nodes"]))
        out.doc["nodes"].append({"name": part, "mesh": len(out.doc["meshes"])})
        out.doc["meshes"].append(mesh)
    out.write(output)
    return tips


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    print("String notches (Y, Z) in the live grip frame", fit(args.source, args.output))
