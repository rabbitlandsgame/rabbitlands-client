"""Reconnect missing belt ornaments on the fitted Human knee-length legguards.

Source and stage are equipment/variants directories. The donor is the earlier
human2 fit/out directory with luminous_male and luminous_female subfolders.
The only data brought across is connectivity between existing UV corners.
"""

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree

import equipment_authoring as ea


SOURCE = "036b713943157c4e98529d09bf0e4c71a886157ca0cb013e4c87d3ec0b539bfa"
DONOR = "9b806c299799c695029f07d546660b670b7313d18b2f721a7e345bf1a8d976e6"


def sha(paths):
    h = hashlib.sha256()
    for path in paths:
        h.update(path.read_bytes())
    return h.hexdigest()


def panels(doc, binary):
    part = doc["meshes"][0]["primitives"][0]
    uv = ea.accessor_array(doc, binary, part["attributes"]["TEXCOORD_0"])
    faces = ea.accessor_array(doc, binary, part["indices"]).reshape(-1, 3)
    return uv, faces


def ornaments(pos, faces, missing):
    # Join the UV seams before testing connectivity. An ornament must sit
    # in front of the hips and have no shared edge or vertex with a leg.
    _, weld = np.unique(pos.round(5), axis=0, return_inverse=True)
    weld = weld.ravel()
    combined = np.vstack((faces, missing)).astype(int)
    edges = weld[combined][:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
    graph = coo_matrix((np.ones(len(edges)), edges.T), shape=(weld.max() + 1,) * 2)
    _, component = connected_components(graph, directed=False)
    piece = component[weld]
    rigid = np.zeros(len(pos), dtype=bool)
    for island in np.unique(piece[missing]):
        mask = piece == island
        if pos[mask, 2].min() > 0.0 and pos[mask, 1].min() > 0.68:
            rigid |= mask
    return rigid, missing[rigid[missing[:, 0]]]


def smooth(start, end, values):
    t = np.clip((values - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


def inset(points, seam):
    x, y, z = points.T
    if seam:
        # Behind the buckle the reconstructed cloth used to lie on top
        # of the missing metal. Keep its side seams and the leg opening.
        amount = smooth(0.69, 0.84, y) * smooth(0.17, 0.078, abs(x))
        z = z - 0.070 * amount * smooth(0.008, 0.159, z)
        # The opening above the belt is visible at an oblique angle.
        x = x * (1.0 - 0.215 * smooth(0.82, 0.966, y))
    else:
        # Draw the lining into the hips below the shirt's tucked edge.
        # Do not change the knee opening, either boot cut or the outside
        # plate. Both lining variants have the same waist.
        amount = smooth(0.775, 0.947, y)
        x = x * (1.0 - 0.174 * amount)
        z = z * (1.0 - 0.284 * amount)
    return np.column_stack([x, y, z])


def restore_normals(points, normals, faces):
    # Reactivated UV corners had no incident triangles when the earlier
    # normals were baked. Average by area without softening authored edges.
    used = np.unique(faces)
    missing = used[np.linalg.norm(normals[used], axis=1) < 1e-6]
    if not len(missing):
        return 0
    a, b, c = points[faces].astype(float).transpose(1, 0, 2)
    areas = np.cross(b - a, c - a)
    total = np.zeros_like(points, dtype=float)
    for indices in faces.T:
        np.add.at(total, indices, areas)
    lengths = np.linalg.norm(total[missing], axis=1)
    if np.min(lengths) < 1e-12:
        raise ValueError("Degenerate corner")
    normals[missing] = total[missing] / lengths[:, None]
    return len(missing)


def fit_lining(doc, binary, mesh):
    seam = mesh["name"] == "ReconstructedInseams"
    if not seam and mesh["name"] not in ("GeneratedLegBacking", "GeneratedLegBackingWithBoots"):
        raise ValueError("Unexpected lining")
    attrs = mesh["primitives"][0]["attributes"]
    points = ea.accessor_array(doc, binary, attrs["POSITION"])
    normals = ea.accessor_array(doc, binary, attrs["NORMAL"])
    q = points.astype(float)
    step = 1.0e-5
    jacobian = np.stack(
        [(inset(q + a, seam) - inset(q - a, seam)) / (2 * step) for a in step * np.eye(3)], axis=1
    )
    if np.min(np.linalg.det(jacobian)) <= 0:
        raise ValueError("Folded lining")
    keep = q[:, 1] > (0.69 if seam else 0.775)
    ns = np.linalg.solve(jacobian[keep], normals[keep, :, None])[:, :, 0]
    normals[keep] = ns / np.maximum(1.0e-12, np.linalg.norm(ns, axis=1, keepdims=True))
    points[keep] = inset(q[keep], seam)
    acc = doc["accessors"][attrs["POSITION"]]
    acc["min"], acc["max"] = points.min(0).tolist(), points.max(0).tolist()
    index = mesh["primitives"][0]["indices"]
    faces = ea.accessor_array(doc, binary, index).reshape(-1, 3)
    if seam:
        # Three linings each have one coincident, reversed triangle.
        # Keep the outward copy so its normal survives area averaging
        # and the importer sees the same topology as the authoring tool.
        _, first = np.unique(np.sort(faces, axis=1), axis=0, return_index=True)
        if len(first) != len(faces):
            faces[: len(first)] = faces[np.sort(first)]
            faces = faces[: len(first)]
            accessor = doc["accessors"][index]
            accessor["count"] = faces.size
            doc["bufferViews"][accessor["bufferView"]]["byteLength"] = faces.nbytes
    return restore_normals(points, normals, faces)


def reconnect(source, donor, target):
    doc, binary = ea.read_glb(source)
    binary = bytearray(binary)
    uv, faces = panels(doc, binary)
    ref, tris = panels(*ea.read_glb(donor))
    if len(np.unique(uv, axis=0)) != len(uv):
        raise ValueError("Ambiguous UV lookup")
    distances, transfer = cKDTree(uv).query(ref)
    matches = (distances[tris] < 1e-6).all(axis=1)
    have = set(tuple(sorted(t)) for t in faces)
    missing = [t for t in transfer[tris[matches]] if tuple(sorted(t)) not in have]
    part = doc["meshes"][0]["primitives"][0]
    pos = ea.accessor_array(doc, binary, part["attributes"]["POSITION"])
    # Restore the belt and rigid ornament only. Keep the separate thigh
    # panels and the open stride of the tailored cloth below them.
    added = []
    for face in missing:
        p = pos[face]
        if p[:, 1].min() <= 0.770 or np.linalg.norm(np.roll(p, 1, axis=0) - p, axis=1).max() >= 0.125:
            continue
        if p[:, 0].min() < -0.038 and p[:, 0].max() > 0.038:
            raise ValueError("Crosses both thighs")
        added.append(face)
    rigid, added = ornaments(pos, faces, np.asarray(added, dtype=faces.dtype))
    # The Dragonbone belt also lost its left fastening, behind the
    # decorative skull. These two faces end on the same side of the
    # centreline. Match the anchor of the right half across the UV seam.
    fastening = source.name == "legendary_leg_armor_04.glb" and source.parent.name == "human_male"
    if fastening:
        strap = np.asarray([[593, 250, 594], [593, 251, 250]], dtype=faces.dtype)
        if not all(any(np.array_equal(t, a) for a in missing) for t in strap):
            raise ValueError("Changed Dragonbone fastening")
        added = np.vstack((added, strap))
    if not len(added):
        raise ValueError("Missing separate front ornament")
    # A buckle swinging from both thighs tears itself apart during a
    # stride. It moves with the belt as a single plate.
    joint_names = [doc["nodes"][j]["name"] for j in doc["skins"][0]["joints"]]
    joints = ea.accessor_array(doc, binary, part["attributes"]["JOINTS_0"])
    weight = doc["accessors"][part["attributes"]["WEIGHTS_0"]]
    view = doc["bufferViews"][weight["bufferView"]]
    if (
        weight["componentType"] != 5121
        or not weight.get("normalized")
        or weight.get("byteOffset", 0)
        or view["byteLength"] != 4 * len(pos)
    ):
        raise ValueError("Expected packed skin weights")
    weights = np.frombuffer(binary, np.uint8, view["byteLength"], view["byteOffset"]).reshape(-1, 4)
    # Let the lower lip of the belt follow its clasp. Ease the correction
    # toward the hip and thigh so neither moving leg lifts half the buckle.
    pelvis = joint_names.index("pelvis")
    x, y, z = pos.T
    band = 0.64 * smooth(0.744, 0.970, y) * smooth(0.176, 0.055, abs(x)) * smooth(-0.036, 0.052, z)
    for i in np.flatnonzero((band > 1.0e-4) & ~rigid):
        row = np.bincount(joints[i], weights=weights[i], minlength=len(joint_names))
        row *= 1.0 - band[i]
        row[pelvis] += 255.0 * band[i]
        keep = np.argsort(-row, kind="stable")[:4]
        packed = np.rint(row[keep]).astype(int)
        packed[0] += 255 - packed.sum()
        joints[i] = np.where(packed, keep, 0)
        weights[i] = packed
    joints[rigid] = [pelvis, 0, 0, 0]
    weights[rigid] = [255, 0, 0, 0]
    if fastening:
        # Packed pelvis, left thigh and right thigh influence at the four
        # corners, fitted across both strides and both sword cuts. Apply
        # identical corrections at every UV copy of each corner.
        anchors = {250: (196, 11, 48), 251: (200, 27, 28), 593: (167, 49, 39), 594: (156, 12, 87)}
        for corner, blend in anchors.items():
            copies = np.linalg.norm(pos - pos[corner], axis=1) < 1.0e-5
            joints[copies] = [pelvis, joint_names.index("thigh_l"), joint_names.index("thigh_r"), 0]
            weights[copies] = [*blend, 0]
    repaired = sum(fit_lining(doc, binary, mesh) for mesh in doc["meshes"][1:])
    joined = np.vstack((faces, added)).astype(faces.dtype)
    normals = ea.accessor_array(doc, binary, part["attributes"]["NORMAL"])
    repaired += restore_normals(pos, normals, joined)
    if len(set(tuple(sorted(t)) for t in joined)) != len(have) + len(added):
        raise ValueError("Duplicate triangle")
    accessor = doc["accessors"][part["indices"]]
    view = doc["bufferViews"][accessor["bufferView"]]
    start = view["byteOffset"]
    end = start + view["byteLength"]
    data = binary[: doc["buffers"][0]["byteLength"]]
    assert data[start:end] == faces.tobytes()
    # The surrounding buffer views are 4-byte aligned.
    end = (end + 3) & ~3
    replacement = joined.tobytes() + bytes(-joined.nbytes % 4)
    for other in doc["bufferViews"]:
        if other.get("byteOffset", 0) >= end:
            other["byteOffset"] += len(replacement) - end + start
    accessor["count"] = joined.size
    view["byteLength"] = joined.nbytes
    out = ea.EquipmentGLB()
    out.doc = doc
    out.binary = bytearray(data[:start] + replacement + data[end:])
    out.write(target)
    check, blob = ea.read_glb(target)
    original = ea.read_glb(source)[0]
    for i in range(len(doc["accessors"])):
        expected = (
            joined.ravel()
            if i == part["indices"]
            else ea.accessor_array(original, binary, i)[: doc["accessors"][i]["count"]]
        )
        np.testing.assert_array_equal(ea.accessor_array(check, blob, i).ravel(), expected.ravel())
    return {
        "triangles": len(faces),
        "added": len(added),
        "rigid": int(rigid.sum()),
        "restored_normals": repaired,
        "sha256": sha([target]),
    }


def fit(source, donor, stage):
    names = [(sex, f"legendary_leg_armor_{i:02d}.glb") for sex in ("male", "female") for i in range(1, 9)]
    files = [Path("human_" + sex) / name for sex, name in names]
    refs = [donor / ("luminous_" + sex) / name for sex, name in names]
    if sha(source / p for p in files) != SOURCE or sha(refs) != DONOR:
        raise ValueError("Expected original legguards and earlier Human fit")
    stage.mkdir(parents=True, exist_ok=False)
    receipt = {}
    for path, ref in zip(files, refs):
        receipt[path.as_posix()] = reconnect(source / path, ref, stage / path)
    (stage / "legguards.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(len(receipt), "legguards,", sum(r["added"] for r in receipt.values()), "triangles restored")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    for folder in ("source", "donor", "stage"):
        cli.add_argument(folder, type=Path)
    args = cli.parse_args()
    fit(args.source, args.donor, args.stage)
