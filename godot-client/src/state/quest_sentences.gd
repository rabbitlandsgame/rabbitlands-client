extends RefCounted
## Reads the sentences the server already says about quests.
##
## The server tells a finished quest in words: "<Title> complete. Reward: ...",
## "Lesson complete: <title>. +40 Attack XP.", "You received 250 gold and
## 1,500 Overall XP." Nothing here invents a reward: each function takes one of
## those sentences apart, and returns nothing at all for a line it does not
## recognise, so a server that words something differently simply shows the
## line the way it always did.

const COMPLETE_MARK := " complete. Reward: "
const LESSON_MARK := "Lesson complete: "
const RECEIPT_MARK := "You received "
const STORAGE_MARK := " Sent to your storage: "
const CONTRACT_MARK := "Contract complete!"
## The most reward lines a banner lists before it says how many more there are.
const REWARD_LINES := 5

## "<Title> complete. Reward: <rewards>." as {"title", "rewards"}, or {}.
static func completion(message: String) -> Dictionary:
	var line := message.strip_edges()
	var at := line.find(COMPLETE_MARK)
	if at <= 0 or line.contains("\n"):
		return {}
	return {"title": line.substr(0, at).strip_edges(),
		"rewards": split_rewards(line.substr(at + COMPLETE_MARK.length()))}

## "Lesson complete: <title>. +40 Attack XP, +80 Overall XP." as
## {"title", "rewards"}, or {}. The amounts are the server's own.
static func lesson(message: String) -> Dictionary:
	var line := message.strip_edges()
	if not line.begins_with(LESSON_MARK) or line.contains("\n"):
		return {}
	var body := line.substr(LESSON_MARK.length())
	var at := body.find(". +")
	if at <= 0:
		return {}
	var paid := body.substr(at + 2)
	# " Saved to your permanent character." follows the amounts of a lesson
	# played in a borrowed profile.
	var stop := paid.find(". ")
	if stop >= 0:
		paid = paid.substr(0, stop)
	var rewards: Array[String] = []
	for part: String in paid.trim_suffix(".").split(", ", false):
		rewards.append(part.strip_edges().trim_prefix("+"))
	return {"title": body.substr(0, at).strip_edges(), "rewards": rewards}

## "You received 250 gold, 3 Bandage and 1,500 Overall XP." as its parts, one
## a line, or [] for any other line. Two receipts said in one line are added
## together. A refund of pick points is worded the same way and is no reward.
static func receipt(message: String) -> Array[String]:
	var line := message.strip_edges()
	var rewards: Array[String] = []
	if not line.begins_with(RECEIPT_MARK) or line.contains("\n"):
		return rewards
	var parts: Array[String] = []
	var stored: Array[String] = []
	for sentence: String in line.substr(RECEIPT_MARK.length()).split(". " + RECEIPT_MARK, false):
		var body := sentence
		var storage_at := body.find("." + STORAGE_MARK)
		if storage_at >= 0:
			stored.append(body.substr(storage_at + 1 + STORAGE_MARK.length()).strip_edges().trim_suffix("."))
			body = body.substr(0, storage_at)
		body = body.strip_edges().trim_suffix(".")
		if body.is_empty() or body.ends_with("pickpoint") or body.ends_with("pickpoints") \
				or body.ends_with("pickpoint(s)"):
			return []
		parts.append_array(_listed(body))
	rewards = _merged(parts)
	for note: String in stored:
		rewards.append("Sent to storage: " + note)
	return rewards

## "250 gold, 3 Bandage and 1,500 Overall XP" as its three parts. The last two
## are joined by " and "; a name may hold the word too ("Mortar and Pestle"),
## so the join is the last one that a new part follows, and every part opens
## with an amount or with "the" (a perk).
static func _listed(body: String) -> Array[String]:
	var parts: Array[String] = []
	var joint := body.rfind(" and ")
	while joint > 0 and not _opens_a_part(body.substr(joint + 5)):
		joint = body.rfind(" and ", joint - 1)
	var head := body.substr(0, joint) if joint > 0 else body
	for part: String in head.split(", ", false):
		parts.append(part.strip_edges())
	if joint > 0:
		parts.append(body.substr(joint + 5).strip_edges())
	return parts

static func _opens_a_part(text: String) -> bool:
	return text.begins_with("the ") or (not text.is_empty() and text[0] >= "0" and text[0] <= "9")

## The reward half of "<Title> complete. Reward: ..." as one line a reward.
##
## The server joins the parts of one payment with ", " and two payments (the
## last stage and the ending) with "; ". An amount's own thousands comma has
## no space after it, and a note in brackets ("(Bandage placed in storage)")
## stays whole. Two payments of the same thing are added together.
static func split_rewards(granted: String) -> Array[String]:
	var text := granted.strip_edges().trim_suffix(".")
	var parts: Array[String] = []
	var notes: Array[String] = []
	var depth := 0
	var start := 0
	for index: int in text.length() + 1:
		var letter := text[index] if index < text.length() else ";"
		if letter == "(":
			depth += 1
		elif letter == ")":
			depth = maxi(0, depth - 1)
		elif index == text.length() or (depth == 0 and (letter == ";" or (letter == "," \
				and index + 1 < text.length() and text[index + 1] == " "))):
			var part := text.substr(start, index - start).strip_edges()
			start = index + 1
			var note_at := part.find(" (")
			if note_at > 0 and part.ends_with(")"):
				var note := part.substr(note_at + 2, part.length() - note_at - 3).strip_edges()
				if not note.is_empty():
					notes.append(note[0].to_upper() + note.substr(1))
				part = part.substr(0, note_at).strip_edges()
			if not part.is_empty() and part != "nothing but the thanks":
				parts.append(part)
	var rewards := _merged(parts)
	rewards.append_array(notes)
	if rewards.is_empty() and text.contains("nothing but the thanks"):
		rewards.append("Nothing but the thanks")
	return rewards

## Parts in the order first met, with amounts of the same thing added up.
## "3 Bandage" and "Bandage" (the server leaves a single one uncounted) are
## the same thing; a perk ("the Hardy perk") is never counted.
static func _merged(parts: Array[String]) -> Array[String]:
	var order: Array[String] = []
	var amounts: Dictionary = {}
	for part: String in parts:
		var space := part.find(" ")
		var amount := part.substr(0, maxi(space, 0)).replace(",", "")
		var counted := space > 0 and amount.is_valid_int()
		var what := part.substr(space + 1) if counted else part
		if not amounts.has(what):
			order.append(what)
			amounts[what] = 0
		amounts[what] = int(amounts[what]) + (int(amount) if counted else 1)
	var rewards: Array[String] = []
	for what: String in order:
		var total := int(amounts[what])
		rewards.append(what if total == 1 else "%s %s" % [grouped(total), what])
	return rewards

## The two spellings used by lessons and story receipts. A match still
## needs the corresponding XP change before any level can be shown.
static func xp_rows(lines: Array) -> Dictionary:
	var rows := {}
	var skill_total := 0
	for raw: Variant in lines:
		var text := str(raw).strip_edges()
		var words := text.split(" ", false)
		if words.size() != 3 or words[2] not in ["XP", "experience"]:
			continue
		var digits := words[0].replace(",", "")
		if not digits.is_valid_int() or int(digits) <= 0:
			continue
		var skill := words[1].to_lower()
		rows[skill] = {"text": text, "amount": int(digits), "matched": false, "level": 0}
		if skill != "overall":
			skill_total += int(digits)
	if rows.has("overall"):
		# Lesson feedback floats just the extra Overall, while the
		# receipt already includes the individual skill awards in it.
		rows.overall["extra"] = int(rows.overall.amount) - skill_total
	return rows

## A contract's posted pay (the board's own `reward` row), one line a part.
static func contract_rewards(reward: Dictionary) -> Array[String]:
	var rewards: Array[String] = []
	var experience: Dictionary = reward.get("xp", {})
	for skill: Variant in experience:
		if int(experience[skill]) > 0:
			rewards.append("%s %s experience" % [grouped(int(experience[skill])), str(skill).capitalize()])
	if int(reward.get("gold", 0)) > 0:
		rewards.append("%s Gold Coins" % grouped(int(reward.gold)))
	for raw: Variant in reward.get("items", []):
		if raw is Dictionary and not str((raw as Dictionary).get("name", "")).is_empty():
			var count := int((raw as Dictionary).get("count", 1))
			rewards.append(str(raw.name) if count == 1 else "%s %s" % [grouped(count), str(raw.name)])
	if int(reward.get("marks", 0)) > 0:
		rewards.append("%s service %s" % [grouped(int(reward.marks)),
			"mark" if int(reward.marks) == 1 else "marks"])
	return rewards

## "<Title> started. <objective>" names the quest that was just accepted.
## "" for any other line.
static func started_title(message: String) -> String:
	var line := message.strip_edges()
	var at := line.find(" started. ")
	if at <= 0 or line.contains("\n"):
		return ""
	var title := line.substr(0, at).strip_edges()
	# A title is a name, not a sentence.
	return title if title[0] == title[0].to_upper() and not title.contains(". ") else ""

static func grouped(value: int) -> String:
	var digits := str(absi(value))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return ("-" if value < 0 else "") + digits + out
