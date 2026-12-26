"""Measure worn layers, then transfer small corrections to the bind pose.

Input comes from godot-client/tools/sample_equipment_poses.gd. No original
asset, UV, rig, skinning weight or animation is rewritten. Each correction is
keyed by a welded rest position so that the renderer can reorder vertices,
split UVs or compact the unused indices in a shipping scene.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
from pathlib import Path

import numpy as np
from scipy.sparse import coo_matrix, vstack
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree

from equipment_authoring import accessor_array, read_glb

CLIENT = Path(__file__).resolve().parents[2] / "godot-client"
SAMPLES = np.array([[1/3, 1/3, 1/3], [.75, .125, .125], [.125, .75, .125], [.125, .125, .75]])
# Sample the settling pose first. Other samples constrain the elbows and
# moving chest. The remaining animation frames are held out for validation.
FIT = [("Idle_Subtle", 0), ("Idle_Subtle", 2), ("Walk", 1), ("Run_Female", 2),
       ("Combat_Slash_A", 2), ("Combat_Bow_Draw", 2)]
REVIEW = [("Idle_Subtle", 3), ("Walk", 3), ("Run_Female", 0),
          ("Combat_Slash_A", 3), ("Combat_Bow_Draw", 1)]


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1.e-10)


def dot(a, b):
    return np.einsum("...i,...i->...", a, b)


def outer_direction(p):
    # Bind-space centre lines of the canonical torso and the two sleeves.
    # The split is blended across the armpit. Never mix opposite sleeves.
    x, y, z = p.T
    trunk = np.stack((x, np.zeros_like(x), z + .027), axis=1)
    arm = np.stack((np.zeros_like(x), y - 1.408, z + .038), axis=1)
    sleeve = np.clip((abs(x) - .173) / .077, 0, 1) * np.clip((y - 1.168) / .102, 0, 1)
    return unit(unit(trunk) * (1 - sleeve[:, None]) + unit(arm) * sleeve[:, None])


class Surface:
    def __init__(self, doc, raw, mesh):
        primitive, = doc["meshes"][mesh]["primitives"]
        attr = primitive["attributes"]

        def channel(name):
            return accessor_array(doc, raw, attr[name])

        v = channel("POSITION").astype(float)
        # Weld on the same 0.1 mm grid as the runtime keys. Exact positions
        # and joint influences remain on the source vertices at runtime.
        key = np.rint(v * 10000).astype(int)
        _, first, self.weld = np.unique(key, axis=0, return_index=True, return_inverse=True)
        self.weld = self.weld.ravel()
        self.p = v[first]
        self.faces = self.weld[accessor_array(doc, raw, primitive["indices"]).reshape(-1, 3)]
        self.joints = channel("JOINTS_0")[first].astype(int)
        weight = channel("WEIGHTS_0")[first].astype(float)
        self.w = weight / weight.sum(1, keepdims=True)
        self.radial = outer_direction(self.p)
        self.edge = np.unique(np.sort(self.faces[:, [[0, 1], [1, 2], [2, 0]]].reshape(-1, 2), 1), axis=0)
        self.n = len(self.p)
        self.draw_points = int(np.unique(accessor_array(doc, raw, primitive["indices"])).size)
        self.rest = v
        self.lining_inset = None
        self.original = accessor_array(doc, raw, primitive["indices"]).reshape(-1, 3)

    def pose(self, frame, delta=None):
        transforms = np.array(frame["skin"]).reshape(-1, 3, 4)
        if self.lining_inset is not None:
            # Mirror the extra inner skin bind used by Worn.fit_lining.
            bones, inset = self.lining_inset
            transforms[bones] = transforms[bones] @ inset
        M = np.einsum("nk,nkij->nij", self.w, transforms[self.joints])
        p = self.p if delta is None else self.p + delta
        v = np.einsum("nij,nj->ni", M[:, :, :3], p) + M[:, :, 3]
        corners = v[self.faces]
        normals = unit(np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0]))
        direction = np.einsum("nij,nj->ni", M[:, :, :3], self.radial)
        facing = dot(normals, unit(direction[self.faces].mean(1)))
        return M[:, :, :3], corners, normals, facing


def intersections(points, normals, candidates, triangles, target_normals, threshold):
    """Orthogonal distance to opposing triangles, with barycentric weights.

    A nearest-vertex test would mistake gaps in lace, separate armholes and
    raised clasps for collisions. Require a real overlap of projected areas.
    """
    if not len(candidates):
        return None
    cloud = triangles[candidates]
    tree = cKDTree(cloud.mean(1))
    ids = tree.query(points, k=min(len(cloud), 12), distance_upper_bound=.083)[1]
    ids = ids.reshape(len(points), -1)
    i, col = np.nonzero(ids < len(cloud))
    j = candidates[ids[i, col]]
    valid = dot(normals[i], target_normals[j]) * threshold > .40
    i, j = i[valid], j[valid]
    p = points[i]
    d = normals[i]
    a, b, c = triangles[j].transpose(1, 0, 2)
    u, v = b - a, c - a
    w = p - a
    h = np.cross(d, v)
    det = dot(u, h)
    denom = np.where(abs(det) > 1.e-10, det, 1.)
    f = dot(w, h) / denom
    q = np.cross(w, u)
    g = dot(d, q) / denom
    # Positive separation means the visible face encloses the lining.
    gap = -dot(v, q) / denom
    valid = (abs(det) > 1.e-10) & (f >= 0) & (g >= 0) & (f + g <= 1)
    valid &= (gap > -.011) & (gap < .018)
    ix = np.flatnonzero(valid)
    if not len(ix):
        return None
    # The outermost lining sample governs each point.
    order = ix[np.argsort(gap[ix])]
    _, nearest = np.unique(i[order], return_index=True)
    k = order[nearest]
    return i[k], j[k], np.stack((1 - f[k] - g[k], f[k], g[k]), 1), gap[k]


def contacts(shell, lining, frame, delta=None):
    basis, tri, normal, side = shell.pose(frame, delta)
    _, back, back_normal, back_side = lining.pose(frame)
    active = np.flatnonzero(side > .38)
    points = np.einsum("ij,njk->nik", SAMPLES, tri[active]).reshape(-1, 3)
    owner = np.repeat(active, len(SAMPLES))
    outward = normal[owner]
    for inner, surfaces, n, eligible in [
            (True, tri, normal, side < -.32), (False, back, back_normal, back_side > .35)]:
        hit = intersections(points, outward, np.flatnonzero(eligible), surfaces, n, -1 if inner else 1)
        if hit is None:
            continue
        i, j, coord, gap = hit
        source = shell.faces[owner[i]]
        weights = SAMPLES[i % len(SAMPLES)]
        if inner:
            opposite = shell.faces[j]
            # Joining rim triangles meet intentionally. Don't prise them apart.
            separate = ~(source[:, :, None] == opposite[:, None, :]).any(axis=(1, 2))
            i, gap = i[separate], gap[separate]
            source = np.concatenate((source, opposite), 1)[separate]
            weights = np.concatenate((weights, -coord), 1)[separate]
        # Project the worn constraint back along each corner's own blended
        # pose Jacobian. This also handles a plate spanning different bones.
        axes = np.einsum("nkiu,ni->nku", basis[source], outward[i])
        yield inner, source, weights[:, :, None] * axes, gap


def constraint_system(shell, lining, frames, delta=None):
    indices, coefficients, distances, kinds = [], [], [], []
    for frame in frames:
        for inner, ids, gradients, gap in contacts(shell, lining, frame, delta):
            if len(gap) == 0:
                continue
            row = np.arange(len(gap))[:, None, None] + sum(len(a) for a in distances)
            columns = ids[:, :, None] * 3 + np.arange(3)
            indices.append((np.broadcast_to(row, columns.shape).ravel(), columns.ravel()))
            coefficients.append(gradients.ravel())
            distances.append(gap)
            kinds.append(np.full(len(gap), inner, dtype=bool))
    if not distances:
        raise ValueError("No fitted contacts on this garment")
    gaps = np.concatenate(distances)
    index = [np.concatenate(values) for values in zip(*indices)]
    A = coo_matrix((np.concatenate(coefficients), tuple(index)), shape=(len(gaps), shell.n * 3)).tocsr()
    return A, gaps, np.concatenate(kinds)


def solve(shell, A, gaps, inner, clearance=(.0027, .0042)):
    """A damped projected Jacobi solve. Keep tangential stretch small."""
    # The exterior of the shell needs clearance even when the animator
    # compresses the underlayer. Leave open panels and visible cuffs alone.
    wanted = np.where(inner, clearance[0], clearance[1])
    left, right = np.concatenate((shell.edge, shell.edge[:, ::-1])).T
    weight = np.clip(.035 / np.maximum(.001, np.linalg.norm(shell.p[left] - shell.p[right], axis=1)), .35, 6.)
    B = coo_matrix((weight, (left, right)), shape=(shell.n, shell.n)).tocsr()
    total = np.maximum(1.e-8, B.sum(axis=1).A)
    delta = np.zeros_like(shell.p)
    # A shared correction at each welded position prevents split UV seams.
    scale = np.maximum(.07, A.multiply(A).sum(axis=1).A1)
    for _ in range(22):
        error = np.maximum(0, wanted - gaps - A @ delta.ravel())
        num = (A.T @ (error / scale)).reshape(-1, 3)
        den = (abs(A).T @ (error > 0)).reshape(-1, 3).sum(1, keepdims=True)
        delta += .54 * num / np.maximum(1, den)
        delta += .12 * (B @ delta / total - delta)
        delta *= .99
        delta *= np.minimum(1., .009 / np.maximum(np.linalg.norm(delta, axis=1, keepdims=True), 1.e-9))
    return protect_edges(shell, delta)


def protect_edges(shell, delta):
    """Limit shear at narrow seams and folds, even after quantization."""
    idx = shell.original
    ids = shell.faces
    source = shell.rest[idx]

    def area(tri):
        return np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])

    normal = area(source)
    length = np.linalg.norm(normal, axis=1)
    rows = np.arange(3)
    old = np.linalg.norm(source - source[:, rows - 1], axis=2)
    shift = np.rint(delta * 10000).astype(int)
    shift[np.linalg.norm(shift, axis=1) < 2] = 0
    for step in range(80):
        fitted = source + shift[ids] / 10000.
        new = np.linalg.norm(fitted - fitted[:, rows - 1], axis=2)
        normal2 = area(fitted)
        size = np.linalg.norm(normal2, axis=1)
        bad = (dot(normal, normal2) < .67 * length * size) | (size < .48 * length) | (size > 1.94 * length)
        bad |= ((new < .66 * old) | (new > 1.52 * old)).any(axis=1)
        bad &= length > 1.e-11
        if not np.any(bad):
            return shift / 10000.
        # Share a single offset across the endangered triangle instead of
        # crushing the tiny bevel or turning its normal inside out.
        points = ids[bad]
        if step < 32:
            mean = np.rint(shift[points].mean(1)).astype(int)
            for index in range(3):
                shift[points[:, index]] = mean
        else:
            shift[points] = 0
    raise ValueError("Could not preserve the orientation of the input shell")


# The hidden lining is a separate surface, but each badge, clasp or
# overlapping scale belongs to the same draw as the coat. A separation
# constraint alone can choose the right distance and the wrong layer order.
# Identify the junctions by their input glTF vertices, before Godot splits or
# compacts them. Check both source positions and triangle order before using
# these marks. The shipped table still contains only position-keyed offsets.
# Each pair is the female and male mesh, respectively.
PANEL_GEOMETRY = {
    190: ("6fd665d7a0ac0130", "a6b9b5e453bc3af5"),  # Amberglass
    194: ("1df1c2c4c98a4d65", "13ce6b193dcdc2d1"),  # Nightstorm
    197: ("b102b9a2fce404c6", "d7dfb0d413ed59a1"),  # Amethyst
    204: ("2ee3a9cf2b535cd6", "ec90cf5e10628095"),  # Rosette
    205: ("a32bf12584036722", "6b08c8f1f6786a11"),  # Tasset
    210: ("ebe0c16bb2b9af9c", "5202be2cc41477d7"),  # Splinted Vest
    212: ("a62a640dc48afb03", "57dcaabf6ce39960"),  # Riveted Lamellar
    225: ("2b4814cc8e6d18c8", "ba34bad04f019b26"),  # Scout Vest
    230: ("5aecab66ecb010d7", "3d67e68363c258b6"),  # Riveted Jerkin
    245: ("4174318b8a2eee4e", "a8de82b76768bce8"),  # Red Sash Wrap
    246: ("205b4531d0a6d5e3", "69e902ad6cab0a47"),  # Riding Jacket
}


def panel_fit(shell, delta, sex, visual):
    """Seat the backing below its hardware. Keep the solver's 9 mm budget."""
    fingerprint = hashlib.sha256(shell.rest.astype("<f4").tobytes() +
                                 shell.original.astype("<u4").tobytes()).hexdigest()[:16]
    if fingerprint != PANEL_GEOMETRY[visual][("female", "male").index(sex)]:
        raise ValueError(f"Refit the panel marks for {sex} torso {visual} before baking")
    shift = delta.copy()
    graph = coo_matrix((np.ones(len(shell.edge)), shell.edge.T), shape=(shell.n, shell.n))
    _, labels = connected_components(graph, directed=False)

    def panels(*seeds):
        # Select whole welded islands, including the return at each rim.
        return np.isin(labels, labels[shell.weld[list(seeds)]])

    def front(mm, *vertices):
        shift[shell.weld[list(vertices)]] = (0., 0., mm * .001)

    if visual == 190:
        # The amber setting needs the sideways corrections as well. Leave
        # room in the displacement budget for the folds at its lower point.
        lining = [1330, 1337, 1334, 1335, 698, 2443]
        crest = [729, 858, 731, 857, 1721, 1720, 1164, 1167, 855, 1168, 1562, 853, 859, 860, 1723]
        for vertices, depth in ((lining, -.0052), (crest, .0085)):
            for i in shell.weld[vertices]:
                shift[i, 2] = depth
                span = np.sqrt(.009**2 - depth**2)
                shift[i, :2] *= min(1., span / max(1.e-12, np.linalg.norm(shift[i, :2])))
    elif visual == 194:
        front(-8.55, 1400, 1490, 846, 847, 1494, 1493, 850, 611)
        shift[panels(443)] = (0., 0., .00865)  # Brooch above the scarf
    elif visual == 197:
        front(-8.3, 343, 118, 345, 344, 1206, 1207)
        shift[panels(517, 750)] = (0., 0., .0087)
    elif visual == 204:
        front(-8.3, 256, 260, 257, 513)
        front(8.4, 382, 88, 383, 150, 380, 381, 11)
        shift[panels(625)] = (0., 0., .0087)
    elif visual == 205:
        front(-8.4, 701, 707, 708, 843, 847, 848, 1234, 1286)
        front(8.5, 269, 285, 384, 544, 547, 548, 562, 880, 912, 913, 1045, 1046, 1255, 1256)
    elif visual == 210:
        front(-8.3, 1821, 1294, 1818, 815, 1038, 814, 423, 1375, 424, 811, 801, 817, 419, 426, 587, 799)
        shift[panels(1701, 558, 978, 1251)] = (0., 0., .0087)  # Four fasteners
    elif visual == 212:
        # These scales wrap all the way around the jacket. Move each row
        # radially and leave the belt, shoulders, sleeves and collar alone.
        x, y, z = shell.p.T
        radial = unit(np.column_stack((x, np.zeros_like(x), z + .027)))
        coat = panels(24) & (abs(x) < np.where(y > 1.065, .199, .185)) & (y < 1.421)
        if sex == "female":
            rows = panels(933, 261, 882, 399, 2202, 336, 0, 3, 858, 861)
            coat |= panels(177)
        else:
            rows = panels(945, 264, 894, 405, 2244, 339, 0, 3, 870, 873)
            coat |= panels(180)
        shift[coat] = -.0083 * radial[coat]
        shift[rows] = .0084 * radial[rows]
    elif visual == 225:
        # The scout's belt crosses the bandolier and two small tabs.
        front(-5.6, 53, 703, 505, 504, 935, 129, 512)
        shift[panels(704)] = (0., 0., .0072)
        shift[panels(851, 1081, 1482)] = (0., 0., -.0086)
    elif visual == 230:
        front(-8.5, 548, 756, 668, 664, 919, 757, 549, 557)
        front(8.7, 661, 298, 662, 570, 567, 294, 822, 823, 824)
        shift[panels(822, 886)] = (0., 0., .0087)
    elif visual == 245:
        front(-8.3, 999, 360, 369, 748, 365, 996, 1220)
        front(8.4, 1476, 1480, 1499, 121, 478, 122, 477, 482, 481, 483, 476, 123, 480)
    elif visual == 246:
        # The red collar lies between two folded lapels.
        front(8.5, 34, 169, 33, 701, 698, 697, 696, 699)
        front(-8.4, 682, 683, 689, 687, 686, 1577, 749, 748, 1081, 125, 122)
        shift[panels(498, 1153)] = (0., 0., .0081)
    # The two cuts share some marks but skip different triangles. Godot
    # compacts unreferenced vertices and rejects any incomplete fit.
    used = np.zeros(shell.n, dtype=bool)
    used[shell.faces.ravel()] = True
    shift[~used] = 0.
    return protect_edges(shell, shift)


def stats(gaps, inner):
    return {key: int(value) for key, value in {
        "sample_count": len(gaps), "crossed": (gaps < -.00025).sum(),
        "fold": ((gaps < -.00025) & inner).sum(),
        "lining": ((gaps < -.00025) & ~inner).sum(),
        "within_1mm": (gaps < .001).sum()}.items()}


def fit(poses, path, sex, visual, review):
    doc, raw = read_glb(path)
    skin, = doc["skins"]
    assert [doc["nodes"][i]["name"] for i in skin["joints"]] == poses["bones"]
    binds = accessor_array(doc, raw, skin["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)
    assert np.allclose(binds[:, :3], np.array(poses["binds"]).reshape(-1, 3, 4), atol=.00001)
    assert doc["meshes"][1]["name"] == "GeneratedArmorBacking"
    shell, lining = (Surface(doc, raw, i) for i in [0, 1])
    def sample(choices, correction=None):
        return constraint_system(shell, lining, [poses["clips"][k][n] for k, n in choices], correction)
    A, gap, inner = sample(FIT)
    before = stats(gap, inner)

    def candidates(clearance):
        first = solve(shell, A, gap, inner, clearance)
        # A settled seam can expose a different opposing surface. Rebuild
        # the contacts for a second pass while retaining the first anchors.
        Q, gap2, side2 = sample(FIT, first)
        yield first, stats(gap2, side2)
        second = solve(shell, vstack((A, Q)), np.r_[gap, gap2 - Q @ first.ravel()],
                       np.r_[inner, side2], clearance)
        _, verified, side = sample(FIT, second)
        yield second, stats(verified, side)

    def score(pair):
        shift, row = pair
        # Use rates because the number of overlapping rays changes at an
        # open cuff. Prefer the smaller displacement when the counts tie.
        return row["crossed"] / row["sample_count"], np.sum(shift * shift)

    choices = list(candidates((.0027, .0042)))
    delta, after = choices[-1]
    # Check both the count and share of crossings. Less contact along an
    # open fold can reduce the number of rays faster than the penetrations.
    if any(after[k] > before[k] or after[k] * before["sample_count"] > before[k] * after["sample_count"]
           for k in ("fold", "lining")):
        # A tight double fold can move inwards under pressure from the
        # lining. Try more space inside the fold, then a thinner shell.
        # No poses from the review set participate in this choice.
        for space in ((.0042, .0027), (.0045, .0018), (.0023, .0023), (.0015, .0015),
                      (.0060, .0006), (.0070, .0020), (.0020, .0000)):
            choices.extend(candidates(space))
        delta, after = min(choices, key=score)
    if review:
        _, held, layer = sample(REVIEW)
    if visual == 212:
        # A straight undershirt must clear both the plate and the jacket.
        # Contract at the four trunk binds, leaving sleeves and neck intact.
        bones = [poses["bones"].index(b) for b in ("pelvis", "spine_01", "spine_02", "spine_03")]
        inset = np.diag([.85, 1., .85, 1.])
        inset[2, 3] = -.027 * (1. - inset[2, 2])
        lining.lining_inset = bones, inset
    if visual in PANEL_GEOMETRY:
        delta = panel_fit(shell, delta, sex, visual)
        _, verified, sides = sample(FIT, delta)
        after = stats(verified, sides)
    if review:
        _, checked, side = sample(REVIEW, delta)
        before_test, after_test = stats(held, layer), stats(checked, side)
    else:
        before_test, after_test = {}, {}
    # Six signed little-endian 16-bit integers per position, in 0.1 mm.
    # Position keys avoid any reliance on the glTF loader's vertex order.
    use = np.linalg.norm(delta, axis=1) > 0
    data = np.rint(np.column_stack((shell.p, delta))[use] * 10000).astype("<i2")
    packed = {"file": path.name, "vertices": shell.draw_points,
              "adjustment": base64.b64encode(data.tobytes()).decode("ascii")}
    report = {"sex": sex, "id": visual, "count": int(use.sum()), "max_mm": round(1000 * np.linalg.norm(delta, axis=1).max(), 3),
              "before": before, "after": after, "review_before": before_test, "review_after": after_test}
    return packed, report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("poses", type=Path)
    parser.add_argument("--ids", type=int, nargs="+", default=list(range(184, 248)))
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--report", type=Path, required=True)
    parser.add_argument("--review", action="store_true")
    args = parser.parse_args()
    poses = json.loads(args.poses.read_text())
    outfits = json.loads((CLIENT / "data/actors/equipment.json").read_text(encoding="utf-8"))["models"]
    results, report = {}, []
    for visual in args.ids:
        for sex in ("female", "male"):
            path = outfits[f"5:{visual}"]["variants"]["canonical_human_" + sex]["scene"]
            entry, metrics = fit(poses[sex], CLIENT / path.removeprefix("res://"), sex, visual, args.review)
            results[f"{sex}_{visual}"] = entry
            report.append(metrics)
            print(visual, sex, metrics["before"]["crossed"], metrics["after"]["crossed"],
                  metrics["review_before"].get("crossed"), metrics["review_after"].get("crossed"), metrics["count"], flush=True)
    args.output.write_text(json.dumps(results, indent=1) + "\n", encoding="utf-8", newline="\n")
    args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
