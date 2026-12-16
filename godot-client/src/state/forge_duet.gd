extends RefCounted
## Two answers for Pim and one phrase of the player's own. The server
## checks both rounds again at the forge when the player sends the tune.

enum Result { IGNORED, MISS, NOTE, ROUND, COMPOSED }
const KEYS := "123"
const LENGTH := 4

var part: String
var phrase: String
var verse := 0
var entered := ""
var answers := ""
var saved := ""
var hint := false


func _init(music: Dictionary) -> void:
	part = music.part
	if music.has("tune"):
		saved = music.tune
		verse = 2
	else:
		phrase = music["call"]


func prompt() -> String:
	return phrase.left(3) if verse == 0 else phrase if verse == 1 else ""


func pattern() -> String:
	var notes := prompt()
	return notes.reverse() if part == "brass" else notes


func tap(digit: String) -> Result:
	if digit.length() != 1 or digit not in KEYS or not saved.is_empty() or entered.length() >= LENGTH:
		return Result.IGNORED
	if verse < 2:
		if pattern()[entered.length()] != digit:
			return Result.MISS
		entered += digit
		if entered == pattern():
			answers += entered
			entered = ""
			verse += 1
			return Result.ROUND
	else:
		entered += digit
		if entered.length() == LENGTH:
			return Result.COMPOSED
	return Result.NOTE


func undo() -> void:
	if verse == 2 and not entered.is_empty():
		entered = entered.left(-1)


func command() -> String:
	if verse != 2 or not saved.is_empty() or entered.length() != LENGTH or answers.length() != 7:
		return ""
	return "#quests knock " + answers + " " + entered
