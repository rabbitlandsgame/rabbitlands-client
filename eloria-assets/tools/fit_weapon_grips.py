"""Fit the rigid weapon handles to the two Human palms.

Run against the native equipment/ directory at 25fc16ae in a separate
checkout or extracted source tree. The output directory must be new.
Both hands use the same mesh. The two working bows are fitted separately.
"""

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np

import equipment_authoring as ea


# Source pivot in mm, tilt in XY and YZ, grip scale, then edge angle.
# The grip runs along local Y. Preserve the quarterstaff's socket travel.
# fmt: off
FITS = {
    114: (0, 0, 0, 0, 0, 0.884, 0),  # militia arming sword
    115: (0, 0, 0, 0, 0, 0.9, 0),  # knightly cavalry sword
    116: (-47, 0, 0, -7, 0, 0.707, -15),  # frontier cutlass
    117: (3, 621, 0, 180, 0, 0.909, 0),  # amberwood leafblade
    118: (-95, 2, 0, 3, 0, 0.738, -30),  # sunmane steppe saber
    119: (0, 12, 0, 0, 0, 1.725, 0),  # rondel dagger
    120: (0, 7, 0, 0, 0, 1.539, 0),  # ring guard parrying dagger
    121: (0, 0, 0, 0, 0, 0.922, 0),  # gladius
    122: (18, 10, 0, 4, 0, 0.52, 0),  # heavy falchion
    123: (3, 3, 0, 0, 0, 0.845, 150),  # swept hilt rapier
    124: (0, -2, 0, 0, 0, 0.507, 0),  # woodsmans hatchet
    125: (0, -23, 0, 3, 0, 0.494, 0),  # bearded raider axe
    126: (0, 24, 0, 0, 0, 0.733, 0),  # knightly battle axe
    127: (-3, 27, 0, -2, 0, 0.614, 0),  # sunmane crescent axe
    128: (-1, -6, 0, -5, 0, 0.456, 0),  # amberwood tomahawk
    129: (2, 18, -2, 4, 4, 0.674, 0),  # flanged mace
    130: (3, 23, 0, 6, 0, 0.496, 0),  # war hammer
    131: (-92, 184, 0, 7.6, 0, 0.651, -90),  # chain morningstar
    132: (1, 0, 0, 5, 0, 0.31, 0),  # blacksmith maul
    133: (3, 17, 0, 8, 0, 0.633, 0),  # arcane crystal cudgel
    134: (0, 0, 0, 0, 0, 0.767, 0),  # militia short spear
    135: (0, 0, 0, 0, 0, 0.929, 0),  # throwing javelin
    136: (0, 24, 0, 0, 0, 0.7, 0),  # mariners trident
    137: (0, 0, 0, 0, 0, 0.526, 0),  # knightly boar spear
    138: (0, -12, 0, 0, 0, 0.586, 0),  # hooked dueling spear
    139: (0, -208, 27, 0, -18, 0.372, -135),  # frontier hand crossbow
    140: (-7, -77, 4, -4, 0, 0.382, 0),  # throwing knife fan
    141: (-131, 0, 0, 0, 0, 1.292, -90),  # engraved war chakram
    142: (1, 7, 0, 8, 0, 1.833, 0),  # arcane focus wand
    143: (-5, 103, 0, 2, 0, 0.46, 0),  # crescent spellblade sickle
    144: (0, -23, 0, 0, 0, 0.785, 30),  # knightly greatsword
    145: (0, -40, 0, 0, 0, 0.942, 0),  # highland claymore
    146: (-1, -23, 0, 0, 0, 1.27, 0),  # flamberge zweihander
    147: (0, -22, 0, 0, 0, 0.885, 0),  # executioners sword
    148: (-6, 0, 0, 0, 0, 0.934, 0),  # arcane flame greatblade
    149: (0, 0, 0, 0, 0, 0.906, 0),  # classic halberd
    150: (0, -67, 0, 0, 0, 0.931, 0),  # single edged glaive
    151: (0, 60, 0, 0, 0, 0.867, 0),  # knightly poleaxe
    152: (0, 0, 0, 0, 0, 0.832, 0),  # steppe bardiche
    153: (0, 49, 0, 0, 0, 0.841, 0),  # frontier voulge
    154: (0, -95, 0, 0, 0, 0.917, 0),  # militia pike
    155: (3, 0, 0, 1, 0, 0.758, 0),  # forged war scythe
    156: (0, 0, 0, 0, 0, 1.163, 0),  # three pronged ranseur
    157: (0, -79, 0, 0, 0, 0.886, 0),  # winged partisan
    158: (0, -71, 0, 0, 0, 0.592, 0),  # heavy boar spear
    159: (0, 0, 0, 0, 0, 0.647, 0),  # iron sledgehammer
    160: (0, -20, 0, 0, 0, 0.487, 0),  # lucerne hammer
    161: (0, 0, 0, 0, 0, 0.855, 0),  # knightly great maul
    162: (0, 6, 0, 0, 0, 0.923, 0),  # studded frontier club
    163: (0, 100, 0, 0, 0, 0.708, 0),  # fighting quarterstaff
    166: (-16, -182, 0, 0, 0, 0.66, 0),  # siege great crossbow
    167: (-1, -194, -69, 0, 0, 0.324, 0),  # clockwork repeating arbalest
    168: (17, -237, 0, -7, 0, 0.75, 0),  # alchemical hand cannon
    169: (0, 289, 2, 0, 0, 2.33, 0),  # arcane double staff
    170: (1, 0, 0, 0, 0, 1.22, 0),  # amberwood branch bowblade
    171: (29, 472, 0, 0, 0, 0.911, 30),  # sunmane twin crescent glaive
    172: (17, 0, 0, 0, 0, 1.396, 0),  # knightly relic banner spear
    173: (-1, 5, 0, 0, 0, 1.392, 0),  # storm tuning fork spear
    174: (39, -89, 0, -20, 0, 0.66, -105),  # segmented whip sword
    175: (128, 24, -1, 0, 0, 0.653, 120),  # chain sickle
    176: (-1, -90, 0, 0, 0, 0.332, 0),  # bladed war fans
    177: (0, -9, 0, 0, 0, 1.063, 0),  # lantern flail
    178: (31, -81, 0, -18, 0, 0.579, 0),  # serpent coil whip
    179: (8, 320, 0, 0, 0, 0.657, 45),  # double ended twinblade
    180: (-130, 0, 0, 0, 0, 1.149, -90),  # circular ringblade
    181: (3, 18, 0, 0, 0, 0.51, 0),  # polarity war hammer
    182: (-13.5, 38, 1, -6, 0, 0.55, 135),  # gravity anchor weapon
    183: (-1, -116, 0, -2, 0, 0.218, 180),  # folding crescent bow
    184: (7, -52, 0, 0, 0, 0.432, 0),  # rune battle gauntlet
    185: (35, -191, -10, 3, 0, 0.222, 180),  # alchemist cannon
    186: (0, 0, -3, 0, 0, 0.874, 0),  # crystal prism staff
    187: (3, -4, 0, 5, 0, 0.456, 0),  # clockwork saw lance
    188: (73, -38, 0, -6, 0, 0.297, 75),  # living vine bow
    189: (-16, 0, 0, -8, 0, 0.897, 0),  # phoenix feather spear
    190: (-52, -52, 0, 6, 0, 1.015, 0),  # void glass greatblade
    191: (-105, -3, 0, 0, 0, 0.971, -90),  # radiant sun disc chakram
    192: (0, 48, 0, 0, 0, 0.777, 0),  # echo bell hammer
    193: (1, -222, 0, 0, 0, 0.886, 0),  # stormglass shield spear
}

# Extent and extra length of the wrap, transverse center (XZ), aspect ratio.
# Optionally end the taper sooner or later at the lateral edges, in mm.
# This leaves guards, pommels and decorative inlays outside the fingers.
WRAPS = {
    119: (40, 23, 0, 0, 1),
    120: (17, 45, 0, 0, 1),
    122: (36, 14, 1, 0, 1.91),
    123: (43, 18, 0, 0, 1, 30, 60),
    140: (12, 41, -1, 0, 2.3),
    141: (22, 32, 0, -4, 0.4),
    142: (18, 37, 0, 0, 1),
    145: (32, 23, 0, 0, 1.24),
    158: (36, 26, 0, 0, 1),
    163: (22, 26, 0, 0, 1),
    167: (24, 31, 0, 6, 1),
    168: (38, 22, 0, 0, 1),
    174: (40, 15, 0, 0, 1, 28, 34),
    175: (32, 16, 0, 0, 1, 35, 67),
    176: (7, 51, 28, 0, 3.6, 114, 191),
    179: (42, 15, 0, 0, 1),
    180: (18, 28, 0, -1, 0.38),
    181: (28, 26, 0, 0, 1),
    183: (18, 46, -23, -1, 2.25, 110, 177),
    184: (35, 22, 0, 0, 1),
    185: (16, 43, 9, 0, 1.62, 124, 209),
    188: (23, 36, -2, 11, 1, 65, 132),
    191: (17, 35, 0, 2, 0.34, 72, 128),
}

# Extend the wrap under the second palm before the pommel flares. Length
# added in millimeters, followed by the radius scale near the lower fingers.
TWO_HAND_GRIP = {
    144: (13, 0.92),
    145: (0, 0.943),
    146: (21, 1.0),
    147: (20, 0.975),
    148: (15, 0.905),
}

# Match the rear hand on long shafts. The original blade and pommel
# retain their proportions outside the two grips.
POLE_WRAPS = {
    134: 0.56,
    135: 0.61,
    136: 0.69,
    137: 0.57,
    138: 0.54,
    149: 1,
    150: 1.183,
    151: 0.865,
    152: 0.88,
    153: 0.965,
    154: 0.635,
    155: 0.68,
    156: 1.14,
    157: 0.91,
    160: 0.44,
    163: 0.61,
    169: 2.28,
    171: 1.1,
    172: 1.39,
    173: 0.95,
    187: 0.34,
}

# Two hands on a shorter haft. Additional room before the lower ornament
# and the radius gain at the second grip.
SHORT_WRAPS = {
    132: (0, 0.25),
    158: (0, 0.474),
    159: (0, 0.574),
    161: (0, 0.71),
    179: (89, 0.885),
    181: (95, 0.488),
    182: (102, 0.845),
    186: (0, 0.54),
    189: (0, 0.476),
    190: (119, 0.518),
    192: (0, 0.485),
    193: (52, 0.78),
}

# On irregular handles, place sections by hand between the ornaments.
SECTIONS = {
    125: (-34,),
    137: (-160, -54, 61, 153),
    140: (0, 24),
    163: (-136, -32, 27, 135),
    167: (-18,),
    174: (-18,),
    175: (-49, 37),
    169: (-325, -240, -158, -62, 57, 152),
    171: (-335, -240, -134, -55, 58, 135),
    179: (-78, -26, 62),
    182: (-87, -53, 24, 65),
    181: (-37, 28),
    185: (-18, 21),
    188: (-22, 31),
    192: (-147, -54, 61, 167),
}
# fmt: on


def profile(row):
    x, y, z, theta, alpha, gain, yaw = row
    a, b = np.deg2rad([theta, alpha])
    ca, sa, cb, sb = np.cos(a), np.sin(a), np.cos(b), np.sin(b)
    tilt = np.array([[ca, -sa, 0], [sa, ca, 0], [0, 0, 1]]) @ np.array(
        [[1, 0, 0], [0, cb, -sb], [0, sb, cb]]
    )
    c, s = np.cos(np.deg2rad(yaw)), np.sin(np.deg2rad(yaw))
    rotation = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]]) @ tilt
    return np.array([x, y, z]) * 0.001, rotation, gain


def fade(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2 * t)


def section(data, tri, height):
    """Split the triangles straddling a plane. Cut each edge only once.

    Rotate the three corners until the first is alone on its side of
    the plane, then triangulate the small triangle and the opposite quad.
    Keep shared positions and interpolate the original UVs on each chart.
    """
    d = data[:, 1] - height
    side = d[tri] < 0
    keep = side.min(1) == side.max(1)
    if keep.all():
        return data, tri
    mask = side[~keep]
    start = np.argmax(mask != (mask.sum(1) > 1)[:, None], axis=1)
    a, b, c = np.take_along_axis(tri[~keep], (start[:, None] + np.arange(3)) % 3, 1).T
    edges, index = np.unique(
        np.sort(np.r_[np.c_[a, b], np.c_[a, c]], axis=1), axis=0, return_inverse=True
    )
    x, y = edges.T
    u, v = data[x], data[y]
    t = d[x] / (d[x] - d[y])
    p = u + t[:, None] * (v - u)
    p[:, 1] = height
    p[:, 3:6] /= np.linalg.norm(p[:, 3:6], axis=1, keepdims=True).clip(min=1.0e-15)
    inserted = (t != 0) & (t != 1)
    ids = np.where(t == 0, x, y)
    ids[inserted] = np.arange(inserted.sum()) + len(data)
    h, k = ids[index.ravel()].reshape(2, -1)
    pieces = np.r_[np.c_[a, h, k], np.c_[h, b, c], np.c_[h, c, k]]
    good = (
        (pieces[:, 0] != pieces[:, 1])
        & (pieces[:, 0] != pieces[:, 2])
        & (pieces[:, 1] != pieces[:, 2])
    )
    return np.r_[data, p[inserted]], np.r_[tri[keep], pieces[good]]


def add_sections(visual, data, faces):
    # A long haft can have zero vertices within a hand's breadth of the
    # grip. Add only the rings required to return to the original shaft.
    if visual in SECTIONS or visual in WRAPS:
        for height in SECTIONS.get(visual, ()):
            data, faces = section(data, faces, height * 0.001)
    else:
        y = data[faces, 1]
        long = np.ptp(y, axis=1) > 0.070
        for height in [-0.160, -0.054, 0.061, 0.167]:
            if ((y.max(1) > height) & (y.min(1) < height) & long).any():
                data, faces = section(data, faces, height)
    if visual in POLE_WRAPS or visual in SHORT_WRAPS:
        heights = (142, 220, 350, 432) if visual in POLE_WRAPS else (52, 97, 171, 208)
        for mm in heights:
            height = -mm * 0.001
            y = data[faces, 1]
            if ((y.max(1) > height) & (y.min(1) < height) & (np.ptp(y, axis=1) > 0.042)).any():
                data, faces = section(data, faces, height)
    return data, faces


def connected_parts(data, triangles):
    """Use original corner numbers to follow separate pieces through cuts.

    Weld only to identify connected parts. Keep every UV split and hard
    edge in the exported mesh.
    """
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components

    positions, weld = np.unique(data[:, :3].round(6), axis=0, return_inverse=True)
    weld = weld.ravel()
    edges = weld[triangles][:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
    graph = coo_matrix((np.ones(len(edges)), edges.T), shape=(len(positions),) * 2)
    count, component = connected_components(graph, directed=False)
    labels = component[weld]
    first = np.full(count, len(labels))
    np.minimum.at(first, labels, np.arange(len(labels)))
    return first[labels]


def sculpt(p, scale, visual, pieces):
    """Stretch the grip between its guards and taper back into the stock."""
    x, y, z = p.T * 1000.0
    r = np.hypot(x, z)
    band, lift, u, v, skew, *limits = WRAPS.get(visual, (42, 0, 0, 0, 1.0))
    lo, hi = limits or (62, 140)
    t = y + lift * np.clip(y / band, -1.0, 1.0) * (1 - fade(76.0, 208.0, abs(y)))
    if visual == 123:
        # At the narrowest point of the swept guard allow room for
        # the offhand wrist during the backswing.
        flare = 1.0 + 0.1 * fade(41.0, 61.0, -x) * (1.0 - fade(40.0, 105.0, abs(y)))
        x, z = x * flare, z * flare
    strength = (1 - fade(69 if visual == 183 else 54, 164, np.abs(t - 4))) * (1 - fade(lo, hi, r))
    # Leave the vine bow's offset string at its braced distance.
    if visual == 188:
        strength *= 1.0 - fade(27.0, 59.0, -z)
    if visual == 185:
        # Keep the strap straight from its rear loop to the muzzle.
        strap = np.isin(pieces, [0, 161, 1133])
        t[strap] = y[strap] + lift * (y[strap] - 299.0) / 374.0
        t[pieces == 120] = y[pieces == 120] + lift
        # Seat the front of the guard against the narrowed stock.
        x = x + 22.0 * (pieces == 99) * (1.0 - fade(62.0, 129.0, y)) * fade(-134.0, -56.0, x)
        x -= 3.0 * (pieces == 89) * (1.0 - fade(62.0, 116.0, x))
        strength = (1.0 - fade(18.0, 63.0, abs(y))) * np.isin(pieces, [7, 365, 1187])
    if visual == 174:
        # Bring the tassels out clear of the knuckles.
        outer = fade(29.0, 35.0, r) * (1.0 - fade(50.0, 160.0, r))
        rg = 1.0 + 32.0 * outer / np.maximum(r, 1.0) * (1.0 - fade(62.0, 134.0, abs(t)))
        x, z = x * rg, z * rg
    X = (x - u) * scale
    Z = (z - v) * scale * skew
    x, z = x + (X - x) * strength, z + (Z - z) * strength
    if visual in TWO_HAND_GRIP:
        length, radius = TWO_HAND_GRIP[visual]
        below = fade(42, 92, -t)
        t -= length * fade(48, 132, -t)
        taper = 1 + (radius - 1) * below * (1 - fade(152, 193, -t))
        x, z = x * taper, z * taper
    if visual in POLE_WRAPS:
        amount = fade(142, 218, -t) * (1 - fade(352, 436, -t))
        taper = 1 + (POLE_WRAPS[visual] - 1) * amount
        x, z = x * taper, z * taper
    if visual in SHORT_WRAPS:
        length, radius = SHORT_WRAPS[visual]
        # Do not pull the Void Glass quillon down with the wrap.
        region = 1 - fade(48, 75, np.hypot(x, z)) if visual == 190 else 1.0
        pull = length * fade(40, 108, -t) * region
        if visual == 181:
            pull *= 1 - fade(108, 327, -t)
        t -= pull
        taper = 1 + (radius - 1) * fade(48, 89, -t) * (1 - fade(171, 232, -t))
        taper = 1 + (taper - 1) * region
        x, z = x * taper, z * taper
    if visual in (132, 145, 154, 173, 181, 189, 190):
        # Fill the recess under the finger pads and retain the raised
        # rings. Leave the forward hand and both guards alone.
        depth = 289 if visual in POLE_WRAPS else 125
        region = 1 - fade(42, 76, np.abs(-t - depth))
        if visual in (181, 190):
            region *= 1 - fade(113, 152, -t)
        pad = 1 + 0.30 * region * (1 - fade(7.0, 15.5, np.hypot(x, z)))
        x, z = x * pad, z * pad
    if visual in (160, 187):
        # Preserve the swell between the wraps at haft scale.
        middle = fade(62, 148, -t) * (1 - fade(148, 225, -t))
        x, z = x * (1 - 0.36 * middle), z * (1 - 0.36 * middle)
    if visual == 182:
        # Distribute the longer handle along the run of chain between
        # the eyelets. The center wrap must not squeeze individual links.
        links = np.isin(pieces, (27, 157, 190, 217, 267, 485, 519, 624, 870, 1200, 1512))
        for i, axis in ((0, x), (2, z)):
            axis[links] = p[links, i] * 1000
        t[links] = y[links] - length * (315 - y[links]) / 507
    return np.column_stack((x, t, z)) * 0.001


def area(v, triangles):
    a, b, c = v[triangles].transpose(1, 0, 2)
    return np.cross(b - a, c - a)


def fit(visual, source, target):
    if target.exists():
        raise FileExistsError(target)
    doc, blob = ea.read_glb(source)
    mesh = doc["meshes"][0]["primitives"][0]
    if (
        len(doc["meshes"]) != 1
        or len(doc["bufferViews"]) != 5
        or mesh["attributes"] != {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}
        or mesh["indices"] != 3
    ):
        raise ValueError(f"Unexpected layout for {source.name}")
    data = np.column_stack([ea.accessor_array(doc, blob, j) for j in range(3)]).astype(float)
    triangles = ea.accessor_array(doc, blob, 3).astype(int).reshape(-1, 3)
    center, rot, gain = profile(FITS[visual])
    data[:, :3] = (data[:, :3] - center) @ rot.T
    data[:, 3:6] = data[:, 3:6] @ rot.T
    data, triangles = add_sections(visual, data, triangles)
    pieces = connected_parts(data, triangles) if visual in (182, 185) else None
    original = data[:, :3]
    points = sculpt(original, gain, visual, pieces)
    if visual == 163:
        points[:, 1] += 0.1
    points = points.astype("<f4")
    before = area(original, triangles)
    after = area(points.astype(float), triangles)
    if np.any(np.sum(before * after, axis=1) <= 0):
        raise ValueError(f"Collapsed or inverted face on {source.name}")

    # Transform the normals with the inverse transpose of the local
    # deformation. Keep painted highlights and hard splits along the blade.
    step = 1e-6
    gradient = np.stack(
        [
            (
                sculpt(original + axis, gain, visual, pieces)
                - sculpt(original - axis, gain, visual, pieces)
            )
            / (2 * step)
            for axis in np.eye(3) * step
        ],
        axis=1,
    )
    if np.min(np.linalg.det(gradient)) <= 0:
        raise ValueError(f"Noninvertible fit on {source.name}")
    normals = np.linalg.solve(gradient, data[:, 3:6, None])[:, :, 0]
    # Four of the imports have zero normals at isolated corners. Follow
    # their largest incident face on that UV chart, including two-sided fins.
    for index in np.flatnonzero(np.linalg.norm(normals, axis=1) < 1e-8):
        incident = after[(triangles == index).any(axis=1)]
        normals[index] = incident[np.linalg.norm(incident, axis=1).argmax()]
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    if not np.isfinite(normals).all():
        raise ValueError(f"Invalid normals on {source.name}")

    # The imported texture precedes the four mesh accessors.
    texture = doc["bufferViews"][0]
    out = ea.EquipmentGLB()
    out.doc = doc
    doc["bufferViews"] = []
    doc["accessors"] = []
    out.view(blob[: texture["byteLength"]])
    out.accessor(points, "VEC3", target=34962, bounds=True)
    out.accessor(normals.astype("<f4"), "VEC3", target=34962)
    out.accessor(data[:, 6:].astype("<f4"), "VEC2", target=34962)
    out.accessor(triangles.astype("<u4").ravel(), "SCALAR", target=34963)
    out.write(target)
    return {
        "vertices": len(points),
        "triangles": len(triangles),
        "bytes": target.stat().st_size,
        "sha256": hashlib.sha256(target.read_bytes()).hexdigest(),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("stage", type=Path)
    args = parser.parse_args()
    registry = Path(__file__).resolve().parents[2] / "godot-client/data/actors/equipment.json"
    models = json.loads(registry.read_text(encoding="utf-8"))["models"]
    sources = {i: args.source / Path(models[f"0:{i}"]["scene"]).name for i in FITS}
    # Hash the ordered collection so a second taper can never be applied
    # silently to a fitted piece, including weapons that share a socket.
    digest = hashlib.sha256()
    for visual, source in sorted(sources.items()):
        digest.update(f"{visual}/{source.name} ".encode())
        digest.update(hashlib.sha256(source.read_bytes()).digest())
    if digest.hexdigest() != "dee8377decad787c7c6b0b0a1251ca64a6a19a8c0bd21c5d22cb3d83d3dd5e5f":
        raise ValueError("Expected the original 78 rigid weapons from 25fc16ae")
    args.stage.mkdir(parents=True, exist_ok=False)
    receipt = {}
    for visual, source in sources.items():
        receipt[source.stem] = fit(visual, source, args.stage / source.name)
    (args.stage / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"Fitted {len(receipt)} weapons in {args.stage}")


if __name__ == "__main__":
    main()
