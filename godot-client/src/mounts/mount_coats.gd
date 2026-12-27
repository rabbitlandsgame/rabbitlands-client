extends RefCounted
## Stable appearance IDs. A preset can replace albedo textures per material;
## palette and pattern layers retain the imported coat's painted detail.
const IDS := ["original", "ashen", "snow", "dappled", "striped", "beacon", "briar"]
const LABELS := {"original":"Original", "ashen":"Ashen", "snow":"Snow",
	"dappled":"Woodland dapple", "striped":"Ember stripes",
	"beacon":"Beacon gold", "briar":"Briar mist"}
const QUESTS := {"beacon":"Help for the Watchpost", "briar":"Hold the Herb Road"}
const PATTERNS := {"beacon":"dappled", "briar":"striped"}
static var _catalogue: Dictionary = {}

## Public rows retain their original pattern for older clients. A finish
## may only refine that exact pattern. The collection is owner-only.
static func resolve_finishes(row: Dictionary) -> bool:
	if row.has("coat_finish"):
		var finish: Variant = row.coat_finish
		if not finish is String or not PATTERNS.has(finish) or PATTERNS[finish] != row.get("coat_id"):
			return false
		row.coat_id = finish
	if not row.has("earned_coats") and not row.has("mount_finishes"): return true
	var earned: Variant = row.get("earned_coats")
	var finishes: Variant = row.get("mount_finishes", {})
	if not earned is Array or earned.size() > QUESTS.size() or not finishes is Dictionary \
			or not row.get("mount_coats") is Dictionary or finishes.size() > row.mount_coats.size():
		return false
	for id: Variant in earned:
		if not id is String or not QUESTS.has(id) or earned.count(id) != 1: return false
	for mount: Variant in finishes:
		var id: Variant = finishes[mount]
		if not mount is String or id not in earned or row.mount_coats.get(mount) != PATTERNS[id]:
			return false
		row.mount_coats[mount] = id
	return true

static func catalogue() -> Dictionary:
	if _catalogue.is_empty():
		_catalogue = JSON.parse_string(FileAccess.get_file_as_string("res://data/mounts/coats.json"))
	return _catalogue

static func preset(mount_id: String, coat_id: String) -> Dictionary:
	if coat_id not in IDS or coat_id == "original": return {}
	var data := catalogue()
	var result: Dictionary = data.presets[coat_id].duplicate(true)
	result.merge(data.get("mountOverrides", {}).get(mount_id, {}).get(coat_id, {}), true)
	return result

static func valid(mount_id: String, coat_id: Variant) -> bool:
	return preload("res://src/mounts/mount_profiles.gd").supports(mount_id) and coat_id is String and coat_id in IDS
