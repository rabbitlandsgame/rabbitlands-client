"""Paired source, visible-art and publication contracts for the isle resources."""
import copy
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

import pytest

HERE = Path(__file__).resolve().parents[1]
ROOT = HERE.parents[3]
sys.path[:0] = [str(HERE),str(ROOT/'tools')]
import harvest_presentation as HP
import publish_harvest_diversity as P
import prepare_isle_harvestables as art
from regional_underground import regional_plans

PLAN = json.loads(P.PLAN.read_bytes())


def read(relative): return json.loads((ROOT/relative).read_bytes())


def underground_sites():
    """The original amendment identifies the deposits, the current plan places them."""
    design = read(P.V2+'/_continent_v2/content/underground.json')
    frames = read(P.V2+'/_continent_v2/content/underground-frames.json')
    amended = {n['objectId']: g['resource'] for g in PLAN['groups'] if g['section'] for n in g['nodes']}
    sites = {}
    for plan in regional_plans(design, frames):
        mid, size = plan['map']['id'], plan['map']['cells']
        for section in plan['sections']:
            for oid, resource, x, y in section['nodes']:
                if oid in amended:
                    assert amended.pop(oid) == resource
                assert (mid, oid) not in sites
                sites[mid, oid] = (resource, [x, y], [x + 0.5, 0.0, size - y - 0.5])
    assert not amended
    return sites


def test_authoring_markers_and_native_resource_labels_agree():
    sites = underground_sites()
    for mid in {mid for mid, _ in sites}:
        world = read(f'{P.V2}/{mid}/client/world.json')
        for node in world['harvestables']:
            assert sites.pop((mid, node['objectId'])) == (node['resource'], node['serverTile'], node['position'])
    assert not sites
    for group in PLAN['groups']:
        if group['section']:
            continue
        world = read(f'{P.V2}/{group["map"]}/client/world.json')
        nodes = {n['objectId']:n for n in world['harvestables']}
        text = (ROOT/f'godot-client/world_authoring/regions/{group["map"]}/{group["map"]}.tscn').read_text()
        source = {}
        for block in re.split(r'(?=\[node )',text):
            if 'parent="Gameplay/Harvestables"' not in block: continue
            extras = re.search(r'extras = (\{.*?\n\})',block,re.S)
            if extras:
                values = json.loads(extras[1]);source[values['objectId']]=values
        for target in group['nodes']:
            node=nodes[target['objectId']]
            assert node['resource']==group['resource']
            assert node['serverTile']==target['tile'] and node['position']==target['position']
            authored=source[target['objectId']]
            assert authored['resource']==group['resource']
            assert authored['grouping']==node['grouping']==group['grouping']
            assert authored['groupingName']==group['name']


def test_changed_group_markers_use_the_normal_tile_rounding_rule():
    for region in {g['map'] for g in PLAN['groups'] if not g['section']}:
        world=read(f'{P.V2}/{region}/client/world.json')
        names={g['id']:g['name'] for g in world['harvestGroupings']}
        records=[dict(n,**({'groupingName':names[n['grouping']]} if n.get('grouping') else {})) for n in world['harvestables']]
        expected=HP.package_entries(records,[],world['coordinateTransform']['serverOrigin'])[1]
        assert world['harvestGroupings']==expected


def test_resource_only_amendment_keeps_all_static_world_fields():
    for region in {g['map'] for g in PLAN['groups']}:
        relative=f'{P.V2}/{region}/client/world.json'
        old=json.loads(subprocess.check_output(['git','-C',str(ROOT),'show',PLAN['clientBase']+':'+relative]))
        new=read(relative)
        # The amendment's promise holds while the package is still the one it amended; a later full republication
        # (a new bake of the scene, e.g. the 2026-11-14 harvest coverage pass) rewrites provenance and collision.
        if new['provenance'].get('snapshotSha256')!=old['provenance'].get('snapshotSha256'):
            continue
        if region == 'landfall_insides':
            # Later landscape bakes legitimately retarget a return to a clear
            # outside tile. The interior pad, position, target map, label and
            # every other field still have to match the amendment baseline.
            import underground_source
            source = (ROOT / P.V2 / '_continent_v2/content/underground.json').read_bytes()
            assert new['provenance']['sourceSha256'] == hashlib.sha256(source).hexdigest()
            returns = {d['object']: d for section in json.loads(source)['sections']
                       for d in underground_source.doors(section)}
            for field in ('portals', 'interactives'):
                for row in old[field]:
                    if row['objectId'] in returns and 'destinationMap' in row:
                        door = returns[row['objectId']]
                        assert row['destinationMap'] == door['map']
                        row['destinationTile'] = door['returnTile']
        for document in (old,new):
            document.pop('harvestables');document.pop('harvestGroupings',None)
            document['provenance'].pop(P.KEY,None)
            if region=='landfall_insides': document['provenance'].pop('sourceSha256')
        assert old==new,region


def test_retained_harvest_models_refuse_unreviewed_changes():
    record = next(r for r in read(art.SOURCE)['models'] if 'currentKitSha256' in r)
    original, output = ROOT / record['source'], ROOT / record['output']
    for key in ('sourceSha256', 'currentKitSha256', 'sha256', 'images'):
        with pytest.raises(ValueError):
            art.retained_plant({**record, key: None}, original, output)


def test_new_imported_art_and_palettes_are_bound_to_real_source_files():
    source=read(art.SOURCE)
    catalog=read('godot-client/data/world/objects.json')['harvestables']
    total_bytes=0
    for record in source['models']:
        original=ROOT/record['source'];output=ROOT/record['output']
        if 'currentKitSha256' in record:
            assert hashlib.sha256(original.read_bytes()).hexdigest() == record['currentKitSha256']
            assert art.retained_plant(record, original, output) == output.read_bytes()
        else:
            assert hashlib.sha256(original.read_bytes()).hexdigest() == record['sourceSha256']
        assert hashlib.sha256(output.read_bytes()).hexdigest()==record['sha256']
        assert record['sourceBinaryPrefixPreserved'] and not record['newModelGeneration']
        entry=catalog['models'][catalog['resources'][record['resource']]]
        assert not entry.get('retired') and 90<=entry['triangles']<=2600
        assert entry['sha256']==record['sha256']
        total_bytes+=output.stat().st_size
    assert total_bytes<20*1024*1024
    for name in art.MINERALS:
        entry=catalog['models'][catalog['resources'][name]]
        assert not entry.get('retired') and entry['resourcePalette']==source['mineralPalettes'][name]
        if name!='Bog Iron':
            assert len(catalog['wallVariants'][name])==3
            assert all(catalog['models'][key]['label']==name and catalog['models'][key]['placement']=='wall'
                       for key in catalog['wallVariants'][name])


def test_paired_server_rows_match_every_amended_site():
    server=os.environ.get('RABBITLANDS_SERVER_ROOT')
    if not server: pytest.skip('Set RABBITLANDS_SERVER_ROOT to the paired server checkout')
    sys.path.insert(0,server)
    from eloria.harvesting import load_harvesting
    profile = Path(server) / 'config/eloria'
    resources, nodes = load_harvesting(profile / 'harvesting.txt', overlay=True)
    sites = underground_sites()
    interiors = {mid for mid, _ in sites}
    assert {key for key in nodes if key[0] in interiors} == set(sites)
    gems = {(s['map'], s['id']): s for s in json.loads((profile / 'gem_deposits.json').read_bytes())}
    for key, (resource, tile, _) in sites.items():
        if key in gems:
            assert (resource, tile) == (gems[key]['host'], gems[key]['tile'])
            resource = gems[key]['gem']
        node = nodes[key]
        assert resource in resources and (node.resource, [node.x, node.y]) == (resource, tile)
    for group in PLAN['groups']:
        if group['section']:
            continue
        assert group['resource'] in resources
        for target in group['nodes']:
            node=nodes[group['map'],target['objectId']]
            assert [node.x,node.y]==target['tile'] and node.resource==group['resource']
