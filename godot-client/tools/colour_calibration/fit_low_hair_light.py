"""Fit direct diffuse and highlight visibility from low_hair_light_calibration.gd.

Run on the neutral Forward+ stage. The input must contain both body templates
and all eight classic styles. Output a staged table for review before installing.
"""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np

from calib_lib import CLIENT, load, res_path, sha256

GRID = (0, 25, 50, 75, 100)
LEVELS = (0, 12, 25, 37, 49, 50, 51, 63, 75, 88, 100)
CUTS = [(sex, style) for sex in ("female", "male") for style in range(1, 9)]
SOURCES = ("low_hair_light.gdshader", "portrait_hair.gdshader", "oldcraft_actor_style.gd")


def response(row):
    """Separate the dye-independent highlight from diffuse light at unit dye."""
    black, white = row["measured"]
    if black["dye"] != [0] * 3 or white["dye"] != [1] * 3:
        raise ValueError("Expected black and white in that order")
    # Zero visibility retains environment and fill. Subtract that response
    # from both the lit Low sample and the shadowed Medium reference.
    dark, lit = np.asarray(black["test"])
    dark_gain, lit_gain = np.asarray(white["test"]) - np.asarray(black["test"])
    medium_gain = np.asarray(white["mid"]) - np.asarray(black["mid"])
    if np.any(lit - dark <= 1e-6) or np.any(lit_gain - dark_gain <= 1e-6):
        raise ValueError("Missing direct light")
    diffuse = (medium_gain - dark_gain) / (lit_gain - dark_gain)
    specular = (np.asarray(black["mid"]) - dark) / (lit - dark)
    # Keep one achromatic factor per component so the dye hue stays intact.
    pair = np.median([diffuse, specular], axis=1)
    if pair.shape != (2,) or not np.all((pair > 0) & (pair <= 1)):
        raise ValueError(f"Unphysical visibility {pair}")
    return pair


def fit(run):
    if (run["renderer"], run["size"], run["mode"], run["exposure"]) != ("forward_plus", 512, "fit", 0.5):
        raise ValueError("Expected the 512 px neutral Forward+ fit at exposure 0.5")
    expected = {(sex, style, finish, length) for sex, style in CUTS for finish in LEVELS
                for length in GRID if length == 50 or finish in GRID}
    values = {}
    for row in run["instances"]:
        key = row["sex"], row["style"], row["s"], row["length"]
        if key not in expected or key in values:
            raise ValueError(f"Unexpected or duplicate sample {key}")
        values[key] = response(row)
    missing = expected - values.keys()
    if missing:
        raise ValueError(f"Missing {len(missing)} samples, starting with {min(missing)}")
    fits = {}
    for sex, style in CUTS:
        center = [values[sex, style, s, 50] for s in LEVELS]
        delta = [[values[sex, style, s, length] - values[sex, style, s, 50]
                  for length in GRID] for s in GRID]
        fits[f"{sex}/{style}"] = {"center": np.round(center, 5).tolist(), "delta": np.round(delta, 5).tolist()}
    return fits


def sources():
    models = load(CLIENT / "data/actors/models.json")["models"]
    paths = [models["luminous_" + sex]["hairStyles"][style] for sex, style in CUTS]
    result = {path: sha256(res_path(path)) for path in paths}
    for name in SOURCES:
        path = "res://src/actors/" + name
        # Treat Git checkout line-ending conversions as the same text.
        result[path] = hashlib.sha256(res_path(path).read_text(encoding="utf-8").encode()).hexdigest()
    return dict(sorted(result.items()))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("measurements", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    fits = fit(load(args.measurements))
    # One line per cut keeps model changes reviewable in Git.
    header = json.dumps({"levels": LEVELS, "sources": sources()}, indent=2).removesuffix("\n}")
    rows = [f'    "{key}": ' + json.dumps(value, separators=(",", ":")) for key, value in fits.items()]
    args.output.parent.mkdir(parents=True, exist_ok=True)
    result = header + ',\n  "fits": {\n' + ",\n".join(rows) + "\n  }\n}\n"
    args.output.write_bytes(result.encode())
    print(f"Wrote {len(fits)} cuts to {args.output}")


if __name__ == "__main__":
    main()
