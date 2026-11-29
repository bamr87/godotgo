class_name QuestLog
extends RefCounted
## The keep's quests: an ordered list of things to learn, each with a title, a
## goal to show on screen and a hint for when the player asks.
##
## This class only remembers which are done. Deciding [i]when[/i] one is done
## is a rule of the game and lives in the [code]Game[/code] session, which
## reads the shell's events and the state of the dungeon.

## Every quest, in the order the keep teaches them. [code]goal[/code] is what
## the HUD shows; [code]hint[/code] is what the [code]hint[/code] command says.
const QUESTS: Array[Dictionary] = [
	{
		"id": &"whereami",
		"title": "Find your bearings",
		"goal": "Ask the shell where you are standing.",
		"hint": "Type pwd and press Enter. It prints your working directory: the room you are in.",
	},
	{
		"id": &"look",
		"title": "Light the hall",
		"goal": "The room is dark. List what it holds.",
		"hint": "Type ls. Listing a room lights its torches and shows what is in it.",
	},
	{
		"id": &"read",
		"title": "Read the scroll",
		"goal": "There is a scroll here. Read it.",
		"hint": "Type cat scroll. cat prints the text of a file.",
	},
	{
		"id": &"descend",
		"title": "Into the cellar",
		"goal": "Walk through the door called cellar.",
		"hint":
		"From the gate hall, type cd cellar. A sealed door opens the first time you cd through it.",
	},
	{
		"id": &"unseen",
		"title": "See the unseen",
		"goal": "Something in the cellar is hidden. List everything.",
		"hint": "In the cellar, type ls -a. It shows names that begin with a dot.",
	},
	{
		"id": &"loot",
		"title": "The hidden chest",
		"goal": "Enter the hidden alcove and run the chest.",
		"hint": "From the cellar: cd .alcove and then ./coins",
	},
	{
		"id": &"vermin",
		"title": "Vermin",
		"goal": "A rat stalks the cellar. Find its PID and end it.",
		"hint": "In the cellar, ps shows the rat's PID. Then kill followed by that number.",
	},
	{
		"id": &"brew",
		"title": "The armourer's draught",
		"goal": "In the armoury, make the potion runnable and drink it.",
		"hint": "cd /keep/armoury, then chmod +x potion, then ./potion",
	},
	{
		"id": &"word",
		"title": "The Warden's word",
		"goal": "In the library, search the tome for the Warden's word.",
		"hint": "cd /keep/library, then grep Warden tome",
	},
	{
		"id": &"count",
		"title": "The lectern's question",
		"goal": "Answer the lectern to open the stacks.",
		"hint":
		(
			"./lectern asks its question. sort roster | uniq | wc -l counts the"
			+ " different names. Then ./lectern and that number."
		),
	},
	{
		"id": &"seek",
		"title": "The sigil",
		"goal": "Find the Warden's sigil somewhere in the stacks.",
		"hint": "cd /keep/library/stacks, then find . -name sigil",
	},
	{
		"id": &"carry",
		"title": "Carry it home",
		"goal": "Bring the sigil to your home directory, ~",
		"hint": "mv followed by the path find printed, then ~ (cp works too).",
	},
	{
		"id": &"unseal",
		"title": "Unseal the crypt",
		"goal": "The crypt door has no permissions at all. Open it as root, then enter.",
		"hint":
		"cd /keep, then sudo chmod 755 crypt (the password is the Warden's word), then cd crypt",
	},
	{
		"id": &"unmake",
		"title": "The last Warden",
		"goal": "End the lich. It is root's process, and it will not go politely.",
		"hint": "In the crypt, ps shows its PID. Then sudo kill -9 followed by that number.",
	},
	{
		"id": &"crown",
		"title": "The crown",
		"goal": "Lift the crown.",
		"hint": "In the crypt, with the lich gone and the sigil in your home: ./crown",
	},
]

var _done: Dictionary = {}
var _last_done := -1


## How many quests there are.
func size() -> int:
	return QUESTS.size()


## How many are done.
func done_count() -> int:
	return _done.size()


func is_done(id: StringName) -> bool:
	return _done.has(id)


## Marks a quest done. Returns true the first time, false if it already was or
## no quest has that id.
func complete(id: StringName) -> bool:
	if _done.has(id) or quest(id).is_empty():
		return false
	_done[id] = true
	for index in QUESTS.size():
		if QUESTS[index]["id"] == id:
			_last_done = index
	return true


## The quest with this id, or an empty Dictionary.
func quest(id: StringName) -> Dictionary:
	for entry in QUESTS:
		if entry["id"] == id:
			return entry
	return {}


## The quest to show next: the first open one after the quest finished most
## recently, so a player who skips ahead is led on from where they are and
## brought back to what they skipped at the end. Empty when all are done.
func current() -> Dictionary:
	for step in QUESTS.size():
		var entry := QUESTS[(_last_done + 1 + step) % QUESTS.size()]
		if not _done.has(entry["id"]):
			return entry
	return {}


## Ids of the quests still open, in order.
func open_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for entry in QUESTS:
		if not _done.has(entry["id"]):
			ids.append(entry["id"])
	return ids
