"""Bake the portrait shader's dimensionless RGBA response tables.

The imported heads remain the sole geometry source. These are optical
coefficients in a front projection of their rest surfaces, in millimetres.
They contain no skin colour, eye, eyebrow, hair, expression or illumination.
R is local contrast (0.625 neutral), G warm/cool pigment (0.5 neutral),
B specular response and A micro-relief (0.5 neutral). See rl_skin.gdshader.
Run from any directory with Python, NumPy and Pillow.
"""
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "godot-client/assets/actors/native/rl_head_textures"
SIZE = 512
# Measurements of the common UV landmarks carried by the imported skin.
# Half-width to the eye, tear duct and corner, upper/lower lash-line
# heights, tip, alar fold, lip seam, lip half-width, mental sulcus.
LANDMARKS = {
    "female": (32.2, 17.0, 47.5, 5.1, 5.5, 29.8, 39.5, 65.1, 24.6, 80.0),
    "male": (28.5, 15.1, 42.1, 3.3, 4.8, 39.7, 46.0, 64.4, 24.0, 76.0),
}


def response(sex):
    eye, duct, tail, top, bottom, tip, wing, mouth, corner, chin = LANDMARKS[sex]
    female = sex == "female"
    # Coordinates map directly to CUSTOM0.xyz before the identity targets.
    v = (np.arange(SIZE, dtype=np.float64) + 0.5) * (160.0 / SIZE)
    sx, y = np.meshgrid(v - 80.0, v - 44.0)
    x = np.abs(sx)
    channels = np.zeros((4, SIZE, SIZE), dtype=np.float64)

    def wash(mask, contrast=0, warmth=0, gloss=0, height=0):
        for plane, weight in zip(channels, (contrast, warmth, gloss, height)):
            if weight:
                plane += mask * weight

    def oval(u, v, width, height, slope=0):
        return np.exp(-np.square((x - u) / width) - np.square((y - v - (x - u) * slope) / height))

    def line(start, end, thickness, arc=0.0):
        dx, dy = end[0] - start[0], end[1] - start[1]
        u = ((x - start[0]) * dx + (y - start[1]) * dy) / (dx * dx + dy * dy)
        u = np.clip(u, 0, 1)
        bend = arc * 4 * u * (1 - u)
        dist = np.square(x - start[0] - u * dx) + np.square(y - start[1] - u * dy - bend)
        return np.exp(-dist / thickness**2) * (0.18 + 0.82 * 4 * u * (1 - u))

    # A neutral orbital rim. Lash colour and blink attenuation stay in the
    # shader. The two opposing arcs give a soft bevel to the lower lid.
    half_span = (tail - duct) / 2
    t = (x - eye) / half_span
    arch = np.maximum(0, 1.0 - t * t)
    central = np.exp(-np.power(t * 0.98, 6))
    lash = -top * arch - 0.78 * t
    lower = bottom * arch - 0.64 * t + 0.32
    wash(oval(eye, -4.6, 23, 12.3, -0.2), -0.155, 0.088)
    wash(oval(eye - 10, -9.0, 10.7, 9.3, -0.22), -0.145, 0.09)
    wash(oval(eye + 6, -16, 14, 5, -0.18), 0.18, -0.06, 0.09)
    wash(oval(eye, 7.8, 19.5, 7.8, -0.08), -0.112, -0.17)
    wash(oval(duct, 1.3, 4.5, 3.1), -0.22, 0.23, 0.32)
    wash(oval(tail, -1.2, 6.0, 3.0, -0.34), -0.29, 0.15)
    wash(central * np.exp(-np.square((y - lash + 0.4) / 1.7)), -0.39, 0.08, 0, -0.08)
    wash(central * np.exp(-np.square((y - lash + 2.6) / 1.55)), 0.21, 0.07, 0.12)
    wash(central * np.exp(-np.square((y - lash + 4.9 + t) / 0.96)), -0.30, 0.09, 0, -0.13)
    wash(central * np.exp(-np.square((y - lower + 0.4) / 0.76)), -0.25, 0.19, 0.13)
    wash(central * np.exp(-np.square((y - lower - 1.2) / 1.12)), 0.23, 0.07, 0.34, 0.08)
    wash(central * np.exp(-np.square((y - lower - 3.0) / 1.05)), -0.105, 0.05, 0, -0.05)
    wash(line((duct + 2, 5), (eye + 6, 10.5), 1.58, 2.85), -0.092, -0.05)
    wash(line((tail - 3, -1.8), (tail + 8.3, -5.0), 1.22, 0.7), -0.24, 0.04)

    # Planes follow the tip and wings. Keep the centre of the bridge clear
    # of directional shadows so the same face works by daylight or torch.
    wash(oval(0, 2, 7.3, 17.2), 0.10, -0.09, 0.14)
    wash(oval(10.5, 14.0, 5.0, 19.5), -0.095, 0.055)
    wash(oval(0, tip, 13.2, 8.8), 0, 0.22, 0.23)
    wash(oval(0, tip - 1.3, 4.8, 3.4), 0.10, 0, 0.32)
    wash(oval(9.2, wing, 5.3, 2.1, -0.21), -0.59, 0.22, 0, -0.11)
    wash(oval(0, wing + 2.0, 13.3, 3.3), -0.126, 0.11)
    wash(oval(14.1, wing - 3.6, 3.4, 2.9), 0.115, 0.11, 0.23)
    wash(line((13.6, wing - 8.0), (17.6, wing + 0.1), 1.38, -1.0), -0.17, 0.08, 0, -0.07)
    wash(line((18, wing + 1), (29, mouth + 4), 3.8, -3.0), -0.07 if female else -0.12, 0.06)
    wash(oval(40.0, 24.0, 18.0, 14.0, -0.35), 0.04, 0.20 if female else 0.12, 0.05)
    wash(oval(45, 16, 11.0, 5.8, -0.34), 0.085, -0.1, 0.09)
    wash(oval(48.5, 46, 11.0, 18.0, -0.8), -0.085, 0.07)
    wash(oval(0, -28, 24, 15), 0.054, -0.038, 0.11)

    # Cupid's bow, vermilion border, the two corners and the chin break.
    philtrum = (wing + mouth - 7.0) * 0.5
    wash(oval(0, philtrum, 3.4, 5.5), -0.13, 0.04)
    wash(oval(4.1, philtrum, 1.9, 5.7, 0.26), 0.104, 0, 0.05)
    u = x / corner
    extent = np.exp(-np.power(0.98 * u, 8))
    seam = mouth - 0.93 * u + 0.40 * np.cos(u * 7)
    bow = mouth - (10.0 if female else 7.35) * (1 - u * u) + 2.1 * np.exp(-np.square(x / 3.2))
    wash(extent * np.exp(-np.square((y - bow + 1.0) / 1.1)), 0.14, 0.08, 0.22, 0.075)
    wash(extent * np.exp(-np.square((y - mouth + 3.3) / 4.5)), -0.13, 0.108)
    wash(extent * np.exp(-np.square((y - seam) / 0.99)), -0.45, 0.108, 0, -0.13)
    wash(oval(corner - 0.3, mouth, 4.3, 2.4, 0.15), -0.35, 0.14, 0, -0.07)
    wash(oval(0, mouth + (5.7 if female else 4.0), 14.1, 3.2), 0.115, 0.09, 0.34)
    wash(oval(0, chin, 15.0, 3.9), -0.164, -0.034)
    wash(oval(0, chin + 11, 19.7, 9.5), 0.078, 0.038, 0.067)
    # Fine, directional relief is filtered by the mip chain. It is strongest
    # on the lip pads and almost absent at the temples and on the forehead.
    furrows = np.sin((sx - sx * (y - mouth) * 0.012) * 4.9 + np.cos(sx * 1.31))
    wash(furrows * oval(0, mouth + 4.1, 16.2, 4.2), 0.045, 0, 0.071, 0.034)
    wash(np.sin((y + sx * 0.3) * 2.0 + np.cos(x * 1.16) + y * 0.09) *
         oval(42.0, 26.0, 23.0, 25.0, -0.6), 0.012, 0.006, 0.014, 0.004)
    # Smoothly vanish before the hairline, temple, ear and jaw boundaries.
    fade = np.clip((72 - x) / 17.0, 0.0, 1.0) * np.clip((y + 44) / 14, 0.0, 1.0)
    fade *= np.clip((113 - y - 0.5 * x) / 18.0, 0.0, 1.0)
    channels *= fade**2 * (3 - 2 * fade)
    channels[0] = (1.0 + channels[0]) * 0.625
    channels[1] += 0.5
    channels[3] += 0.5
    return np.rint(np.clip(channels, 0, 1) * 255).astype(np.uint8).transpose(1, 2, 0)


if __name__ == "__main__":
    for family in LANDMARKS:
        texture = Image.fromarray(response(family))
        texture.save(OUTPUT / f"head_{family}_relief.png", compress_level=9)
