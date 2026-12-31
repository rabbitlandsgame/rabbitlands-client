extends SceneTree
## The Empty Shelves' reminder scenes: what Ilka Tarn says when a batch is
## under way is that batch's own line (its ingredients and its essence),
## not one sentence shared by all three, and it is shown the way the other
## supply scenes are (her portrait, the player's camera).
const Scenes := preload("res://src/world/campaign_scene.gd")
const SCHOOLS := {
	"life": ["Sage", "Hearthroot", "Life Essences"],
	"fire": ["Flint", "Sunleaf", "Fire Essences"],
	"water": ["Watercress", "Kelp", "Water Essences"],
}
## The house limit for anything a person says.
const SAID_LIMIT := 420
var checks := 0
var failures := 0

func _init() -> void:
	run.call_deferred()

func expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	var definitions: Dictionary = Scenes.scene_definitions()
	var said := {}
	for school: String in SCHOOLS:
		var id := "measure.shelves.basics.reminder_" + school
		var definition: Dictionary = definitions.get(id, {})
		expect(not definition.is_empty(), id + " is a scene")
		expect(definition.get("required_actors", []) == ["mentor"], id + " uses the mentor's portrait")
		expect(definition.get("live_camera", "") == "gameplay" and (definition.get("shots", []) as Array).is_empty(),
			id + " holds the player's camera")
		var lines: Array = definition.get("lines", [])
		expect(lines.size() == 1, id + " is one line")
		if lines.is_empty():
			continue
		var line: Dictionary = lines[0]
		var text := str(line.get("text", ""))
		expect(line.get("speaker", "") == "Ilka Tarn" and line.get("speaker_actor", "") == "mentor",
			id + " is said by Ilka Tarn")
		expect(not text.is_empty() and text.length() <= SAID_LIMIT, id + " is said in at most %d characters" % SAID_LIMIT)
		if school == "fire":
			expect(not text.contains("Lavender"), "Fire Essence needs only Flint and Sunleaf")
		for word: String in SCHOOLS[school]:
			expect(text.contains(word), "%s names %s" % [id, word])
		for other: String in SCHOOLS:
			if other != school:
				expect(not text.contains(SCHOOLS[other][-1]), "%s does not name the %s batch" % [id, other])
		said[text] = school
	expect(said.size() == SCHOOLS.size(), "the three reminders are three different lines")
	print("Shelves reminders: %d checks; %d failures" % [checks, failures])
	quit(1 if failures else 0)
