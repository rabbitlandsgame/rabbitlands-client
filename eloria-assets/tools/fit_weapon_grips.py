"""Fit the rigid weapon handles to the two Human palms.

Run against the native equipment/ directory at 25fc16ae in a separate
checkout or extracted source tree. The output directory must be new.
Both hands use the same mesh. The five bows are fitted separately.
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
    184: (7, -52, 0, 0, 0, 0.432, 0),  # rune battle gauntlet
    185: (35, -191, -10, 3, 0, 0.222, 180),  # alchemist cannon
    186: (0, 0, -3, 0, 0, 0.874, 0),  # crystal prism staff
    187: (3, -4, 0, 5, 0, 0.456, 0),  # clockwork saw lance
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
    184: (35, 22, 0, 0, 1),
    185: (16, 43, 9, 0, 1.62, 124, 209),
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
    strength = (1 - fade(54, 164, np.abs(t - 4))) * (1 - fade(lo, hi, r))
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


# Rail frame (roll and elevation), limb root, string notch, spring travel
# in degrees, and the forward stroke of the nut. Distances are in mm.
# Islands are keyed by the first original UV corner, as in connected_parts.
CROSSBOWS = {
    # angles, pivot, notch, sweep, throw, limbs, string, ties, bolt
    139: (
        (-135, -38),
        (33, 450),
        (194, 320),
        24,
        168,
        (26, 46, 111, 374),
        (133, 137),
        (357, 772),
        (90, 251),
    ),
    166: (
        (180, 0),
        (28, 529),
        (149, 478),
        16,
        85,
        (58, 143, 157, 206),
        (76, 385, 661, 943, 1263),
        (10, 111, 150, 338, 540, 609, 749),
        (546,),
    ),
    167: ((-90, -2), (35, 497), (142, 428), 15, 71, (24, 339, 116, 180), (538, 894), (), (1214,)),
}


def rail_frame(angles):
    roll, tilt = np.deg2rad(angles)
    a = np.array([np.cos(roll), 0, np.sin(roll)])
    b = np.array([0, 1, 0])
    return np.stack(
        [np.cross(a, b), a * np.cos(tilt) - b * np.sin(tilt), b * np.cos(tilt) + a * np.sin(tilt)]
    )


# The Frontier model already has a guard with a curved trigger blade.
# For the four long stocks, reuse the weapon's own textured lock hardware
# for a short release lever within reach of the index finger. The table
# gives the original islands, two endpoints in the barrel frame (mm),
# and the width and thickness relative to the donor.
LEVERS = {
    166: ((849, 101), (5, -4, -20), (29, -45, -2.2), 0.68, 0.67),
    167: ((74,), (4, -4, -19), (27, -42, -6.5), 0.8, 0.58),
    168: ((120,), (5, -8, -7), (24, -48, 15.8), 1.2, 0.63),
    185: ((80,), (7, -34, 46), (6, -1, 49.8), 0.98, 0.47),
}
BARRELS = {168: (0, 11), 185: (0, 34)}
GRIP_MM = 980.429


def guard(points):
    """Seat the back of the guard between the index and middle fingers."""
    result = points.copy()
    y, z = points[:, 1:].T
    lower = fade(-6, -26, y)
    rear = 1 - fade(95, 123, z)
    hook = (1 - rear) * (1 - fade(137, 197, z)) * (1 - fade(15, 36, y))
    # Preserve the rounded lower loop as the back edge seats against
    # the stock. The bridge passes above the middle finger.
    shift = fade(260, 166, z)
    rim = np.maximum(fade(-22, -54, y), fade(139, 190, z))
    shift += 0.7 * rim * (fade(225, 87, z) - shift)
    result[:, 2] -= shift * (0.25 * z + 21)
    bridge = rear + (fade(172, 99, z) - rear) * fade(-23, -29, y)
    lip = fade(81, 70, z) * fade(4, -6, y) * (1 - lower)
    result[:, 2] -= bridge * (19 - 35 * lower - 5.5 * lip)
    result[:, 2] -= hook * (47 - 27 * lower) * (1 - fade(-25, -45, y))
    return result


def fit_trigger(visual, points, normals, tex, faces):
    basis = rail_frame(BARRELS[visual] if visual in BARRELS else CROSSBOWS[visual][0])
    ids = connected_parts(points, faces)
    rail = points.astype(float) @ basis.T * GRIP_MM
    if visual == 139:
        original = rail[ids == 0]
        step = 1.0e-4
        gradient = np.stack(
            [
                (guard(original + axis) - guard(original - axis)) / (2 * step)
                for axis in np.eye(3) * step
            ],
            axis=1,
        )
        if np.linalg.det(gradient).min() <= 0:
            raise ValueError("Folded trigger guard")
        n = np.linalg.solve(gradient, (normals[ids == 0] @ basis.T)[..., None])[..., 0] @ basis
        normals[ids == 0] = n / np.linalg.norm(n, axis=1, keepdims=True)
        before = area(points.astype(float), faces)
        points[ids == 0] = guard(original) @ basis / GRIP_MM
        if np.any((before * area(points.astype(float), faces)).sum(1) <= 0):
            raise ValueError("Inverted trigger guard")
        return points, normals, tex, faces

    islands, a, b, width, depth = LEVERS[visual]
    copy = faces[np.isin(ids[faces[:, 0]], islands)]
    use, remap = np.unique(copy, return_inverse=True)
    part = rail[use]
    center = (part.min(0) + part.max(0)) * 0.5
    stem = np.subtract(a, b)
    along = stem / np.linalg.norm(stem)
    across = np.cross(along, [0, 0, 1])
    across /= np.linalg.norm(across)
    scale = np.diag([width, np.linalg.norm(stem) / np.ptp(part[:, 1]), depth])
    axes = np.stack([across, along, np.cross(across, along)])
    lever = (part - center) @ scale @ axes + np.add(a, b) * 0.5
    n = normals[use] @ basis.T @ np.linalg.inv(scale) @ axes @ basis
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    return (
        np.vstack([points, (lever @ basis / GRIP_MM).astype("<f4")]),
        np.vstack([normals, n]),
        np.vstack([tex, tex[use]]),
        np.vstack([faces, remap.reshape(-1, 3) + len(points)]),
    )


def swing_arm(radius, depth, pivot, sweep):
    c, s = np.cos(sweep), np.sin(sweep)
    r, z = radius - pivot[0], depth - pivot[1]
    return (c - 1) * r - s * z, s * r + (c - 1) * z


def relax_limbs(points, groups, visual):
    """Release the paired limbs or the four arms of the Siege Great Crossbow."""
    _, pivot, notch, degrees, throw, arms, string, ties, _ = CROSSBOWS[visual]
    out = points.copy()
    # Each arm bends around the end of its socket. Leave the stock,
    # magazine, and the inner end of the spring in the grip frame.
    arm = np.isin(groups, arms)
    sweep = np.deg2rad(degrees)
    axis = (
        np.isin(groups[arm], (58, 143)).astype(int) if visual == 166 else np.zeros(arm.sum(), int)
    )
    radial = points[arm, axis]
    radius = abs(radial)
    bend = sweep * fade(pivot[0] - 7, pivot[0] + 22, radius)
    dr, dz = swing_arm(radius, points[arm, 2], pivot, bend)
    out[arm, axis] += np.sign(radial) * dr
    out[arm, 2] += dz
    out[np.isin(groups, ties), 2] += throw

    # The inside of each string follows the sliding catch. The outside
    # follows its notch, including the transverse ties between the arms.
    transverse = (189, 313, 1488) if visual == 166 else (1123, 1686) if visual == 167 else ()
    wire = np.isin(groups, string + transverse)
    xy = points[wire, :2]
    reach = np.abs(xy).max(1) if visual == 166 else abs(xy[:, 0])
    brace = np.isin(groups[wire], transverse)
    if visual == 139:
        # Project the rings along the original line to keep the round
        # string from flattening as it swings toward the fore-end.
        path = np.array(notch) - [24, 190]
        span = np.column_stack([reach - 24, points[wire, 2] - 190])
        weight = np.clip(span @ path / (path @ path), 0, 1)
    else:
        start = 30 if visual == 166 else 13
        weight = np.clip((reach - start) / (notch[0] - start - 4), 0, 1)
        if visual == 167:
            weight[brace] = (reach[brace] - 7) / (notch[0] - 7)
    dr, dz = swing_arm(*notch, pivot, sweep)
    direction = np.sign(xy)
    if visual == 166:
        direction *= np.abs(xy) >= reach[:, None]
    else:
        direction[:, 1] = 0
    out[wire, :2] += direction * (weight * dr)[:, None]
    advance = np.where(brace, 0, throw)
    out[wire, 2] += advance * (1 - weight) + dz * weight
    return out


def add_crossbow_action(out, visual, points, normals, faces):
    groups = connected_parts(points, faces)
    angles, _, _, _, _, arms, string, ties, bolt = CROSSBOWS[visual]
    if not set(arms + string + ties + bolt).issubset(groups):
        raise ValueError(f"Unexpected crossbow parts on {visual}")
    basis = rail_frame(angles)
    rail = points.astype(float) @ basis.T * GRIP_MM
    # A fired prop and the missile must never draw the same bolt.
    # Retract it inside the stock in both unloaded states. A positive
    # uniform scale preserves the faces, UVs, and normals.
    mask = np.isin(groups, bolt)
    pocket = {139: (0, 60, 300), 166: (0, 0, 460), 167: (0, 0, 510)}[visual]
    rail[mask] = pocket + (rail[mask] - rail[mask].mean(0)) * 0.08
    fired = relax_limbs(rail, groups, visual)
    step = 1.0e-4
    gradient = np.stack(
        [
            (relax_limbs(rail + axis, groups, visual) - relax_limbs(rail - axis, groups, visual))
            / (2 * step)
            for axis in np.eye(3) * step
        ],
        axis=1,
    )
    if np.min(np.linalg.det(gradient)) <= 0:
        raise ValueError(f"Invalid crossbow deformation on {visual}")
    braced = np.linalg.solve(gradient, (normals @ basis.T)[..., None])[..., 0] @ basis
    braced /= np.linalg.norm(braced, axis=1, keepdims=True)
    mesh = out.doc["meshes"][0]
    mesh["extras"] = {"targetNames": ["Empty", "Fired"]}
    mesh["weights"] = [0.0, 0.0]
    targets = []
    base = area(points.astype(float), faces)
    for positions, directions in ((rail, normals), (fired, braced)):
        delta = (positions @ basis / GRIP_MM - points).astype("<f4")
        delta[np.abs(delta) < 1.0e-10] = 0
        turn = (directions - normals).astype("<f4")
        turn[np.abs(turn) < 1.0e-8] = 0
        for amount in (0.25, 0.50, 0.75, 1.0):
            if np.any((base * area(points.astype(float) + amount * delta, faces)).sum(1) <= 0):
                raise ValueError(f"Crossed surface on {visual}")
        targets.append(
            {
                "POSITION": out.accessor(delta, "VEC3", target=34962, bounds=True),
                "NORMAL": out.accessor(turn, "VEC3", target=34962),
            }
        )
    mesh["primitives"][0]["targets"] = targets


def turn_cutlass_blade(points, normals, triangles):
    """Turn the blade around its seat in the guard, keeping the knuckle bow forward."""
    parts = connected_parts(points, triangles)
    blade = parts == parts[points[:, 1].argmax()]
    if points[blade, 1].min() < 0.08 or blade.all() or points[~blade, 1].max() > 0.1:
        raise ValueError("Unexpected Frontier Cutlass blade or hilt")
    # The blade sits 15 mm across and 2 mm forward of the handle axis.
    points[blade, 0] = 0.030 - points[blade, 0]
    points[blade, 2] = 0.004 - points[blade, 2]
    normals[blade, 0] *= -1
    normals[blade, 2] *= -1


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

    tex = data[:, 6:]
    if visual == 116:
        turn_cutlass_blade(points, normals, triangles)
    if visual == 139 or visual in LEVERS:
        points, normals, tex, triangles = fit_trigger(visual, points, normals, tex, triangles)
    # The imported texture precedes the four mesh accessors.
    texture = doc["bufferViews"][0]
    out = ea.EquipmentGLB()
    out.doc = doc
    doc["bufferViews"] = []
    doc["accessors"] = []
    out.view(blob[: texture["byteLength"]])
    out.accessor(points, "VEC3", target=34962, bounds=True)
    out.accessor(normals.astype("<f4"), "VEC3", target=34962)
    out.accessor(tex.astype("<f4"), "VEC2", target=34962)
    out.accessor(triangles.astype("<u4").ravel(), "SCALAR", target=34963)
    if visual in CROSSBOWS:
        add_crossbow_action(out, visual, points, normals, triangles)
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
    if digest.hexdigest() != "939b3bbe5f86d93cf54f1d12319cf047328a2b7e2984068bc8caa34602779fd7":
        raise ValueError("Expected the original 75 rigid weapons from 25fc16ae")
    args.stage.mkdir(parents=True, exist_ok=False)
    receipt = {}
    for visual, source in sources.items():
        receipt[source.stem] = fit(visual, source, args.stage / source.name)
    (args.stage / "receipt.json").write_text(
        json.dumps(receipt, indent=2) + "\n", encoding="utf-8"
    )
    print(f"Fitted {len(receipt)} weapons in {args.stage}")


if __name__ == "__main__":
    main()
