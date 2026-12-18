"""Refit the existing feathered crest and classic Mohawks onto bare scalps.

The input is a flat directory of 18 original capped GLBs, all from the same
revision. Read the heads and two original, unscaled hairstyles from the client.
Write only to a fresh staging directory. See rounded_crest.md for the checks.
"""

import argparse
import copy
import hashlib
from pathlib import Path

import numpy as np
from trimesh.triangles import closest_point, points_to_barycentric

import compact_hair_glb
import glbwriter
import paths
import rlglb
from conform_crest_base_normals import native_fit_digest

NATIVE = Path(paths.WORKTREE) / "godot-client/assets/actors/native"
HEADS = NATIVE / "rl_heads"
RIDGE_WIDTHS = (9, 7, 5)
LOCK_SIZES = (100, 36, 21)
CENTER = np.array([0, 1.651, -0.011])


def sha(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def read_asset(file):
    document, blob = rlglb.read(file)
    return document, lambda i: rlglb.accessor(document, blob, i)


def sample(tri, q, center):
    # Intersect rays from inside the head with the cap of scalp above each ear.
    inv = np.linalg.inv((tri - center).transpose(0, 2, 1))
    direct = q - center
    tri_idx, bary = [], []
    for row in np.array_split(direct, (len(q) + 191) // 192):
        w = (row @ inv.reshape(-1, 3).T).reshape(len(row), -1, 3)
        good = w.min(axis=-1) >= -1e-7
        if not good.any(axis=1).all():
            raise ValueError("Missed scalp: " + str(row[~good.any(axis=1)][:1]))
        best = np.where(good, w.sum(axis=-1), np.inf).argmin(axis=1)
        weights = w[np.arange(len(row)), best]
        bary.append(weights / weights.sum(axis=1, keepdims=True))
        tri_idx.append(best)
    return np.concatenate(tri_idx), np.vstack(bary)


def scalp(sex, lod):
    """Vertices, central scalp triangles and the head's identity displacements."""
    j, r = read_asset(HEADS / f"rl_head_{sex}.glb")
    m = j["meshes"][lod]
    p = m["primitives"][0]
    x = r(p["attributes"]["POSITION"])
    t = r(p["indices"]).reshape(-1, 3).astype(int)
    mask = (np.abs(x[t, 0]).min(1) < 0.042) & (x[t, 1].max(1) > 1.645)
    t = t[mask]
    return (
        x,
        t,
        {
            name: r(g["POSITION"])
            for name, g in zip(m["extras"]["targetNames"], p["targets"])
            if name.startswith("id_")
        },
    )


def locks(mesh, document, blob):
    """Read only the upper locks and continuous ridge. Leave both buzzed layers behind."""
    if len(mesh["primitives"]) != 3:
        raise ValueError("Expected an unmodified three-surface Mohawk")
    p = mesh["primitives"][2]
    if document["materials"][p["material"]]["name"] != "rl_hair_clump_crest":
        raise ValueError("Missing feathered crest")
    fields = p["attributes"]

    def read(i):
        return rlglb.accessor(document, blob, i)

    names = mesh["extras"]["targetNames"]
    native = read(p["targets"][names.index("hl_native_fit")]["POSITION"])
    return (
        p,
        read(fields["POSITION"]),
        read(p["indices"]).reshape(-1, 3).astype(int),
        read(fields["TEXCOORD_0"]),
        read(fields["COLOR_0"]),
        read(fields["NORMAL"]),
        native,
    )


def unit(v):
    return v / np.maximum(1.0e-9, np.linalg.norm(v, axis=1, keepdims=True))


def smooth(lo, hi, x):
    t = ((x - lo) / (hi - lo)).clip(0, 1)
    return t * t * (3 - 2 * t)


def geometric(x, t, w):
    a, b, c = x[t].transpose(1, 0, 2)
    face = np.cross(b - a, c - a)
    n = np.zeros((1 + max(w), 3))
    for tri in t.T:
        np.add.at(n, w[tri], face)
    return unit(n[w])


def bind_flyaways(lod, v, t, c, shapes):
    # The fine locks start on a larger lock partway up the crest. Tie its root ring
    # to one always-present triangle through all 51 blend shapes.
    fine = c[:, 3] < 0.99
    if not fine.any():
        return
    stride, ring = [(16, 5), (9, 4)][lod]
    locks = np.flatnonzero(fine).reshape(-1, stride)
    roots = locks[:, : ring - 1]
    assert (c[roots, 1] < 0.51).all()
    center = v[roots].mean(1)
    solid = t[(~fine[t]).all(axis=1)]
    tri = v[solid]
    # Avoid seams with degenerate triangles when picking a stable contact.
    area = np.linalg.norm(
        np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), axis=1
    )
    valid = area > 2e-8
    solid = solid[valid]
    tri = tri[valid]
    closest = []
    coords = []
    for point in center:
        feet = closest_point(tri, np.broadcast_to(point, (len(tri), 3)))
        i = np.argmin(np.linalg.norm(feet - point, axis=1))
        closest.append(solid[i])
        coords.append(points_to_barycentric(tri[i : i + 1], feet[i : i + 1])[0])
    mates = np.array(closest)
    bc = np.array(coords)
    assert np.abs(bc).max() < 1.0001
    falloff = (1 - smooth(0.509, 1.0, c[locks, 1]))[:, :, None]
    for field in [v, *shapes.values()]:
        tgt = (field[mates] * bc[:, :, None]).sum(axis=1)
        delta = tgt - field[roots].mean(1)
        field[locks] += delta[:, None, :] * falloff
        assert np.allclose(field[roots].mean(1), tgt, atol=1.0e-7)


def fit(root, sex, lod, mesh, document, blob):
    body, x, t, uv, c, old, native = locks(mesh, document, blob)
    if sex == "female" and lod == 1:
        # The reduced front lock originally appeared one full section behind
        # the forehead. Seat it at the same location as the other two levels.
        x[: LOCK_SIZES[1]] += [0, -0.026, 0.030]
    head, triangles, identities = scalp(sex, lod)
    tr, bary = sample(head[triangles], x, CENTER)
    hit = triangles[tr]
    p = (head[hit] * bary[:, :, None]).sum(1)
    n = unit(x - CENTER)
    h = ((x - p) * n).sum(1)
    # Correct the winding of the front end of the ridge.
    ends = np.any(t == len(x) - 1, axis=1)
    t[ends] = t[ends, ::-1]
    body["indices"] = root.accessor(t.reshape(-1), "SCALAR", comp=5123, target=34963)
    _, w = np.unique(np.round(x, 6), axis=0, return_inverse=True)
    w = w.ravel()
    volume = (0.45, -0.30)
    radial = unit(n * np.array([0, 1, 1]))
    depths = h - 0.0076 * (1 - smooth(0.008, 0.035, h))
    # Keep the stem under the scalp when the width changes. The three
    # reductions have different radial errors near the brow and nape.
    root_row = c[:, 1] < 0.001
    depths[root_row] = np.minimum(depths[root_row], -0.0035)
    start = body["extras"]["partVertexRanges"]["denseBasalRidge"][0]
    for row in np.arange(start, len(x) - 2).reshape(-1, RIDGE_WIDTHS[lod]):
        floor = depths[row].min()
        depths[row] -= max(0, floor + 0.0035) * (
            1 - smooth(floor, floor + 0.007, depths[row])
        )
    depths[-2:] = np.minimum(depths[-2:], -0.0035)
    # The two small brow locks used to end under the thicker buzzed layer.
    # Lift their tips into the first tapered sections.
    pitch = LOCK_SIZES[lod]
    for kx in (11, 20):
        sl = slice(kx * pitch, (kx + 1) * pitch)
        depths[sl] += 0.009 * smooth(0.065, 1.0, c[sl, 1])
    v = p + n * depths[:, None]
    # Align tips to the crown, with the end locks raked back at the nape.
    amount = np.maximum(0, depths)[:, None]
    positive = amount * 2.20 * radial
    # Bend back into the fan at the nape. Keep the crown at full extension.
    rear = smooth(0.050, 0.130, -x[:, 2])
    positive[:, 2] *= 1.0 - 0.49 * rear**2
    positive[:, 1] *= 1.0 - 0.21 * rear**2
    short = amount * -0.70 * radial

    def span(factor):
        stretch = v[:, 0] * factor
        return np.stack([stretch, np.zeros(len(v)), np.zeros(len(v))], axis=1)

    shapes = {
        "hl_length_p": positive,
        "hl_length_n": short,
        "hl_volume_p": span(volume[0]),
        "hl_volume_n": span(volume[1]),
    }
    for name, delta in identities.items():
        shapes[name] = (delta[hit] * bary[:, :, None]).sum(1)
    shapes["hl_native_fit"] = native
    bind_flyaways(lod, v, t, c, shapes)
    g0 = geometric(x, t, w)
    old[start:] = g0[start:]
    base = unit(old + geometric(v, t, w) - g0)
    # Give the narrow lower band lengthwise fiber flow into the locks.
    root_u = uv[start:, 1].copy()
    uv[start:, 1] = (1.0 - np.cos((uv[start:, 0] - 0.18) * 2 * np.pi / 0.56)) * 0.225
    uv[start:, 0] = 0.17 + 0.68 * root_u + 0.04 * uv[start:, 1]
    c[:, 0] = 0.40 + 0.60 * smooth(-0.003, -0.00025, depths)
    # Darker roots and lateral breaks where the locks meet.
    c[:, 2] = 0.5 + 0.47 * smooth(-0.003, 0.024, depths)
    c[start:, 2] *= 0.70
    for i in range(29):
        sl = slice(i * pitch, (i + 1) * pitch)
        s = uv[sl, 0]
        col = (s - s.min()) / (s.max() - s.min())
        c[sl, 2] *= (
            0.52
            + 0.15 * np.sin(11.3 * i)
            + 0.33 * np.cos((col - 0.31) * 4 * np.pi) ** 2
        )
    c[:, 2] = c[:, 2].clip(0.0, 1.0)
    body["attributes"]["TEXCOORD_0"] = root.accessor(uv, "VEC2", target=34962)
    body["attributes"]["POSITION"] = root.accessor(v, "VEC3", minmax=True, target=34962)
    body["attributes"]["NORMAL"] = root.accessor(base, "VEC3", target=34962)
    body["attributes"]["COLOR_0"] = root.accessor(
        np.rint(c * 255), "VEC4", comp=5121, target=34962, normalized=True
    )
    for name, target in zip(mesh["extras"]["targetNames"], body["targets"]):
        delta = shapes[name]
        normals = unit(old + geometric(v + delta, t, w) - g0)
        target["POSITION"] = root.sparse_vec3(delta, minmax=True)
        target["NORMAL"] = root.sparse_vec3(normals - base)
    mesh["primitives"] = [body]
    body["material"] = 0

    def extent(a, b):
        return [
            float(sign * np.linalg.norm(shapes[key], axis=1).max() * 1000)
            for sign, key in [(-1, a), (1, b)]
        ]

    return (
        len(t),
        extent("hl_length_n", "hl_length_p"),
        extent("hl_volume_n", "hl_volume_p"),
    )


def modern(source, out, sex):
    name = f"feathered_mohawk_{sex}.glb"
    path = source / name
    j, b = rlglb.read(path)
    root = glbwriter.GLB()
    root.g = copy.deepcopy(j)
    root.blob = bytearray(b)
    h = root.g["asset"]["extras"]["rlHair"]
    if h["sex"] != sex or len(root.g["meshes"]) != 3 or not h["grooming"]["fixedCap"]:
        raise ValueError(
            "Expected the original capped model with three levels of detail"
        )
    h["headSHA256"] = sha(HEADS / f"rl_head_{sex}.glb")
    stats = [fit(root, sex, i, mesh, j, b) for i, mesh in enumerate(root.g["meshes"])]
    # A single material, sampler and embedded atlas remain at all three levels.
    root.g["materials"] = [root.g["materials"][2]]
    root.g["textures"] = [root.g["textures"][2]]
    root.g["images"] = [root.g["images"][2]]
    root.g["textures"][0]["source"] = 0
    root.g["materials"][0]["pbrMetallicRoughness"]["baseColorTexture"]["index"] = 0
    root.g["materials"][0]["extras"].update(
        referenceSurface=False,
        uvStrandHighlights=True,
        uv="continuous round-lock charts with root-to-tip fiber flow",
    )

    h["tris"] = {f"lod{i}": row[0] for i, row in enumerate(stats)}
    h["grooming"].update(
        fixedCap=False,
        preservedQualifiedCap=False,
        crestOnly=True,
        lengthDeltaMM=stats[0][1],
        volumeDeltaMM=stats[0][2],
        crestLengthScale=[0.3, 3.2],
        crestWidthScale=[0.7, 1.45],
    )
    h["materials"] = {"rl_hair_clump_crest": name.replace(".glb", ".png")}
    h["source"] = {
        "cappedMohawkSHA256": sha(path),
        "referenceSHA256": h["source"]["referenceSHA256"],
    }
    h.pop("compaction", None)
    h["nativeFit"] = {
        "shape": "hl_native_fit",
        "sourceSHA256": sha(path),
        "toolSHA256": sha(Path(__file__)),
        "deltaSHA256": native_fit_digest(root.g, root.blob),
    }
    root.g["buffers"][0]["byteLength"] = len(root.blob)
    root.g, packed, _ = compact_hair_glb.compact_document(root.g, root.blob)
    root.blob = bytearray(packed)
    root.save(str(out / name))


def skull(model):
    j, r = read_asset(NATIVE / "races" / f"{model}.glb")
    fs = []
    for m in j["meshes"]:
        if m["name"] not in ("body", "scalp"):
            continue
        for p in m["primitives"]:
            x = r(p["attributes"]["POSITION"])
            f = r(p["indices"]).astype(int).reshape(-1, 3)
            fs.append(x[f])
    f = np.vstack(fs).astype(np.float64)
    mid = f.reshape(-1, 3)
    mid = mid[np.abs(mid[:, 0]) < 0.02]
    y = mid[:, 1].max()
    z = np.median(mid[mid[:, 1] > y - 0.012, 2])
    cc = np.array([0.0, y - 0.103, z])
    cut = (np.abs(f[:, :, 0]).min(1) < 0.043) & (f[:, :, 1].max(1) > y - 0.134)
    f = f[cut]
    return f[np.abs(np.linalg.det(f - cc)) > 1e-13], cc


def raw_locks(sex):
    g, r = read_asset(NATIVE / "hair" / f"mohawk_{sex}.glb")
    pp = g["meshes"][0]["primitives"][1:]
    for p in pp:
        raw = r(p["attributes"]["POSITION"]).astype(float)
        faces = r(p["indices"]).astype(int).reshape(-1, 3)
        edges = np.sort(
            np.vstack([faces[:, [j, (j + 1) % 3]] for j in range(3)]), axis=1
        )
        ends = np.unique(edges, axis=0)
        # Same edge order as the fitted variant. Keep UVs and skin weights.
        pts = np.vstack([raw, raw[ends].mean(axis=1)])
        yield pts, raw


def fit_lock(x, raw, skull, cc):
    center = raw[:10].mean(axis=0)
    height = (x[:, 1] - center[1]) * 0.78 - 0.0053
    # Curl the authored lock along the scalp. Keep the swept tip.
    angle = (x[:, 2] + 0.009) * 11.5 + 0.008 * (x[:, 1] - center[1]) / 0.06
    axis = np.stack([np.zeros(len(x)), np.cos(angle), np.sin(angle)], axis=1)
    x_bias = x[:, 0] * 0.84
    ray = axis * 0.107
    ray[:, 0] = x_bias
    q = cc + ray
    idx, bc = sample(skull, q, cc)
    base = (skull[idx] * bc[:, :, None]).sum(1)
    v = base + height[:, None] * np.where(height[:, None] < 0, unit(ray), axis)
    return v, axis * np.maximum(0, height[:, None])


def classic(source, out, model):
    """Bend the original locks around this skull without changing UVs or binding."""
    sex = model.split("_")[-1]
    name = model + "_mohawk_" + sex + ".glb"
    path = source / name
    g, blob = rlglb.read(path)
    skin, center = skull(model)
    root = glbwriter.GLB()

    def read(i):
        return rlglb.accessor(g, blob, i)

    for field in [
        "scene",
        "scenes",
        "nodes",
        "materials",
        "images",
        "samplers",
        "textures",
        "skins",
        "asset",
    ]:
        root.g[field] = copy.deepcopy(g[field])
    for image in root.g["images"]:
        view = g["bufferViews"][image["bufferView"]]
        start = view.get("byteOffset", 0)
        image["bufferView"] = root._view(blob[start : start + view["byteLength"]])
        image["name"] = image["name"].replace("Buzzed", "Mohawk")
    root.g["materials"][0]["name"] = "Native Hair Mohawk"
    meta = root.g["asset"]["extras"]
    meta.pop("hairCapTopM")
    meta["headFit"].pop("clearanceM")
    meta["headFit"].update(
        crestOnly=True,
        locks=8,
        cappedSHA256=sha(path),
        bodySHA256=sha(NATIVE / "races" / f"{model}.glb"),
    )
    bind = root.g["skins"][0]
    bind["inverseBindMatrices"] = root.accessor(
        read(bind["inverseBindMatrices"]), "MAT4"
    )
    old_mesh = g["meshes"][0]
    vertices = []
    faces = []
    deltas = []
    uvs = []
    joints = []
    weights = []
    offset = 0
    pp = old_mesh["primitives"][1:]
    if (
        len(pp) != 8
        or sha(NATIVE / "hair" / f"mohawk_{sex}.glb") != meta["headFit"]["sourceSHA256"]
    ):
        raise ValueError(f"Unrecognized fitted Mohawk {name}")
    for i, (p, (x, raw)) in enumerate(zip(pp, raw_locks(sex), strict=True)):
        src = p["attributes"]
        uv = read(src["TEXCOORD_0"])
        if len(x) != len(uv):
            raise ValueError("The original and fitted strand topology must agree")
        t = read(p["indices"]).astype(int).reshape(-1, 3)
        v, grow = fit_lock(x, raw, skin, center)
        # The Stoneborn central rock plates rise over the scalp. Let the tips
        # stand above the plates, with the roots nested between them.
        if model.startswith("stoneborn"):
            v += grow * (1.26 if sex == "female" else 0.9)
        # The sockets between plates and the slope of the Ssarathi brow
        # dip below adjacent vertices. Nest the roots across these valleys.
        inset = {
            "stoneborn_female": 0.008,
            "stoneborn_male": 0.004,
            "ssarathi_female": 0.002,
        }.get(model, 0.0)
        if inset:
            foot = (1 - smooth(0.0, 0.26, uv[:, 1]))[:, None]
            v -= unit(v - center) * foot * inset
        if model == "glasswarden_female":
            v += grow * 0.26
        width = np.zeros_like(v)
        width[:, 0] = v[:, 0]
        # The finish slider reaches 1.6 times a preset offset. Keep these
        # targets normalized and the swept and loose tips attached.
        taper = smooth(0.12, 0.94, uv[:, 1])[:, None]
        swept = taper * np.array([0.001, 0.0, -0.012]) * 0.625
        loose = (
            taper
            * np.array(
                [(-1) ** i * 0.004, 0.003 + 0.003 * np.sin(i * 1.3), 0.002 * np.cos(i)]
            )
            * 0.625
        )
        deltas.append(
            np.stack(
                [grow * 2.20, -grow * 0.70, width * 0.45, -width * 0.30, swept, loose],
                axis=0,
            )
        )
        joints.append(read(src["JOINTS_0"]))
        weights.append(read(src["WEIGHTS_0"]))
        vertices.append(v)
        uvs.append(uv)
        faces.append(t + offset)
        offset += len(v)
    # The original eight closed shells face inward. Orient the outside
    # consistently and weld the authored seams for area-weighted normals.
    v = np.vstack(vertices)
    t = np.vstack(faces)[:, ::-1]
    uv = np.vstack(uvs)
    _, w = np.unique(np.round(v, 7), axis=0, return_inverse=True)
    w = w.ravel()
    normal = geometric(v, t, w)
    assert np.min(np.linalg.norm(normal, axis=1)) > 0.99
    attrs = {
        "POSITION": root.accessor(v, "VEC3", target=34962, minmax=True),
        "NORMAL": root.accessor(normal, "VEC3", target=34962),
        "TEXCOORD_0": root.accessor(uv, "VEC2", target=34962),
        "JOINTS_0": root.accessor(np.vstack(joints), "VEC4", 5123, target=34962),
        "WEIGHTS_0": root.accessor(np.vstack(weights), "VEC4", target=34962),
    }
    body = {
        "material": 0,
        "attributes": attrs,
        "indices": root.accessor(t.flatten(), "SCALAR", 5123, target=34963),
    }
    mesh = {"name": old_mesh["name"], "primitives": [body]}
    root.g["meshes"] = [mesh]
    delta = np.concatenate(deltas, axis=1)
    if model.startswith("luminous_"):
        names = [
            "hl_length_p",
            "hl_length_n",
            "hl_volume_p",
            "hl_volume_n",
            "hl_swept",
            "hl_tousled",
        ]
        mesh.update(extras={"targetNames": names}, weights=[0.0] * len(names))
        body["targets"] = []
        for move in delta:
            body["targets"].append(
                {
                    "POSITION": root.accessor(move, "VEC3", minmax=True, target=34962),
                    "NORMAL": root.accessor(
                        geometric(v + move, t, w) - normal, "VEC3", target=34962
                    ),
                }
            )
    root.save(str(out / name))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--source",
        type=Path,
        required=True,
        help="Original capped GLBs, flat directory",
    )
    parser.add_argument(
        "--output", type=Path, required=True, help="New local staging directory"
    )
    args = parser.parse_args()
    # The two feathered modules have no body prefix.
    bodies = sorted(
        p.name.split("_mohawk_")[0]
        for p in args.source.glob("*_mohawk_*.glb")
        if not p.name.startswith("feathered_")
    )
    if len(bodies) != 16:
        parser.error("Expected the 16 fitted styles in the original source directory")
    args.output.mkdir(parents=True, exist_ok=False)
    for sex in ("female", "male"):
        modern(args.source, args.output, sex)
    for model in bodies:
        classic(args.source, args.output, model)
    print("Fitted two modules and 16 classic hairstyles in", args.output)


if __name__ == "__main__":
    main()
