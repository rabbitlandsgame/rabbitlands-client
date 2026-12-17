"""Cloth and leather charts for the imported Human lower wardrobe in bind space."""

import numpy as np
import cv2
from human_wardrobe_fabric import smooth, line, piping, TAU


def border(x, along, width=0.005):
    # Two rows of hand stitching on seams facing the light.
    s = np.abs(x)
    seam = -0.33 * line(s, 0.0024) + 0.117 * line(s - 0.003, 0.0020)
    thread = 0.19 * line(s - width, 0.00089) * smooth(-0.2, 0.35, np.sin(along * (TAU / 0.007)))
    return seam + thread


def trousers(angle, y):
    # Mirrored leg, from front (0) around the hip (pi/2) to inseam.
    t = angle
    x = 0.076 * t
    base = 0.945 - 0.11 * (np.cos(t - 2.25) * 0.5 + 0.5)
    base -= 0.07 * smooth(-0.36, -1.29, t)
    # The piping continues from the upper side seam to just inside the boot.
    side = x - 0.119 - 0.008 * np.sin(9.5 * y + 0.45)
    piping_edge = np.abs(side) - 0.0105
    base -= 0.16 * smooth(0.002, -0.001, piping_edge)
    base += 0.62 * border(piping_edge, y, 0.0037)
    base += 0.066 * line(side, 0.0036)
    # Sewn kneecap panel, broad enough to follow a flexed knee.
    lateral = np.abs(x + 0.002) - 0.087
    edge = np.maximum(lateral, np.abs(y - 0.566 - 0.018 * np.sin(t + 0.85) * np.cos(t)) - 0.096)
    patch = smooth(0.002, -0.001, edge)
    base -= 0.087 * patch
    base += border(edge, x + y)
    base += 0.044 * line(edge + 0.011, 0.004)
    base += 0.040 * line(y - 0.55, 0.065) * line(x, 0.075)
    # Wear creases above the knee, diagonal folds from hip and crotch,
    # and smaller compressions above the cuff and behind the knee.
    for at, slope, length, width, power in [
        (0.175, -0.07, 0.15, 0.006, 0.14),
        (0.199, 0.11, 0.17, 0.007, 0.15),
        (0.221, -0.10, 0.17, 0.006, 0.13),
        (0.276, 0.08, 0.16, 0.01, 0.095),
        (0.320, 0.15, 0.19, 0.013, 0.11),
        (0.354, -0.18, 0.18, 0.010, 0.098),
        (0.401, 0.08, 0.18, 0.009, 0.20),
        (0.430, -0.23, 0.152, 0.010, 0.15),
        (0.474, 0.19, 0.145, 0.007, 0.098),
        (0.630, -0.18, 0.142, 0.007, 0.119),
        (0.682, -0.26, 0.145, 0.013, 0.126),
        (0.718, 0.34, 0.114, 0.009, 0.108),
        (0.826, 0.58, 0.107, 0.015, 0.092),
        (0.888, 0.26, 0.121, 0.013, 0.157),
        (0.933, -0.27, 0.092, 0.01, 0.112),
        (0.968, 0.37, 0.105, 0.01, 0.136),
        (0.995, -0.38, 0.104, 0.008, 0.114),
    ]:
        wrinkle = y - at - slope * x + 0.007 * np.sin(t * 3 + at * 24)
        base -= (
            power
            * (line(wrinkle, width) - 0.61 * line(wrinkle - width * 1.6, width * 1.12))
            * line(x, length)
        )
    for at in [0.500, 0.532, 0.585, 0.624]:
        wrinkle = y - at + 0.014 * np.sin(3 * t + at * 90)
        base -= (
            0.14
            * (line(wrinkle, 0.008) - 0.53 * line(wrinkle - 0.013, 0.010))
            * (0.5 - 0.5 * np.cos(t)) ** 3
        )
    # Pocket welt and rivets.
    pocket = (y - 0.967) + (x - 0.067) * 0.86
    fade = smooth(0.009, 0.024, x) * smooth(0.110, 0.094, x)
    base += (border(pocket, x) - 0.17 * line(pocket + 0.006, 0.009)) * fade
    for u in [0.016, 0.099]:
        base += stud(np.hypot(x - u, pocket), 0.004)
    base -= 0.09 * smooth(0.961, 1.052, y)
    return base


def stud(r, radius):
    return -0.32 * line(r, radius * 1.3) + 0.59 * line(r, radius * 0.76) + 0.18 * line(r - radius, 0.001)


def strap(base, t, y, level, span, angle):
    # Broad straps and a keeper. The outside of each leg carries a small
    # rounded buckle, with the tongue crossing the strap.
    d = y - level - 0.006 * np.cos(t + 1.0)
    along = (t - angle) * 0.052
    seam = np.abs(d) - span
    base -= 0.22 * line(seam - 0.003, 0.0046)
    strap = 0.65 + 0.11 * np.sin(67 * along + 32 * d) + border(seam, along, 0.0039)
    strap += 0.14 * line(seam + 0.0045, 0.0014)
    base = np.where(seam < 0.001, strap, base)
    radius = np.maximum(np.abs(along) - 0.011, np.abs(d) - span - 0.001)
    base += 0.35 * line(radius, 0.0023) - 0.27 * line(radius - 0.0036, 0.0021)
    base += 0.29 * line(d, 0.0016) * smooth(0.013, 0.010, np.abs(along + 0.003))
    base += (
        0.16 * line(along + 0.020, 0.003) - 0.26 * line(np.abs(along + 0.020) - 0.005, 0.002)
    ) * smooth(0.021, 0.014, abs(d))
    base += stud(np.hypot(along + 0.035, d), 0.0032)
    return base


def boots(sex, t, y):
    # Toe cap, raised vamp, side counter, stitched welt and darker outsole.
    cuff = 0.365 if sex == "male" else 0.384
    along = t * 0.052
    base = 0.926 - 0.092 * np.sin(3 * t + 2 * y) - 0.039 * np.cos(5 * t)
    base -= 0.12 * line(y - 0.158, 0.055)
    base -= 0.125 * smooth(0.084, 0.048, y)
    front = 0.5 + 0.5 * np.cos(t)
    for level in [0.081, 0.102, 0.149, 0.171, 0.184, 0.230]:
        ripple = y - level + 0.014 * np.cos(t * 2.0 + level * 38.0) + 0.010 * np.sin(t + level * 16)
        base -= 0.167 * (line(ripple, 0.005) - 0.72 * line(ripple - 0.006, 0.007)) * (1.0 - 0.6 * front**3)
    # Front tongue and a reinforced strip at either side of the shaft.
    seam = abs(along) - 0.026 - 0.019 * smooth(0.185, 0.075, y)
    tongue = smooth(0.005, -0.003, seam)
    base -= 0.114 * tongue
    base += border(seam, y) * smooth(0.043, 0.088, y)
    base += border(np.abs(along) - 0.104, y) * 0.74 * smooth(0.034, 0.094, y)
    # Six pairs of eyelets, with crossed ties curving round the shin.
    for i in range(6):
        level = 0.154 + 0.022 * i
        base += stud(np.hypot(np.abs(along) - 0.016, y - level), 0.0043)
        if i == 5:
            continue
        for sign in [-1, 1]:
            cord = y - level - 0.011 + sign * 0.6875 * along
            base += (-0.36 * line(cord + 0.001, 0.0038) + 0.43 * line(cord - 0.001, 0.00175)) * smooth(
                0.019, 0.014, np.abs(along)
            )
    base = strap(base, t, y, 0.121, 0.010, 0.87)
    base = strap(base, t, y, cuff - 0.080, 0.012, 0.79)
    # A fold-over cuff with the same diamond stitch as the shirt collar.
    d = cuff - y
    seam = d - 0.049
    band = 0.817 - 0.14 * line(d - 0.010, 0.006) + border(seam, along, 0.0041)
    strip = piping(d - 0.009, along, 0.026)
    band = np.where((d > 0.009) & (d < 0.035), strip, band)
    band += 0.17 * line(d - 0.036, 0.0014) - 0.18 * line(d - 0.039, 0.0019)
    base -= 0.18 * line(seam, 0.005)
    base = np.where(seam < 0, band, base)
    base -= 0.16 * line(abs(t) - 0.27, 0.033) * smooth(0.103, 0.067, y)
    welt = y - (0.027 if sex == "male" else 0.025)
    base -= 0.20 * line(welt, 0.0021)
    base += 0.13 * line(welt - 0.0031, 0.0013)
    sole = 0.44 + 0.13 * line(welt + 0.004, 0.0017) - 0.13 * line(welt + 0.009, 0.0021)
    return np.where(welt < -0.003, sole, base)


def belt(sex, t, y):
    # The belt rises towards the back. Its original buckle sits on the
    # midline, independent of the boots equipped on the other end of the rig.
    along = t * 0.139
    middle = 1.080 if sex == "male" else 1.073
    d = y - middle - (0.017 if sex == "male" else 0.009) * (0.5 - 0.5 * np.cos(t))
    edge = np.abs(d) - 0.023
    base = 0.73 + 0.084 * np.sin(t * 12 + 0.6) + 0.063 * np.cos(47 * along + 53 * y)
    base += 0.9 * border(edge, along)
    base += 0.10 * line(edge + 0.004, 0.0021)
    for x in [0.051, 0.075, 0.099, 0.130, 0.346]:
        r = np.hypot(np.abs(along) - x, d)
        base += stud(r, 0.0037)
    ring = np.maximum(np.abs(along) - 0.038, abs(d) - 0.020)
    base -= 0.22 * line(ring - 0.004, 0.0032)
    base += 0.45 * line(ring, 0.0037)
    base += 0.32 * line(d, 0.0025) * smooth(0.039, 0.027, abs(along))
    return base


def hardware(sex, t, y, waist):
    """Rounded brass edges, a pin and rivets. Alpha protects metal from leather dye."""
    mask = np.zeros_like(t)
    light = np.zeros_like(t)

    def inlay(distance, radius, glint):
        a = smooth(radius + 0.0006, radius - 0.0006, np.abs(distance))
        bevel = line(distance + radius * 0.23, radius * 0.55)
        value = 0.33 + 0.22 * glint + 0.30 * bevel + 0.13 * line(distance + radius * 0.68, radius * 0.20)
        light[:] = np.where(a > mask, value, light)
        mask[:] = np.maximum(mask, a)

    def buckle(x, h, width, height, radius):
        # A round corner on a rectangular frame, with a central tongue.
        corner = radius * 1.72
        a = abs(x) - width + corner
        b = abs(h) - height + corner
        ring = np.hypot(a.clip(min=0), b.clip(min=0)) + np.maximum(a, b).clip(max=0) - corner
        glint = 0.56 + 0.28 * np.cos(x * 134 - h * 153) + 0.17 * np.sin(271 * h + x * 202)
        inlay(ring, radius, glint)
        pin = np.hypot((abs(x + width * 0.04) - width).clip(min=0), h)
        inlay(pin, radius * 0.62, glint + 0.24)

    def rivet(x, h, radius):
        inlay(np.hypot(x, h), radius, 0.66 + 0.27 * np.cos(x * 520 - h * 610))

    if waist:
        along = t * 0.139
        h = y - (1.080 if sex == "male" else 1.073)
        h -= (0.017 if sex == "male" else 0.009) * (0.5 - 0.5 * np.cos(t))
        buckle(along, h, 0.038, 0.0185, 0.0037)
        for x in [0.051, 0.075, 0.099, 0.130, 0.346]:
            rivet(abs(along) - x, h, 0.0033)
    else:
        for i in range(6):
            # Eyelets retain a dark centre for the lace.
            ring = np.hypot(abs(t * 0.052) - 0.016, y - 0.154 - 0.022 * i)
            inlay(ring - 0.0034, 0.00105, 0.56)
        cuff = 0.365 if sex == "male" else 0.384
        for level, span, angle in [(0.121, 0.010, 0.87), (cuff - 0.080, 0.012, 0.79)]:
            h = y - level - 0.006 * np.cos(t + 1.0)
            x = (t - angle) * 0.052
            buckle(x, h, 0.011, span + 0.001, 0.0023)
            rivet(x + 0.035, h, 0.0029)
    return mask, light


def atlas(sex):
    y, x = np.mgrid[:884, :512] + 0.5
    angle = (x - 256.0) / 422 * TAU
    pants = trousers(angle, 1.11 - y / 872.0)
    shoes = boots(sex, angle, 0.419 - y / 2020.0)
    fasteners = hardware(sex, angle, 0.419 - y / 2020.0, False)
    y, x = np.mgrid[:140, :1024] + 0.5
    waist = belt(sex, (x - 512.0) / 927 * TAU, 1.164 - y * 0.00125)
    clasp = hardware(sex, (x - 512.0) / 927 * TAU, 1.164 - y * 0.00125, True)
    value = np.vstack([np.hstack([pants, shoes]), waist])
    y, x = np.mgrid[:1024, :1024]
    value += (
        0.013 * np.sin(x * 2.65 + y * 0.32)
        + 0.014 * np.sin(y * 1.43 + x * 0.38)
        + 0.012 * np.sin(y * 2.54 - x * 0.53)
    )
    # Opaque glTF base colour. The runtime can sample the very same
    # atlas as a detail layer to bring back the undyed metal in one pass.
    mask, highlight = [
        np.vstack([np.hstack([np.zeros_like(pants), a]), b]) for a, b in zip(fasteners, clasp)
    ]
    brass = highlight[:, :, None] * [0.60, 0.90, 1.17]  # OpenCV BGR order
    rgb = value[:, :, None] + (brass - value[:, :, None]) * mask[:, :, None]
    pic = np.round(np.clip(np.dstack([rgb, mask]), 0, 1) * 255).astype("uint8")
    ok, b = cv2.imencode(".png", pic, [cv2.IMWRITE_PNG_COMPRESSION, 9])
    if not ok:
        raise ValueError("Failed to encode the leather atlas")
    return b.tobytes()


def lower_charts(points, faces, sex, part):
    x, y, z = points.T
    # The shaft and trouser leg each follow the centres measured at a few
    # heights on their own imported mesh. Mirror the charts at the midline.
    if part == "wardrobe_belt":
        phi = np.arctan2(x * 0.78, z + 0.012)
        w = 927
    elif part == "wardrobe_pants":
        heights = [0.37, 0.53, 0.61, 0.70, 0.80, 0.90, 1.10]
        mid_x, mid_z = (
            (
                [0.092, 0.091, 0.088, 0.087, 0.086, 0.085, 0.084],
                [-0.071, -0.05, -0.031, -0.025, -0.02, -0.027, -0.022],
            )
            if sex == "male"
            else (
                [0.092, 0.087, 0.080, 0.084, 0.091, 0.09, 0.083],
                [-0.053, -0.027, -0.008, 0.002, 0.001, -0.015, -0.013],
            )
        )
        phi = np.arctan2(abs(x) - np.interp(y, heights, mid_x), (z - np.interp(y, heights, mid_z)) * 0.85)
        w = 422
    else:
        mid_x = np.interp(y, [0.00, 0.09, 0.18, 0.35], [0.100, 0.092, 0.089, 0.094])
        mid_z = (-0.060 if sex == "male" else -0.044) + 0.008 * smooth(0.11, 0.05, y)
        phi = np.arctan2(abs(x) - mid_x, (z - mid_z) * 0.88)
        w = 422
    # Choose the nearest repeat of the chart to each face centre.
    anchor = np.angle(np.exp(1j * phi[faces]).mean(1))
    wraps = np.rint((anchor[:, None] - phi[faces]) / TAU).astype(int)
    keys, idx = np.unique(np.c_[faces.ravel(), wraps.ravel()], axis=0, return_inverse=True)
    ids, reps = keys.T
    pos = (phi[ids] / TAU + reps) * w
    if part == "wardrobe_belt":
        u = np.clip(512 + pos, 4, 1020)
        v = 884 + np.clip((1.164 - y[ids]) / 0.00125, 4, 136)
    else:
        u = np.clip(256 + pos, 4, 508)
        if part == "wardrobe_pants":
            v = (1.11 - y[ids]) * 872
        else:
            u += 512
            v = (0.419 - y[ids]) * 2020
        v = np.clip(v, 4, 880)
    return ids, idx.ravel().astype("<u2"), (np.column_stack([u, v]) / 1024).astype("<f4")
