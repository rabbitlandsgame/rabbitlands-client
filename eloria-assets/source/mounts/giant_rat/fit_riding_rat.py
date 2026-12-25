"""Build the Giant Rat mount from the original neutral GLB and its texture.

Use a new local output directory. This offline build does not write game files.
"""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import struct

import numpy as np
from scipy.spatial.transform import Rotation

from riding_rat_mesh import load_mesh, norms, unit
from riding_rat_motion import GAITS, Rat, sample

FPS = 60


class Pack:
    """Pack the complete skin and linear joint tracks with no external buffers."""

    def __init__(self, texture):
        self.blob = bytearray()
        self.doc = {
            "asset": {"generator": "Rabbit Lands mount studio", "version": "2.0"},
            "scene": 0,
            "scenes": [{"name": "GiantRat", "nodes": [0]}],
            "nodes": [],
            "meshes": [],
            "accessors": [],
            "bufferViews": [],
            "materials": [],
            "animations": [],
            "samplers": [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}],
            "textures": [{"sampler": 0, "source": 0}],
        }
        self.doc["images"] = [
            {"name": "Chestnut", "mimeType": "image/jpeg", "bufferView": self.view(texture)}
        ]
        self.doc["materials"].append(
            {
                "name": "Coppercoat",
                "pbrMetallicRoughness": {
                    "baseColorTexture": {"index": 0},
                    "metallicFactor": 0.0,
                    "roughnessFactor": 0.79,
                },
                "doubleSided": False,
            }
        )

    def view(self, data, target=None):
        self.blob.extend(b"\x00" * (-len(self.blob) % 4))
        view = {"buffer": 0, "byteOffset": len(self.blob), "byteLength": len(data)}
        if target is not None:
            view["target"] = target
        self.blob.extend(data)
        self.doc["bufferViews"].append(view)
        return len(self.doc["bufferViews"]) - 1

    def add(self, array, target=None, integer=False):
        values = np.asarray(array, dtype="<u2" if integer else "<f4")
        assert np.isfinite(values).all()
        values = values.reshape(len(array), -1)
        info = {
            "bufferView": self.view(values.tobytes(), target),
            "componentType": 5123 if integer else 5126,
            "count": len(values),
            "type": {1: "SCALAR", 2: "VEC2", 3: "VEC3", 4: "VEC4", 16: "MAT4"}[values.shape[1]],
        }
        if values.shape[1] in (1, 3):
            info.update(min=values.min(0).tolist(), max=values.max(0).tolist())
        self.doc["accessors"].append(info)
        return len(self.doc["accessors"]) - 1

    def mesh(self, points, faces, uv, indices, weights):
        # Keep texture seams. Identical positions receive one normal and one
        # set of skin influences, even on a boundary between UV islands.
        pairs, triangles = np.unique(
            np.stack([faces.ravel(), indices.ravel()], axis=1), axis=0, return_inverse=True
        )
        vert, uv_idx = pairs.T
        assert len(vert) < 65536
        normal = np.zeros_like(points)
        fn = unit(norms(points, faces))
        for i in range(3):
            a, b, c = faces[:, [i, (i + 1) % 3, (i + 2) % 3]].T
            angle = np.arccos(
                np.clip((unit(points[b] - points[a]) * unit(points[c] - points[a])).sum(1), -1.0, 1.0)
            )
            np.add.at(normal, a, angle[:, None] * fn)
        normals = unit(normal[vert])
        assert np.linalg.norm(normals, axis=1).min() > 0.9999
        attr = {
            "POSITION": self.add(points[vert], 34962),
            "NORMAL": self.add(normals, 34962),
            "TEXCOORD_0": self.add(uv[uv_idx], 34962),
        }
        chosen = np.argsort(-weights[vert], axis=1, kind="stable")[:, :8]
        values = np.take_along_axis(weights[vert], chosen, axis=1)
        # Share each integer count exactly, including the rounding remainder.
        boundaries = np.rint(values.cumsum(1) * 65535.0)
        values = np.diff(boundaries, axis=1, prepend=0) / 65535.0
        assert np.allclose(values.sum(1), 1.0) and (values >= 0.0).all()
        chosen[values == 0] = 0
        for i in range(2):
            cut = slice(i * 4, i * 4 + 4)
            attr[f"JOINTS_{i}"] = self.add(chosen[:, cut], 34962, True)
            attr[f"WEIGHTS_{i}"] = self.add(values[:, cut], 34962)
        self.doc["meshes"].append(
            {
                "name": "GiantRat",
                "primitives": [
                    {
                        "attributes": attr,
                        "indices": self.add(triangles.ravel(), 34963, True),
                        "mode": 4,
                        "material": 0,
                    }
                ],
            }
        )

    def rig(self, body):
        nodes = self.doc["nodes"]
        for i, name in enumerate(body.names):
            nodes.append({"name": name, "translation": body.rest[i].tolist()})
            if i:
                nodes[body.parents[i]].setdefault("children", []).append(i)
        nodes[0]["children"].append(len(nodes))
        nodes.append({"name": "GiantRatBody", "mesh": 0, "skin": 0})
        bind = np.repeat(np.eye(4)[None], body.n, axis=0)
        bind[:, 3, :3] = -body.pivots
        self.doc["skins"] = [
            {
                "name": "GiantRatRig",
                "skeleton": 0,
                "joints": list(range(body.n)),
                "inverseBindMatrices": self.add(bind),
            }
        ]

    def motion(self, body, clip, fps):
        duration = GAITS[clip][0]
        times = np.linspace(0.0, duration, round(duration * fps) + 1)
        frames = [sample(body, clip, t / duration) for t in times]
        X, R = map(np.stack, zip(*frames))
        parents = np.array(body.parents[1:])
        shifts = X[:, 1:] - X[:, parents]
        local = np.einsum("ftji,ftj->fti", R[:, parents], shifts)
        assert np.max(abs(local[:, 1:] - body.rest[2:])) < 1e-8
        anim = {"name": clip, "samplers": [], "channels": []}
        clock = self.add(times)

        def channel(j, path, values):
            values[-1] = values[0]
            n = len(anim["samplers"])
            anim["samplers"].append(
                {"input": clock, "interpolation": "LINEAR", "output": self.add(values)}
            )
            anim["channels"].append({"sampler": n, "target": {"node": j, "path": path}})

        channel(body.hips, "translation", local[:, 0])
        for j in range(1, body.n):
            mat = R[:, body.parents[j]].transpose(0, 2, 1) @ R[:, j]
            q = Rotation.from_matrix(mat).as_quat(canonical=True)
            assert (np.sum(q[1:] * q[:-1], axis=1) > 0).all()
            if not np.allclose(q, [0.0, 0.0, 0.0, 1.0], atol=1e-12):
                channel(j, "rotation", q)
        self.doc["animations"].append(anim)

    def data(self):
        self.doc["buffers"] = [{"byteLength": len(self.blob)}]
        self.blob.extend(b"\0" * (-len(self.blob) % 4))
        meta = json.dumps(self.doc, separators=(",", ":"), allow_nan=False).encode()
        meta += b" " * (-len(meta) % 4)
        return (
            struct.pack("<4sIII4s", b"glTF", 2, 28 + len(meta) + len(self.blob), len(meta), b"JSON")
            + meta
            + struct.pack("<I4s", len(self.blob), b"BIN\0")
            + bytes(self.blob)
        )


def build(source, output):
    shape, faces, corners, adjacency, parts, uv, texture = load_mesh(source)
    body = Rat(*shape)
    influences = body.weights(adjacency, parts)
    pack = Pack(texture)
    pack.mesh(body.v, faces, uv, corners, influences)
    pack.rig(body)
    pack.doc["asset"]["extras"] = {"rabbitlands_animation_bake_fps": FPS}
    for clip in GAITS:
        pack.motion(body, clip, FPS)
    raw = pack.data()
    output.mkdir(parents=True, exist_ok=True)
    path = output / "giant_rat.glb"
    with path.open("xb") as handle:
        handle.write(raw)
    print(path, sha256(raw).hexdigest())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True, type=Path, help="Original riding-rat GLB")
    parser.add_argument("--output", required=True, type=Path, help="New local output directory")
    args = parser.parse_args()
    build(args.source, args.output)


if __name__ == "__main__":
    main()
