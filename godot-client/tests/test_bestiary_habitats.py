"""The offline guide and actor review agree with the authored cave homes."""
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


def payload():
    page = (ROOT / "docs/bestiary/creatures.html").read_text(encoding="utf-8")
    data = page.split('<script id="creature-data" type="application/json">', 1)[1]
    return json.loads(data.split("</script>", 1)[0])


def guide():
    return {c["id"]: c for c in payload()["creatures"]}


def test_in_game_entries_match_the_offline_guide_and_native_look_rating():
    data = json.loads((ROOT / "godot-client/data/reference/bestiary.json").read_bytes())
    rows = guide()
    assert len(data["creatures"]) == len(rows)
    assert {c["id"] for c in data["creatures"]} == rows.keys()
    for entry in data["creatures"]:
        source = rows[entry["id"]]
        for field in ("name", "health", "attack", "defense", "portrait", "fieldMaps", "boss", "rating"):
            assert entry[field] == source[field]
        assert entry.get("fieldNotes") == source.get("fieldNotes")
        assert entry.get("formerName") == source.get("formerName")
        assert entry.get("command") == source.get("command")
        assert entry["rating"] == (source["attack"] + source["defense"] + source["damage"][1]
                                   + source["armor"][1] + source["health"] // 10)


def test_short_names_and_companion_portraits_still_identify_the_same_species():
    rows = guide()
    assert len({c.get("command", key) for key, c in rows.items()}) == len(rows)
    assert rows["kobold_geomancer"]["formerName"] == "Veinseam Diviner"
    assert rows["kobold_geomancer"]["command"] == "kobold_seer"
    assert rows["queen_of_sorrows"]["command"] == "sivra"
    data = ROOT / "godot-client/data"
    cells = json.loads((data / "actors/companion_portraits.json").read_bytes())
    recipes = json.loads((data / "manufacturing/recipes.json").read_bytes())["recipes"]
    calls = [r for r in recipes if r["skill"] == "summoning" and r["outputImageId"] < 0]
    assert sorted(r["summonPortrait"] for r in calls) == list(range(len(cells)))
    for r in calls:
        assert rows[cells[r["summonPortrait"]]]["name"] == r["output"]


def test_timing_and_hunt_notes_distinguish_visiting_and_permanent_residents():
    rows = guide()
    assert "Hornmere" not in rows["dire_mammoth"]["fieldMaps"]
    assert "Hornmere · Winter only" in rows["dire_mammoth"]["fieldNotes"]
    assert "Stagheath · Autumn only" in rows["autumn_antler_stag"]["fieldNotes"]
    assert "Pinebrow · More at night" in rows["amber_lantern_moth"]["fieldNotes"]
    assert any("marked spider" in note for note in rows["nightweave_spider"]["fieldNotes"])


def test_hunting_grounds_are_connected_and_compare_native_ratings():
    data = json.loads((ROOT / "godot-client/data/reference/bestiary.json").read_bytes())
    rows = {r["id"]: r for r in data["creatures"]}
    areas = data["grounds"]
    assert areas == payload()["grounds"] and len(areas) == 17 + 23
    assert sum(area["kind"] == "Cave" for area in areas.values()) == 23
    assert {k for k, a in areas.items() if "typical" not in a} == {"Lantern Mine", "The Old Seam"}
    for name, area in areas.items():
        assert area["overview"]
        for destination in area["routes"]:
            assert name in areas[destination]["routes"]
        if "typical" not in area:
            continue
        low, high = area["typical"]
        assert 0 < low <= high <= rows[area["peak"]]["rating"]
        assert 1 <= len(area["common"]) <= 3
        for key in [*area["common"], area["peak"]]:
            assert name in rows[key]["fieldMaps"] or any(
                note.startswith(name + " · ") for note in rows[key].get("fieldNotes", []))
    assert areas["Landfall"]["typical"] == [14, 14] and not areas["Landfall"]["hostile"]
    assert areas["Pinebrow Deep Workings"]["peak"] == "nightweave_spider"
    assert "nightweave_spider" not in areas["Pinebrow Deep Workings"]["common"]
    assert areas["Whitepeak"]["typical"] == [477, 488]


def test_each_underground_resident_lists_the_right_cave():
    rows = guide()
    plan = ROOT / "eloria-assets/maps/continent-v2/_continent_v2/content/underground.json"
    for cave in json.loads(plan.read_bytes())["sections"]:
        residents = {key for key, *_ in cave["spawns"]}
        listed = {key for key, row in rows.items() if cave["name"] in row["fieldMaps"]}
        # Some caves also have supplementary server populations. The Old
        # Warren uses only the authored homes, including its quest animals.
        assert residents <= listed, (cave["id"], residents - listed)
        if cave["id"] == "old_warren":
            assert listed == residents
            assert {key for key in listed if "landfall" in rows[key]} == {
                "pit_kobold", "kobold_tunneler", "bramblepaw_forager", "quillhide_scout"}
    roster = ROOT / "godot-client/data/actors/frontier.json"
    for actor in json.loads(roster.read_bytes())["creatures"]:
        info = rows[actor["type"]]["landfall"]
        assert info == actor["landfall"]
        assert info["homes"] == rows[actor["type"]]["fieldMaps"]


def test_defense_groups_are_separate_from_broad_creature_categories():
    rows = guide()
    for key in ("coal_kobold", "pit_kobold", "kobold_geomancer", "kobold_tunneler", "kobold_taskmaster"):
        assert rows[key]["assistFamily"] == "Kobold"
    assert rows["azure_scale_initiate"]["assistFamily"] == rows["azure_scale_magus"]["assistFamily"]
    assert rows["quillhide_scout"]["assistFamily"] != rows["bramblepaw_forager"]["assistFamily"]
    for key in ("rabbit", "mossback_badger", "shale_golem"):
        assert "assistFamily" not in rows[key]
