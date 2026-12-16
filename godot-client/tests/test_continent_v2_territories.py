"""Recorded dynamic section ownership, shared vertices, mirrored patches and external frozen crops.

sw_isle, tollholms and gull_skerries (owner decisions D2a-D2c) share one conditioned base: sw_isle's terrain grid
covers the whole group and the other two are byte crops of it, so the vertices two neighbours share are bit-identical.
These tests run godot-client/tools/continent_v2_territories.py on the committed territories, and show that each
check catches the fault it is there for.
"""
from __future__ import annotations

import dataclasses
from pathlib import Path
import re
import sys

import numpy as np
import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "godot-client" / "tools"))
import continent_v2_territories as T  # noqa: E402


@pytest.fixture(scope="module")
def territories():
    return T.load_territories()


@pytest.fixture(scope="module")
def lattice(territories):
    return T.Lattice.of(territories)


def active_partition():
    """The catalog's partition folder (A3: partition-inputs-a3) and a resolver for its recorded input files."""
    import bootstrap_continent_v2_territory as B
    folder = B.partition_folder()
    provenance = T._json(folder / "input-provenance.json")
    def located(name):
        record = provenance["files"][name]
        return ROOT / record["path"] if "path" in record else folder / name
    return folder, located


def by_id(territories, identity):
    return next(t for t in territories if t.id == identity)


def replaced(territories, identity, **changes):
    return [dataclasses.replace(t, **changes) if t.id == identity else t for t in territories]


def vertex_index(territory, x, z):
    column, row = (x - territory.first_vertex[0]) / T.CELL, (z - territory.first_vertex[1]) / T.CELL
    assert column == int(column) and row == int(row)
    return int(row), int(column)


def test_the_catalog_lists_recorded_partition(territories):
    _, located = active_partition()
    recorded = T._json(located("sections_spec.json"))
    sections = recorded["sections"]
    assert [t.id for t in territories] == [s["mapId"] for s in sorted(sections,key=lambda s:s["label"])]
    assert len(territories) == 17
    assert not set(recorded["retiredMapIds"]) & {t.id for t in territories}
    for t in territories:
        section=next(s for s in sections if s["mapId"]==t.id)
        assert t.polygons == section["ownershipPolygons"]


def test_scene_frames_agree_with_manifests_and_specs(territories):
    problems,report=T.check_frames(territories)
    assert problems == []
    for t in territories:
        assert all(type(v) is int and v%6==0 and v<=2048 for v in t.spec["server"]["cells"])
        assert all(float(v).is_integer() for v in t.translation)
    # A3 dissolved Ravenhead's pure-sea ring: every section is one ring now
    assert all(len(t.polygons)==1 for t in territories)


def test_all_new_bases_are_byte_crops_of_frozen_external_group(territories):
    problems,report=T.check_crops(territories)
    assert problems==[] and set(report)=={t.id for t in territories}
    assert all(e=={"parent":"isles-group-terrain","heights":True,"colors":True,"frame":True} for e in report.values())


def test_external_crop_hash_grid_and_bounds_faults_are_caught(territories):
    import copy
    t=territories[0]
    for kind in ("hash","grid","bounds"):
        provenance=copy.deepcopy(t.provenance)
        if kind=="hash": provenance["crop"]["parentFiles"]["heights"]["sha256"]="0"*64
        elif kind=="grid": provenance["crop"]["parentGrid"]["cellMetres"]=3
        else: provenance["crop"]["col0"]=-1
        problems,_=T.check_crops([dataclasses.replace(t,provenance=provenance)])
        assert problems,kind
    heights=t.heights.copy(); heights[0,0]+=1
    assert T.check_crops([dataclasses.replace(t,heights=heights)])[0]


def test_ownership_polygons_do_not_overlap_and_own_every_island(territories,lattice):
    problems,report=T.check_ownership(territories,lattice)
    assert problems==[]
    assert not any(report["overlappingCells"].values())
    assert report["unownedIslandLandM2"]==0 and report["islandLandM2"]>2_000_000
    _, located = active_partition()
    recorded=T._json(located("check_report.json"))
    assert report["mainlandM2"]["owned"]==4*recorded["mainlandVerticesOwned"]
    # ground v2 sank the old north-east mainland stub: every land component is an owned island
    assert report["mainlandComponents"]==0


def test_shared_border_vertices_are_byte_equal(territories,lattice):
    problems,report=T.check_seams(territories,lattice)
    assert problems==[]
    for entry in report.values():
        if entry["sharedVertices"]:
            assert entry["baseDifferences"]==0 and entry["waterNearShared"]==[]
            assert all(value==0 for key,value in entry.items() if key.startswith("sculptedShared_"))
    # A3: the knob is Coilmere's jetty (Jadestair merged into it) and the pier Ravenhead's; no mole spans a border.
    # Cliff lines 2026-11-30: three road-side cliff lines cross or touch a border (Landfall's south road with Pinebrow
    # and Brambleshaw, its north road with Twinbrook, Hornmere's citadel wall with Whitepeak). Their shared vertices
    # carry no sculpt; each is shaped by ONE one-vertex Set patch, seam-cl-<continent x>-<continent z>, declared
    # identically in every isle that shares the vertex (check_seams: mirrored, nothing sculpted under it). No other
    # cliff patch may span a border.
    # The west slope of Pine Knoll has six more Set vertices on its ridge.
    # Keep the exception to those exact points, mirrored on both sides.
    knoll = {f"seam-pine-knoll-863-{z}": [863, z] for z in range(7221, 7232, 2)}
    mirrored = {i for entry in report.values() for i in entry.get("mirroredPatches", [])}
    assert {i for i in mirrored if not re.fullmatch(r"seam-cl-\d+-\d+", i)} == set(knoll)
    for t in territories:
        local = {p["id"]: p for p in T.patches(t) if p["id"].startswith("seam-pine-knoll-")}
        assert set(local) == (set(knoll) if t.id in {"landfall", "warrenmead"} else set())
        for key, patch in local.items():
            assert patch["continentOrigin"][::2] == knoll[key]
        for patch in T.patches(t):
            if patch["id"].startswith("seam-cl-") or patch["id"] in knoll:
                assert patch["id"] in mirrored,patch["id"]
                assert (patch["shape"],patch["operation"],patch["size"],patch["feather"],patch["enabled"])==(1,1,[1.0,1.0],0.0,True),patch
    assert [p["id"] for p in T.patches(by_id(territories,"ravenhead"))]==["seam-mole-pier"]
    assert [p["id"] for p in T.patches(by_id(territories,"coilmere"))]==["seam-mole-knob"]
    # Map polish 2026-11-16: terrain pads under seated buildings (mq-pad-*) and path or brook-bank grading (pt-*,
    # pt2-*, pt3-*) are sculpted inside one territory, and the checks above (no shared vertex sculpted, no mirrored
    # patch) hold every one of them off the borders. Any other kind of patch is new and needs that review first.
    # Rounds 4-6 (2026-11-17) added pad-bank grading (mq4-bank-*, Brambleshaw) and brook and creek grading (pt4-*,
    # pt5-*, Twinbrook and Warrenmead), reviewed the same way: the checks above hold them inside their territory.
    seam={"seam-mole-pier","seam-mole-knob"}
    others=[p["id"] for t in territories for p in T.patches(t) if p["id"] not in seam]
    assert sum(len(T.patches(t)) for t in territories)==2+len(others)
    kinds=r"(mq-pad-|mq4-bank-|pt[2-5]?-|seam-cl-\d+-\d+$)"
    assert not [i for i in others if i not in knoll and not re.match(kinds, i)]


def shared_pair(territories,lattice):
    a=by_id(territories,"hearthcroft"); b=by_id(territories,"ringholm")
    mask=T.authority(a,lattice)&T.authority(b,lattice)&T._covered(a,lattice)&T._covered(b,lattice)
    row,col=np.argwhere(mask)[0]; x,z=lattice.xz()
    return a,b,float(x[col]),float(z[row])


def test_a_changed_shared_vertex_is_caught(territories,lattice):
    a,b,x,z=shared_pair(territories,lattice); heights=b.heights.copy(); row,col=vertex_index(b,x,z)
    heights[row,col]=np.nextafter(heights[row,col],np.float32(np.inf))
    problems,_=T.check_seams([a,dataclasses.replace(b,heights=heights)],lattice)
    assert any("shared vertices differ in the base" in p for p in problems)


def test_a_sculpted_shared_vertex_is_caught(territories,lattice,monkeypatch):
    a,b,x,z=shared_pair(territories,lattice); original=T.sculpt_deltas
    def sculpted(t):
        values,problems=original(t)
        if t.id==b.id:
            values=values.copy(); values[vertex_index(t,x,z)]=0.25
        return values,problems
    monkeypatch.setattr(T,"sculpt_deltas",sculpted)
    assert any("sculpts 1 shared vertices" in p for p in T.check_seams([a,b],lattice)[0])


def test_unmirrored_and_moved_seam_patch_are_caught(territories,lattice,monkeypatch):
    # A3 has no patch on a border; put a mole on the Hearthcroft|Ringholm seam to show the check still bites
    a,b,x,z=shared_pair(territories,lattice); original=T.patches
    mole=dict(original(by_id(territories,"ravenhead"))[0],id="test-mole",continentOrigin=[x,2.0,z])
    def declared(holders,size=None):
        return lambda t: original(t)+([dict(mole,size=size or mole["size"]) if t.id==b.id and size else mole]
                                      if t.id in holders else [])
    monkeypatch.setattr(T,"patches",declared({a.id,b.id}))
    problems,report=T.check_seams([a,b],lattice)
    assert problems==[] and report[f"{a.id}|{b.id}"]["mirroredPatches"]==["test-mole"]
    monkeypatch.setattr(T,"patches",declared({a.id}))
    assert any(f"only {a.id} declares" in p for p in T.check_seams([a,b],lattice)[0])
    monkeypatch.setattr(T,"patches",declared({a.id,b.id},size=[40.0,12.0]))
    assert any("declared differently" in p for p in T.check_seams([a,b],lattice)[0])


def test_mirrored_patch_still_checks_sculpt_beyond_the_shared_line(territories, lattice, monkeypatch):
    a, b, x, z = shared_pair(territories, lattice)
    overlap = T.authority(a, lattice) & T.authority(b, lattice)
    on_a = T.authority(a, lattice) & ~overlap & T._covered(a, lattice)
    rows, cols = np.nonzero(on_a)
    xs, zs = lattice.xz()
    near = np.argmin((xs[cols] - x) ** 2 + (zs[rows] - z) ** 2)
    ex, ez = xs[cols[near]], zs[rows[near]]
    patch = dict(T.patches(by_id(territories, "ravenhead"))[0], id="shared-quay",
                 continentOrigin=[x, 2., z], basis=np.eye(3).ravel().tolist(), size=[60., 60.])
    monkeypatch.setattr(T, "patches", lambda t: [patch])

    def sculpted(t):
        field = np.zeros(t.heights.shape, np.float32)
        if t.id == a.id:
            field[vertex_index(t, ex, ez)] = 0.1
        return field, []

    monkeypatch.setattr(T, "sculpt_deltas", sculpted)
    problems, report = T.check_seams([a, b], lattice)
    assert len(problems) == 1 and f"under seam patch shared-quay, e.g. ({ex:.0f}, {ez:.0f})" in problems[0]
    entry = report[f"{a.id}|{b.id}"]
    assert entry[f"sculptedShared_{a.id}"] == 0 and entry[f"sculptUnderMoles_{a.id}"] == 1


def test_water_near_shared_vertices_is_caught(territories,lattice,monkeypatch):
    a,b,x,z=shared_pair(territories,lattice); original=T.water_features
    monkeypatch.setattr(T,"water_features",lambda t: original(t)+([{"kind":"river","path":"Rivers/test","xz":np.array([[x,z]]),"reach":1}] if t.id==b.id else []))
    assert any("river Rivers/test comes within" in p for p in T.check_seams([a,b],lattice)[0])


def test_a_changed_ownership_ring_and_overlapping_ownership_are_caught(territories,lattice):
    raven=by_id(territories,"ravenhead")
    changed=replaced(territories,raven.id,polygons=[raven.polygons[0][:-1]])
    assert any("ownership sha" in p for p in T.check_frames(changed)[0])
    a,b,_,_=shared_pair(territories,lattice)
    changed=dataclasses.replace(b,polygons=a.polygons,polygon=a.polygon)
    assert any("overlap" in p for p in T.check_ownership([a,changed],lattice)[0])


@pytest.mark.parametrize("offset", [0, T.CELL / 2])
def test_ring_windows_preserve_multiring_and_outside_ownership(territories, offset):
    x = np.arange(-14., 23., T.CELL) + offset
    z = np.arange(-18., 17., T.CELL) + offset
    islands = dataclasses.replace(territories[0], polygons=[
        [[-6, 0], [-1, -7], [6, 0], [0, 6]],
        [[-5, 0], [0, 0], [0, 5], [-5, 5]],
        [[16, -21], [30, -20], [31, 4], [16, 3]],
        [[30, 40], [80, 40], [75, 45]],
    ])
    full = T.territory_classify(x[None, :], z[:, None], islands)
    np.testing.assert_array_equal(T._grid_classify(x, z, islands), full)


def test_classify_counts_edges_as_owned_and_interiors_strictly():
    square=[[1,1],[5,1],[5,5],[1,5]]
    assert T.classify(np.array([3,1,5,0]),np.array([3,3,5,3]),square).tolist()==[1,2,2,0]
    assert T.polygons_sha([square])==T.polygon_sha(square)
    assert T.polygons_sha([square,square])!=T.polygon_sha(square)


def test_each_catalog_entry_names_its_published_package(territories):
    problems,report=T.check_published(territories)
    assert problems==[]
    for t in territories:
        assert report[t.id]["publishedManifestPath"]==f"res://../eloria-assets/maps/continent-v2/{t.id}/client/world.json"


def served_fixture(root, *, served_grid=True, status="continent-v2-client-preview", origin=(1023, 993),
                   publish=True, row=None):
    """A checkout holding one v2 catalog entry, its registry row and (when `publish`) its client package."""
    resource = "res://../eloria-assets/maps/continent-v2/isle/client/world.json"
    catalog = root / "godot-client" / "world_authoring" / "continent-v2" / "territories.json"
    registry = root / "godot-client" / "data" / "maps" / "registry.json"
    package = root / "eloria-assets" / "maps" / "continent-v2" / "isle" / "client" / "world.json"
    for path in (catalog, registry, package):
        path.parent.mkdir(parents=True, exist_ok=True)
    transform = {"serverOrigin": list(origin), "serverCells": [2046, 2046], "metresPerTile": 1.0,
                 "invertServerY": True}
    catalog.write_text(T.json.dumps({"schema": "eloria-map-authoring-territories-v1", "entries": [
        {"id": "isle", "label": "Isle", "manifestPath": "res://../eloria-assets/maps/continent-v2/isle/world.json",
         "publishedManifestPath": resource}]}), encoding="utf-8")
    registry.write_text(T.json.dumps({"maps": {"isle": {
        "manifest": resource, "status": status, "coordinateTransform": transform,
        "continentGeography": {"translation": [1418.0, 0.0, 7270.0]}, **(row or {})}}}), encoding="utf-8")
    if publish:
        collision = {"cellMetres": 0.5}
        if served_grid:
            collision["servedGrid"] = {"binary": "served-grid.escg.gz", "format": "ESCG-v2"}
        package.write_text(T.json.dumps({"coordinateTransform": transform, "collision": collision,
                                         "continentGeography": {"translation": [1418, 0, 7270]}}), encoding="utf-8")
    return catalog


def test_a_served_territorys_frame_is_frozen(tmp_path):
    same = {"isle": {"origin": [1023, 993], "cells": [2046, 2046], "translation": [1418.0, 0.0, 7270.0]}}
    # a client preview (no served grid, not served in the registry) may still move: D2b moved sw_isle by 30 tiles
    preview = served_fixture(tmp_path / "preview", served_grid=False)
    assert T.served_frames(preview) == {}
    assert T.served_frame_problems({"isle": dict(same["isle"], origin=[1023, 963])}, preview) == []
    # once the package ships a served grid, the frame it was exported in is frozen
    served = served_fixture(tmp_path / "served")
    assert T.served_frames(served)["isle"]["origin"] == [1023, 993]
    assert T.served_frame_problems(same, served) == []
    moved = T.served_frame_problems({"isle": dict(same["isle"], origin=[1023, 963])}, served)
    assert len(moved) == 1 and "server origin would move from [1023, 993] to [1023, 963]" in moved[0]
    assert "position migration" in moved[0]
    resized = T.served_frame_problems({"isle": dict(same["isle"], cells=[2040, 2040])}, served)
    shifted = T.served_frame_problems({"isle": dict(same["isle"], translation=[1418.0, 0.0, 7240.0])}, served)
    assert any("server cells" in p for p in resized) and any("continent translation" in p for p in shifted)
    assert any("has no frame here" in p for p in T.served_frame_problems({}, served))
    # the registry's served status counts too, even before the package is republished
    registered = served_fixture(tmp_path / "registered", served_grid=False, status=T.SERVED_STATUS, publish=False)
    assert "registry row is continent-v2-served" in T.served_frames(registered)["isle"]["why"]
    assert T.served_frame_problems({"isle": dict(same["isle"], origin=[1023, 963])}, registered)


def test_a_served_row_names_the_map_as_the_catalog_does(tmp_path):
    promoted = {"label": "Isle", "landscapeTransitions": True}
    good = served_fixture(tmp_path / "good", status=T.SERVED_STATUS, row=promoted)
    assert T.served_row_problems(good) == []
    # a client preview is not held to it: it may still wait for its server map, unlabelled
    preview = served_fixture(tmp_path / "preview", row={"requiresServerMap": "not published on the server yet"})
    assert T.served_row_problems(preview) == []
    renamed = served_fixture(tmp_path / "renamed", status=T.SERVED_STATUS, row=dict(promoted, label="Sw Isle"))
    assert ["isle: the served registry row's label 'Sw Isle' is not the catalog's 'Isle'"] ==         T.served_row_problems(renamed)
    unlabelled = served_fixture(tmp_path / "unlabelled", status=T.SERVED_STATUS, row={"landscapeTransitions": True})
    assert any("label None" in p for p in T.served_row_problems(unlabelled))
    walled = served_fixture(tmp_path / "walled", status=T.SERVED_STATUS, row=dict(promoted, landscapeTransitions=False))
    assert any("landscapeTransitions is False" in p for p in T.served_row_problems(walled))
    waiting = served_fixture(tmp_path / "waiting", status=T.SERVED_STATUS,
                             row=dict(promoted, requiresServerMap="2046x2046 server tiles"))
    assert any("still says it requires a server map" in p for p in T.served_row_problems(waiting))


def test_served_packages_from_another_export_run_are_caught(tmp_path):
    catalog = served_fixture(tmp_path / "run")
    package = tmp_path / "run" / "eloria-assets" / "maps" / "continent-v2" / "isle" / "client" / "world.json"
    manifest = T.json.loads(package.read_text(encoding="utf-8"))
    own = {"snapshotSha256": "a" * 64, "servedGridSha256": "b" * 64}
    manifest["collision"].update(sourceSnapshotSha256=own["snapshotSha256"], groupExport={"maps": {"isle": own}})
    manifest["collision"]["servedGrid"]["sha256"] = own["servedGridSha256"]
    package.write_text(T.json.dumps(manifest), encoding="utf-8")
    assert T.served_group_problems(catalog) == []
    manifest["collision"]["groupExport"]["maps"]["isle"]["servedGridSha256"] = "c" * 64
    package.write_text(T.json.dumps(manifest), encoding="utf-8")
    assert ["another export run" in p for p in T.served_group_problems(catalog)] == [True]
    # a preview without a served grid is not held to it
    assert T.served_group_problems(served_fixture(tmp_path / "preview", served_grid=False)) == []


def test_the_committed_frames_are_not_moved(territories):
    stubs = {t.id: {"origin": t.manifest["server"]["origin"], "cells": t.manifest["server"]["cells"],
                    "translation": list(t.translation)} for t in territories}
    assert T.served_frame_problems(stubs) == []


def test_prospective_entries_preserve_served_new_ids(tmp_path):
    catalog=served_fixture(tmp_path)
    entries=T._json(catalog)["entries"]
    assert T.served_frame_problems({},catalog,entries)
    assert T.served_frames(catalog,[])=={}


def test_scene_hierarchy_applies_position_rotation_scale_and_row_listed_basis():
    parent=T.Section("node",{}, {"position":"Vector3(10, 2, 20)","rotation_degrees":"Vector3(0, 90, 0)","scale":"Vector3(2, 1, 3)"})
    child=T.Section("node",{}, {"position":"Vector3(1, 0, 0)"})
    scene=T.Scene(Path("fixture.tscn"),{}, {}, {"Wrapper":parent,"Wrapper/Child":child})
    assert np.allclose(scene.world("Wrapper/Child")[:3,3],[10,2,18])
    # Godot 4.7.2 saves that parent node as this text. The nine values are the basis ROWS, so in x/z the X axis is
    # (t0, t6) = (0, -2) and the Z axis (t2, t8) = (3, 0); read as columns, the X axis would be (0, 3).
    saved="Transform3D(-8.742278e-08, 0, 3, 0, 1, 0, -2, 0, -1.3113416e-07, 10, 2, 20)"
    euler=T.transform_matrix("\n".join(f"{k} = {v}" for k,v in parent.properties.items()))
    for matrix in (T.transform(saved), T.transform_matrix("transform = "+saved)):
        assert np.allclose(matrix[:3,0],[0,0,-2],atol=1e-6) and np.allclose(matrix[:3,2],[3,0,0],atol=1e-6)
        assert np.allclose(matrix,euler,atol=1e-6)
        assert np.allclose(matrix @ [1,0,0,1],[10,2,18,1],atol=1e-6)
    scene.nodes["Wrapper"]=T.Section("node",{}, {"transform":saved})
    assert np.allclose(scene.world("Wrapper/Child")[:3,3],[10,2,18],atol=1e-6)


def test_bad_frame_cell_and_translation_contracts_are_caught(territories):
    import copy
    t=territories[0]; spec=copy.deepcopy(t.spec); spec["server"]["cells"][0]+=1
    changed=dataclasses.replace(t,spec=spec,translation=t.translation+np.array([0.5,0,0]))
    problems,_=T.check_frames([changed])
    assert any("multiples of six" in p for p in problems)
    assert any("whole continent metres" in p for p in problems)


def test_active_plan_owners_use_positions_and_reject_unknown_schemas():
    import copy
    import bootstrap_continent_v2_territory as B
    from shapely.geometry import Polygon,Point
    from shapely.ops import unary_union
    _, located = active_partition()
    recorded=T._json(located("sections_spec.json"))
    shapes=[(s["mapId"],unary_union([Polygon(r) for r in s["ownershipPolygons"]])) for s in recorded["sections"]]
    retired=set(recorded["retiredMapIds"])
    plan=T._json(B.PLAN); source=T._json(located("source-plan.json"))
    for landmark,original in zip(plan["landmarks"],source["landmarks"]):
        expected=next(rid for rid,shape in shapes if shape.covers(Point(original["x"],original["z"])))
        assert landmark["territory"]==expected
        assert dict(landmark,territory=original["territory"])==original
    B.reassign_active_owners(copy.deepcopy(plan),shapes,retired)
    with pytest.raises(ValueError,match="unresolved nonposition"):
        B.reassign_active_owners({"ferry":{"territory":next(iter(retired)),"id":"unknown"}},shapes,retired)
    with pytest.raises(ValueError,match="outside section"):
        B.reassign_active_owners({"landmark":{"territory":next(iter(retired)),"x":0,"z":0}},shapes,retired)
    with pytest.raises(ValueError,match="retired ID"):
        B.reassign_active_owners({"connections":{"maps":[next(iter(retired))]}},shapes,retired)


def test_water_clearance_uses_transformed_ellipse_instead_of_outer_circle():
    angle = np.pi/5
    rotate = np.array([[np.cos(angle), -np.sin(angle)], [np.sin(angle), np.cos(angle)]])
    feature = {"kind": "water region", "path": "WaterRegions/oval", "xz": np.array([[12., 30.]]),
               "ellipse": rotate @ np.diag([20., 3.])}
    local = np.array([[0., 8.], [25., 0.], [0., 2.], [0., 3.5]])
    world = local @ rotate.T + feature["xz"][0]
    np.testing.assert_allclose(T._distance_to_water(feature, world[:, 0], world[:, 1]),
                               [5., 5., 0., .5], atol=1e-10)
    # The enclosing radius-20 circle would wrongly flag the first point, while
    # the last point must still fail the two-metre seam rule.
    assert T._distance_to_water(feature, world[:1,0], world[:1,1])[0] > T.SEAM_WATER_CLEARANCE
    assert T._distance_to_water(feature, world[3:,0], world[3:,1])[0] < T.SEAM_WATER_CLEARANCE
