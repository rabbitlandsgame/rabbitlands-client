"""Separate the rest strings and fit draw shapes on the two imported bows.

Input is the original equipment GLB from 25fc16ae. Supply a fresh destination.
The grip and notches are measured on cross-sections of the actual limbs in
meters. The two halves bend symmetrically about the handle. No new triangles.
"""

import argparse
import hashlib
from pathlib import Path

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.optimize import brentq

import equipment_authoring as ea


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


def grip_surface(vertices, normals, center):
    """Carry hard edges and smooth normals through the grip deformation."""
    v = vertices.astype(float)
    step = 1e-6
    gradient = np.stack(
        [
            (form_handle(v + axis, center) - form_handle(v - axis, center)) / (2 * step)
            for axis in np.eye(3) * step
        ],
        axis=1,
    )
    if np.linalg.det(gradient).min() <= 0.0:
        raise ValueError("Folded bow handle")
    mapped = np.linalg.solve(gradient, normals[..., None])[:, :, 0]
    return form_handle(v, center), mapped / np.linalg.norm(mapped, axis=1, keepdims=True)


def fit(source: Path, output: Path):
    if output.exists():
        raise FileExistsError(output)
    profile = PROFILES.get(hashlib.sha256(source.read_bytes()).hexdigest())
    if profile is None:
        raise ValueError("Expected one of the original imported bows")
    doc, binary = ea.read_glb(source)
    prim = doc["meshes"][0]["primitives"][0]
    attributes = {name: ea.accessor_array(doc, binary, idx) for name, idx in prim["attributes"].items()}
    vertices = attributes["POSITION"] = attributes["POSITION"].copy()
    attributes["NORMAL"] = attributes["NORMAL"].copy()
    faces = ea.accessor_array(doc, binary, prim["indices"]).reshape(-1, 3)
    # On both imports the string and nocking serving have their own UV
    # seams right up to the limb. Isolate them so only the live string
    # draws in hand. An unequipped model still has its original string.
    serving = (np.abs(vertices[:, 1]) < 0.05) & (vertices[:, 0] > 0.04)
    string = serving[faces].any(axis=1)
    if np.intersect1d(faces[string], faces[~string]).size or not string.any():
        raise ValueError("String is not independent of the limbs")

    limb = np.unique(faces[~string])
    vertices[limb], attributes["NORMAL"][limb] = grip_surface(
        vertices[limb], attributes["NORMAL"][limb], profile[0]
    )
    out = ea.EquipmentGLB()
    for field in ("asset", "images", "samplers", "textures", "materials"):
        out.doc[field] = doc[field]
    view = doc["bufferViews"][doc["images"][0]["bufferView"]]
    start = view.get("byteOffset", 0)
    out.doc["images"][0]["bufferView"] = out.view(binary[start : start + view["byteLength"]])
    tips = [(NOTCH_Y, profile[-2] - profile[0])]
    for part, selection in ((doc["nodes"][0]["name"], ~string), ("RestString", string)):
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
