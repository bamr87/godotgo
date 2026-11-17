class_name Records
extends RefCounted
## What the player has achieved in each level, kept in a framework
## [SaveSystem] slot: whether it has been finished, the best time, the best
## medal, which big gems have been found and the fewest hearts lost.
##
## Each figure improves on its own. A slower run that finds a new gem still
## records the gem and leaves the faster time alone, and a gem counts once
## however many runs pick it up. Levels unlock in order: a level is open when
## the one before it has been finished.

## Slot the records live in. A test points this at a slot of its own before it
## builds anything, so the suite never touches the player's file.
static var slot_name := "leap_records"

var _levels: Dictionary = {}


func _init() -> void:
	var stored := SaveSystem.fetch(slot_name, {"levels": {}})
	var levels: Variant = stored.get("levels", {})
	if levels is Dictionary:
		_levels = levels


## Deletes the stored records.
static func erase() -> void:
	SaveSystem.erase(slot_name)


## The record for [param level_id]: [code]completed[/code], [code]time[/code],
## [code]medal[/code], [code]gems[/code] (sorted gem indices) and
## [code]deaths[/code]. A level never finished reports not completed, with no
## time, no medal, no gems and no deaths figure (-1).
func entry(level_id: String) -> Dictionary:
	var stored: Dictionary = _levels.get(level_id, {})
	var gems: Array[int] = []
	for gem: Variant in stored.get("gems", []):
		gems.append(int(gem))
	return {
		"completed": bool(stored.get("completed", false)),
		"time": float(stored.get("time", 0.0)),
		"medal": str(stored.get("medal", Game.MEDAL_NONE)),
		"gems": gems,
		"deaths": int(stored.get("deaths", -1)),
	}


func is_completed(level_id: String) -> bool:
	return entry(level_id)["completed"]


## Records a finished run and saves. Returns what it improved:
## [code]first_clear[/code], [code]new_time[/code], [code]new_medal[/code],
## [code]new_gems[/code] (how many gems were new) and [code]new_deaths[/code].
func submit(
	level_id: String, time: float, gems: Array[int], deaths: int, medal: String
) -> Dictionary:
	var old := entry(level_id)
	var improved := {
		"first_clear": not old["completed"],
		"new_time": not old["completed"] or time < old["time"],
		"new_medal": Game.medal_rank(medal) > Game.medal_rank(old["medal"]),
		"new_gems": 0,
		"new_deaths": old["deaths"] < 0 or deaths < old["deaths"],
	}
	var found: Array[int] = old["gems"]
	for gem in gems:
		if not found.has(gem):
			found.append(gem)
			improved["new_gems"] += 1
	found.sort()
	_levels[level_id] = {
		"completed": true,
		"time": time if improved["new_time"] else old["time"],
		"medal": medal if improved["new_medal"] else old["medal"],
		"gems": found,
		"deaths": deaths if improved["new_deaths"] else old["deaths"],
	}
	save()
	return improved


## True when the level at [param index] of [param ids] may be played: the first
## always, any other once the level before it has been finished.
func is_unlocked(index: int, ids: Array[String]) -> bool:
	if index <= 0:
		return true
	if index >= ids.size():
		return false
	return is_completed(ids[index - 1])


## Index of the first level in [param ids] not yet finished, or the last level
## when all of them have been.
func next_unbeaten(ids: Array[String]) -> int:
	for i in ids.size():
		if not is_completed(ids[i]):
			return i
	return maxi(ids.size() - 1, 0)


## Big gems found across every level in [param ids].
func total_gems(ids: Array[String]) -> int:
	var total := 0
	for id in ids:
		total += (entry(id)["gems"] as Array).size()
	return total


## Writes the records to the slot. Returns the [SaveSystem] error.
func save() -> Error:
	return SaveSystem.store(slot_name, {"levels": _levels})
