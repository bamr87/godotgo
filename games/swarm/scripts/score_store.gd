class_name ScoreStore
extends RefCounted
## The table of best runs, kept in a [SaveSystem] slot.
##
## A run is a small dictionary (score, wave reached, level, kills, seconds and
## whether it was won). The table keeps the best [constant MAX_ENTRIES] by
## score and forgets the rest, so the file cannot grow.
##
## The slot name is a constructor argument because tests must never write to
## the slot a player's real runs live in.

## The slot the game itself uses.
const DEFAULT_SLOT := "swarm_scores"
## Runs kept.
const MAX_ENTRIES := 5

## The slot this store reads and writes.
var slot := DEFAULT_SLOT


func _init(slot_name: String = DEFAULT_SLOT) -> void:
	slot = slot_name


## A table row built from a round summary (see [code]Game.summary()[/code]),
## or from a row already saved. A summary carries its length as
## [code]elapsed[/code] and a saved row as [code]seconds[/code]; either is
## accepted. Missing fields become zeroes, so an old or partial one still reads.
static func entry_from(summary: Dictionary) -> Dictionary:
	return {
		"score": int(summary.get("score", 0)),
		"wave": int(summary.get("wave", 0)),
		"level": int(summary.get("level", 1)),
		"kills": int(summary.get("kills", 0)),
		"seconds": int(summary.get("seconds", summary.get("elapsed", 0.0))),
		"won": bool(summary.get("won", false)),
	}


## The saved runs, best first. Rows that are not dictionaries (a hand-edited or
## damaged file) are dropped rather than trusted.
func top() -> Array[Dictionary]:
	var data := SaveSystem.fetch(slot, {"runs": []})
	var out: Array[Dictionary] = []
	var rows: Variant = data.get("runs", [])
	if rows is Array:
		for row: Variant in rows:
			if row is Dictionary:
				out.append(entry_from(row as Dictionary))
	out.sort_custom(_better)
	if out.size() > MAX_ENTRIES:
		out.resize(MAX_ENTRIES)
	return out


## The best score on the table, or 0 for an empty one.
func best_score() -> int:
	var runs := top()
	return int(runs[0]["score"]) if not runs.is_empty() else 0


## Adds a run. Returns its 1-based rank, or 0 when it did not make the table
## and nothing was written.
func submit(summary: Dictionary) -> int:
	var entry := entry_from(summary)
	var runs := top()
	var rank := runs.size() + 1
	for i in runs.size():
		if _better(entry, runs[i]):
			rank = i + 1
			break
	if rank > MAX_ENTRIES:
		return 0
	runs.insert(rank - 1, entry)
	if runs.size() > MAX_ENTRIES:
		runs.resize(MAX_ENTRIES)
	if SaveSystem.store(slot, {"runs": runs}) != OK:
		push_warning("ScoreStore: could not write slot %s" % slot)
		return 0
	return rank


## Forgets every saved run.
func clear() -> void:
	SaveSystem.erase(slot)


# A higher score wins; between equal scores the run that got further does.
static func _better(a: Dictionary, b: Dictionary) -> bool:
	if int(a["score"]) != int(b["score"]):
		return int(a["score"]) > int(b["score"])
	return int(a["wave"]) > int(b["wave"])
