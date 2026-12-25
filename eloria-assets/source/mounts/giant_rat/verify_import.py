"""Check a fresh glTF import down to quarter-frame samples with Blender.

Run via Blender with --background --factory-startup --python-exit-code 1
--python verify_import.py, or with a Python installation that provides bpy.
Flags for this script follow -- when launched through Blender.
"""

import argparse
import hashlib
import json
import math
from pathlib import Path
import sys

import bpy


HERE = Path(__file__).resolve().parent
RUNTIME = HERE.parents[3] / 'godot-client/assets/actors/native/mounts/giant_rat.glb'


def surface(obj):
    """Get world-space vertices after skinning, in Blender's Z-up frame."""
    current = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = current.to_mesh()
    try:
        world = current.matrix_world
        return [tuple(world @ vertex.co) for vertex in mesh.vertices]
    finally:
        current.to_mesh_clear()


def check_clip(armature, mesh, clip, minimum_height):
    armature.animation_data_create()
    armature.animation_data.action = clip
    if clip.slots:
        armature.animation_data.action_slot = clip.slots[0]
    start, end = clip.frame_range
    assert end > start
    steps = math.ceil((end - start) * 4)
    floor = math.inf
    for i in range(steps + 1):
        frame = min(end, start + i * .25)
        bpy.context.scene.frame_set(math.floor(frame), subframe=frame - math.floor(frame))
        points = surface(mesh)
        assert points and all(math.isfinite(v) for p in points for v in p)
        floor = min(floor, min(p[2] for p in points))
        if i == 0:
            first = points
    loop = max(math.dist(a, b) for a, b in zip(first, points, strict=True))
    assert loop < .0001, (clip.name, 'open loop', loop)
    assert floor > minimum_height, (clip.name, 'floor penetration', floor)
    return {
        'samples': steps + 1,
        'minimum_surface_height_metres': floor,
        'maximum_loop_surface_difference_metres': loop,
    }


def verify(source, revision):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 60
    bpy.ops.import_scene.gltf(filepath=str(source))
    objects = bpy.context.scene.objects
    armature, = [obj for obj in objects if obj.type == 'ARMATURE']
    # The Blender importer can also add an unskinned bone widget.
    mesh, = [obj for obj in objects if obj.type == 'MESH' and obj.find_armature() == armature]
    joints = len(armature.data.bones)
    assert joints == (34 if revision == 4 else 23)
    assert len(mesh.data.polygons) == (16866 if revision == 4 else 4000)
    expected = {'Idle_A', 'Walk', 'Jog'}
    if revision == 4:
        expected.add('Trot')
    assert set(bpy.data.actions.keys()) == expected
    limit = -.001 if revision == 4 else -.006
    checks = {name: check_clip(armature, mesh, bpy.data.actions[name], limit)
              for name in sorted(expected)}
    return {
        'sha256': hashlib.sha256(source.read_bytes()).hexdigest(),
        'fresh_blender_import': True,
        'bones': joints,
        'clips': checks,
        'failures': 0,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=RUNTIME)
    parser.add_argument('--revision', type=int, choices=[3, 4], default=4)
    parser.add_argument('--report', type=Path, help='Optional new report file')
    argv = [] if '--python' in sys.argv else sys.argv[1:]
    if '--' in sys.argv:
        argv = sys.argv[sys.argv.index('--') + 1:]
    args = parser.parse_args(argv)
    report = verify(args.source.resolve(), args.revision)
    print('GIANT_RAT_BLENDER_CHECKS', json.dumps(report))
    if args.report:
        with args.report.open('x', encoding='utf-8', newline='\n') as f:
            f.write(json.dumps(report, indent=2) + '\n')


if __name__ == '__main__':
    main()
