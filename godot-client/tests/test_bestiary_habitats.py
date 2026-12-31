"""The offline guide and actor review agree with the authored cave homes."""
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


def guide():
    page = (ROOT / "docs/bestiary/creatures.html").read_text(encoding="utf-8")
    data = page.split('<script id="creature-data" type="application/json">', 1)[1]
    return {c["id"]: c for c in json.loads(data.split("</script>", 1)[0])["creatures"]}


def test_in_game_entries_match_the_offline_guide_and_native_look_rating():
    data = json.loads((ROOT / "godot-client/data/reference/bestiary.json").read_bytes())
    rows = guide()
    assert len(data["creatures"]) == len(rows)
    assert {c["id"] for c in data["creatures"]} == rows.keys()
    for entry in data["creatures"]:
        source = rows[entry["id"]]
        for field in ("name", "health", "attack", "defense", "portrait", "fieldMaps", "boss"):
            assert entry[field] == source[field]
        assert entry["rating"] == (source["attack"] + source["defense"] + source["damage"][1]
                                   + source["armor"][1] + source["health"] // 10)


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
