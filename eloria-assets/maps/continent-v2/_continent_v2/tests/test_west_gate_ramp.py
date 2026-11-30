"""The shipped west-gate ramp's decks meet at every joint without a gap or a step.

The ramp was rebuilt on 2026-11-29 (four arch spans down the new cliff; the three straight ramp modules are gone),
so the decks are no longer compared along one axis: each span is its own world-oriented piece, and the test compares
the up-facing deck samples of neighbouring spans where they lie over each other in plan."""
from pathlib import Path
import json
import re
import struct
import sys

import numpy as np
import pytest

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE))
import export_collision as X
import ownership as O

CHECKOUT = HERE.parents[3]
CATALOG = CHECKOUT / "godot-client/world_authoring/continent-v2/territories.json"

NAMES = [
    'Authored_sw_isle_kit_sw_causeway_arch_span_wg_01',
    'Authored_sw_isle_kit_sw_causeway_arch_span_wg_02',
    'Authored_sw_isle_kit_sw_causeway_arch_span_wg_03',
    'Authored_sw_isle_kit_sw_causeway_arch_span_wg_04',
]


def glb_document(path):
    """Read only the JSON header while searching; load triangle buffers only for matching decks."""
    with path.open('rb') as handle:
        magic, version, _length, size, kind = struct.unpack('<4sIIII', handle.read(20))
        assert magic == b'glTF' and version == 2 and kind == 0x4E4F534A, path
        return json.loads(handle.read(size))


def find_placements(packages, names):
    matches = {name: [] for name in names}
    for region, manifest_path in packages.items():
        manifest = json.loads(manifest_path.read_text(encoding='utf-8'))
        assert manifest['streamingChunks']['chunks'], region
        for chunk in manifest['streamingChunks']['chunks']:
            child_path = manifest_path.parent / chunk['manifest']
            child = json.loads(child_path.read_text(encoding='utf-8'))
            glb_path = child_path.parent / child['asset']['glb']
            document = glb_document(glb_path)
            for index, node in enumerate(document.get('nodes', [])):
                if node.get('name') in matches:
                    matches[node['name']].append((region, manifest, glb_path, index))
    for name, found in matches.items():
        assert len(found) == 1, (name, 'must be published exactly once across active packages',
                                 [(region, str(path)) for region, _manifest, path, _index in found])
    return {name: found[0] for name, found in matches.items()}


@pytest.fixture(scope='module')
def decks():
    entries = json.loads(CATALOG.read_text(encoding='utf-8'))['entries']
    # node_name is the retained-library identity, independent of the scene wrapper's renamed path.
    owners = {name: [] for name in NAMES}
    packages = {}
    for entry in entries:
        region = entry['id']
        packages[region] = HERE.parent / region / 'client/world.json'
        scene = CHECKOUT / 'godot-client' / entry['scenePath'].removeprefix('res://')
        source = scene.read_text(encoding='utf-8')
        for name in NAMES:
            occurrences = re.findall(r'^node_name = ' + re.escape(json.dumps(name)) + r'$', source, re.M)
            owners[name].extend([region] * len(occurrences))
    for name, regions in owners.items():
        assert len(regions) == 1, (name, 'must have one active authored owner', regions)
    located = find_placements(packages, NAMES)
    result = []
    for name in NAMES:
        region, manifest, path, root = located[name]
        assert region == owners[name][0], (name, 'published owner differs from authored owner')
        document, body = X.GR.load(path)
        matrices, parents = X.GR.hierarchy(document)
        nodes = document['nodes']
        meshes = []
        for i, node in enumerate(nodes):
            if 'mesh' not in node:
                continue
            current, walk = i, False
            while True:
                label = nodes[current].get('name', '')
                walk |= label.startswith('Walk_') and label.endswith('-deck')
                if current == root:
                    if walk:
                        meshes.append(i)
                    break
                if current not in parents:
                    break
                current = parents[current]
        assert meshes, name
        translation = np.asarray(manifest['continentGeography']['translation'], dtype=float)
        origin = matrices[root][:3, 3] + translation
        from shapely.geometry import Point
        assert O.geometry(O.rings(manifest['continentGeography'])).covers(Point(origin[0], origin[2])), name
        # Chunk geometry is territory-local; compare spans in a common continent frame.
        triangles = X.GR.triangles(document, body, meshes).reshape(-1, 3, 3) + translation
        normal = np.cross(triangles[:, 1] - triangles[:, 0], triangles[:, 2] - triangles[:, 0])
        normal /= np.linalg.norm(normal, axis=1)[:, None] + 1e-12
        top = triangles[normal[:, 1] > 0.8]
        assert len(top) >= 40, name
        weights = np.random.default_rng(1).dirichlet((1, 1, 1), size=(len(top), 8))
        result.append((weights[:, :, :, None] * top[:, None, :, :]).sum(2).reshape(-1, 3))
    return result


def tiny_package(root, region, chunk, names):
    """Minimal declared chunk inventory, deliberately unrelated to the historical lattice cell."""
    package = root / region
    folder = package / 'chunks' / chunk
    folder.mkdir(parents=True)
    document = json.dumps({'asset': {'version': '2.0'}, 'nodes': [{'name': name} for name in names]}).encode()
    document += b' ' * (-len(document) % 4)
    (folder / 'decks.glb').write_bytes(struct.pack('<4sIIII', b'glTF', 2, 20 + len(document),
                                                len(document), 0x4E4F534A) + document)
    (folder / 'piece.json').write_text(json.dumps({'asset': {'glb': 'decks.glb'}}), encoding='utf-8')
    path = package / 'world.json'
    path.write_text(json.dumps({'streamingChunks': {'chunks': [
        {'id': chunk, 'manifest': f'chunks/{chunk}/piece.json'}]}}), encoding='utf-8')
    return path


def test_ramp_search_follows_declared_chunks_across_maps(tmp_path):
    a = tiny_package(tmp_path, 'new_owner_a', '91_06', NAMES[:1])
    b = tiny_package(tmp_path, 'new_owner_b', '00_73', NAMES[1:])
    found = find_placements({'new_owner_a': a, 'new_owner_b': b}, NAMES)
    assert [found[name][0] for name in NAMES] == ['new_owner_a'] + ['new_owner_b'] * (len(NAMES) - 1)
    assert found[NAMES[0]][2].name == 'decks.glb'


@pytest.mark.parametrize('fault', ['missing', 'duplicate'])
def test_ramp_search_refuses_lost_or_duplicated_placements(tmp_path, fault):
    a = tiny_package(tmp_path, 'new_owner_a', '91_06', NAMES if fault == 'duplicate' else NAMES[1:])
    packages = {'new_owner_a': a}
    if fault == 'duplicate':
        packages['new_owner_b'] = tiny_package(tmp_path, 'new_owner_b', '00_73', NAMES[:1])
    with pytest.raises(AssertionError, match='must be published exactly once'):
        find_placements(packages, NAMES)


@pytest.mark.parametrize('joint', [0, 1, 2])
def test_published_decks_meet_without_a_gap_or_a_step(decks, joint):
    from scipy.spatial import cKDTree
    upper, lower = decks[joint:joint + 2]
    distance, index = cKDTree(upper[:, [0, 2]]).query(lower[:, [0, 2]])
    meeting = distance < 0.15
    assert meeting.sum() >= 10, 'the two decks do not reach each other'
    step = np.abs(lower[meeting, 1] - upper[index[meeting], 1])
    assert np.median(step) < 0.02 and step.max() < 0.12, (float(np.median(step)), float(step.max()))
