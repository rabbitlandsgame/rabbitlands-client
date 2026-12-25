"""Bake the sapling sprite's fitted skin (NumPy and SciPy).

Sample with sample_sapling_skin.gd first, then pass the sample directory
and an output .json. Nothing in the source GLB is changed. The bark, claws
and trailing leaves are one connected surface with many atlas seams.
"""
import argparse
import json
from pathlib import Path

import fit_mount_skins as fit
import numpy as np
from numpy.linalg import norm
from scipy import sparse

from shrink_actor_textures import read_glb, view_bytes


def source():
    path = Path(__file__).resolve().parents[1] / "assets/actors/native/creatures/sapling_sprite.glb"
    model, blob = read_glb(path)
    primitive = model["meshes"][0]["primitives"][0]

    def values(index, fmt, size):
        acc = model["accessors"][index]
        buf = view_bytes(model, blob, acc["bufferView"])
        return np.frombuffer(buf, fmt, acc["count"] * size, acc.get("byteOffset", 0))

    points = values(primitive["attributes"]["POSITION"], "<f4", 3).reshape(-1, 3)
    triangles = values(primitive["indices"], "<u2", 1).reshape(-1, 3)
    v, ix = np.unique(points, axis=0, return_inverse=True)
    faces = ix.ravel()[triangles]
    edges = np.concatenate([faces[:, [i, (i + 1) % 3]] for i in range(3)])
    edges = np.unique(np.sort(edges, axis=1), axis=0)
    assert len(points) == 9000 and len(v) == 1494
    return v, ix.ravel(), edges


def ramp(a, b, x):
    u = np.clip((x - a) / (b - a), 0., 1.)
    return u * u * (3. - 2. * u)


def seed(v, edges):
    # Separate the two arms by connectivity outside the chest. Height
    # alone confuses the wrists with roots and the fingers with the toes.
    a, b = edges.T
    x, y, z = v.T
    region = (abs(x) > .13) & (y < 0.)
    keep = region[a] & region[b]
    graph = sparse.csr_matrix((np.ones(keep.sum()), (a[keep], b[keep])), shape=(len(v), len(v)))
    _, labels = sparse.csgraph.connected_components(graph, directed=False)
    tip = (abs(x) > .34) & (y < -.176)
    arms = {labels[i]: (6 if x[i] < 0 else 9) for i in np.flatnonzero(tip)}
    assert len(arms) == 2
    w = np.zeros((len(v), 18))
    for i, (x, y, z) in enumerate(v.astype(float)):
        if labels[i] in arms:
            arm = arms[labels[i]]
            rear = arm == 6 and z < .075 and y < -.136
            binds = (0 if rear else 2, arm, arm + 1, arm + 2)
            t = ramp(.13, .265 if rear else .212, abs(x))
            u = ramp(.305, .466, abs(x) - y)
            wrist = .199 if arm == 6 else .224
            s = ramp(wrist, wrist + .104, .36 * z - y)
        elif y < -.188:
            leg = 12 if x < 0 else 15
            binds = (0, leg, leg + 1, leg + 2)
            t = ramp(.188, .294, -y)
            u = ramp(.274, .361, -y)
            s = ramp(.363, .445, -y)
            # The long back leaf is welded to the right heel.
            if z < -.14:
                binds = (0, 14, 14, 14) if x < .03 else (17, 17, 17, 17)
                t, u, s = ramp(.189, .427, -y), 0., 0.
        elif y < -.044:
            binds = (0, 1, 2, 3)
            t = ramp(-.188, -.139, y)
            u = ramp(-.159, -.084, y)
            s = ramp(-.088, -.044, y)
        else:
            binds = (3, 4, 5, 5)
            t, u, s = ramp(-.044, .056, y), ramp(.20, .36, y), 0.
        np.add.at(w[i], list(binds), (1 - t, t * (1 - u), t * u * (1 - s), t * u * s))
    return w


def solve(v, edges, matrices):
    a, b = edges.T
    lengths = norm(v[a] - v[b], axis=1)
    graph = sparse.csr_matrix((1 / lengths.clip(.02), (a, b)), shape=(len(v), len(v)))
    graph += graph.T
    avg = sparse.diags(1 / graph.sum(1).A1) @ graph
    w = seed(v, edges)
    # Smooth along the surface while locking the crown and soles.
    move = (v[:, 1] < .122) & (v[:, 1] > -.434)
    for _ in range(38):
        w[move] += .6 * (avg @ w - w)[move]
    joints = np.argsort(-w, axis=1, kind="stable")[:, :8]
    weights = np.take_along_axis(w, joints, axis=1)
    weights /= weights.sum(1, keepdims=True)

    # The same edge and tangent fit as for saddled animals. A stride
    # and a claw strike pull on opposite sides of the shoulder.
    poses = matrices[::13]
    rest = lengths * norm(poses[0, 0, 0])
    points = fit.positions(poses, v, joints, weights)
    ratio = norm(points[:, a] - points[:, b], axis=2) / rest
    mask = fit.movable(len(v), a, b, ratio, points) & (v[:, 1] > -.426)
    config = dict(input=(joints, weights), wt=.043, shift=.188, bias=1.65, drift=.028, refine=True)
    fitted = fit.patch(config, mask, v, joints, weights, a, b, poses, points, rest, ratio)
    return (joints, weights), fitted


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("samples", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    index = json.loads((args.samples / "sapling.json").read_text(encoding="utf-8"))
    v, ix, edges = source()
    matrices = np.fromfile(args.samples / "sapling.poses", "<f4").reshape(
        121 * len(index["actions"]), len(index["names"]), 4, 3
    )
    base, fitted = solve(v, edges, matrices)
    # Provide a complete stream for the new skeleton, even for fixed tips.
    row, packed = fit.records(v, *base, ix, *fitted, index["names"], prune=-1.)
    assert row["changed"] == len(ix)
    fit.check("sapling_sprite", v, *base, packed, edges, matrices)
    args.destination.write_text(json.dumps(row, indent=2) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
