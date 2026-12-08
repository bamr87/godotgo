class_name ScoreStore
extends RefCounted
## What the player has done so far, persisted through the framework's
## [SaveSystem]: the best score, stars and chain on each Journey level, and the
## Surge high-score table.
##
## Kept behind a small object rather than called statically so a test can point
## it at a throwaway slot and delete that slot afterwards, instead of trampling
## the progress of whoever is actually playing.
##
## Stars are what unlock the next level, so a level's record exists from the
## first time it is played to an ending, won or lost; a lost level simply has no
## stars yet. Each figure is kept at its own best, so a low-scoring run with a
## long chain still improves the chain.
##
## [codeblock]
## var store := ScoreStore.new()
## store.record_level("first_drop", 520, 2, 1)   # true, the first is a best
## store.is_unlocked(2)                          # true, level 1 has a star
## store.record_surge(4200, 31, 4, 20260911)     # 1, top of the table
## [/codeblock]

## The slot the game itself uses.
const SLOT := "cascade-progress"
## Key holding the per-level records inside the saved data.
const KEY_LEVELS := "levels"
## Key holding the Surge table inside the saved data.
const KEY_SURGE := "surge"
## Keys inside one level's record.
const KEY_BEST_SCORE := "best_score"
const KEY_STARS := "stars"
const KEY_BEST_CHAIN := "best_chain"
## Keys inside one Surge entry.
const KEY_SCORE := "score"
const KEY_ROWS := "rows"
const KEY_CHAIN := "chain"
const KEY_SEED := "seed"
## How many Surge runs the table keeps.
const SURGE_ENTRIES := 5

## The [SaveSystem] slot this store reads and writes. Set once in [method _init]:
## changing it afterwards would leave the previous slot's records in memory and
## write them into the new one, so construct another store instead.
var slot := SLOT

# level id -> {best_score: int, stars: int, best_chain: int}. Held in memory so
# the level map can be drawn without touching the disk.
var _levels := {}
# Best first, at most SURGE_ENTRIES long.
var _surge: Array[Dictionary] = []


func _init(save_slot: String = SLOT) -> void:
	slot = save_slot
	load_scores()


## Re-reads the slot, discarding anything held in memory. A missing or unreadable
## slot leaves an empty store rather than an error: a first run is not a failure.
func load_scores() -> void:
	_levels.clear()
	_surge.clear()
	var data := SaveSystem.fetch(slot, {})
	var saved: Variant = data.get(KEY_LEVELS, {})
	if saved is Dictionary:
		var levels: Dictionary = saved
		for key: Variant in levels:
			var entry: Variant = levels[key]
			if not entry is Dictionary:
				continue
			var record: Dictionary = entry
			_levels[str(key)] = {
				# JSON has a single number type, so every count comes back a float.
				KEY_BEST_SCORE: maxi(int(record.get(KEY_BEST_SCORE, 0)), 0),
				KEY_STARS: clampi(int(record.get(KEY_STARS, 0)), 0, 3),
				KEY_BEST_CHAIN: maxi(int(record.get(KEY_BEST_CHAIN, 0)), 0),
			}
	var table: Variant = data.get(KEY_SURGE, [])
	if table is Array:
		for entry: Variant in table:
			if entry is Dictionary:
				_surge.append(_clean_surge_entry(entry))
	_sort_surge()


func save_scores() -> Error:
	return SaveSystem.store(slot, {KEY_LEVELS: _levels, KEY_SURGE: _surge})


## True once this level has been played to an ending at least once.
func has_record(level_id: String) -> bool:
	return _levels.has(level_id)


## Highest score ever taken from this level, or 0 when it has never been played.
func best_score(level_id: String) -> int:
	return maxi(int(_record(level_id).get(KEY_BEST_SCORE, 0)), 0)


## Most stars ever earned on this level, 0 to 3.
func stars(level_id: String) -> int:
	return clampi(int(_record(level_id).get(KEY_STARS, 0)), 0, 3)


## Longest chain ever set off on this level, in links.
func best_chain(level_id: String) -> int:
	return maxi(int(_record(level_id).get(KEY_BEST_CHAIN, 0)), 0)


## Files the result of a finished Journey round. Returns true when
## [param score] beat the stored best or [param earned_stars] beat the stored
## stars, which is what the panel uses to say "new best".
func record_level(level_id: String, score: int, earned_stars: int, chain: int) -> bool:
	# Read every stored figure before writing any of them: _record() hands back
	# the live dictionary for a level that already has one, so an interleaved
	# read would see this round's value instead of the record it is beating.
	var previous_score := best_score(level_id)
	var previous_stars := stars(level_id)
	var previous_chain := best_chain(level_id)
	var won := earned_stars > 0
	var improved := not has_record(level_id) or earned_stars > previous_stars
	improved = improved or (won and score > previous_score)
	_levels[level_id] = {
		# Only a won round's score is a result worth keeping: a lost one can
		# outscore a win by ignoring the objective.
		KEY_BEST_SCORE: maxi(score, previous_score) if won else previous_score,
		KEY_STARS: clampi(maxi(earned_stars, previous_stars), 0, 3),
		KEY_BEST_CHAIN: maxi(chain, previous_chain),
	}
	_write()
	return improved


## Stars earned across every level.
func total_stars() -> int:
	var total := 0
	for level_id: String in _levels:
		total += stars(level_id)
	return total


## Whether a 1-based Journey level may be played: the first always, the rest
## once the level before has at least one star. A level that has a star of its
## own is never shown locked, however the save came to be that way.
func is_unlocked(number: int) -> bool:
	if number <= 1:
		return true
	if number > LevelBuilder.level_count():
		return false
	if stars(LevelBuilder.level_id(number)) > 0:
		return true
	return stars(LevelBuilder.level_id(number - 1)) > 0


## The first level without a star, which is where Journey resumes. Once every
## level has one it is the last level.
func next_unbeaten() -> int:
	for number in range(1, LevelBuilder.level_count() + 1):
		if stars(LevelBuilder.level_id(number)) == 0:
			return number
	return LevelBuilder.level_count()


## Files a finished Surge run. Returns its place in the table counted from 1,
## or 0 when it did not make the table.
func record_surge(score: int, rows: int, chain: int, run_seed: int) -> int:
	var entry := {KEY_SCORE: score, KEY_ROWS: rows, KEY_CHAIN: chain, KEY_SEED: run_seed}
	_surge.append(entry)
	_sort_surge()
	var place := 0
	for i in _surge.size():
		if is_same(_surge[i], entry):
			place = i + 1
	_write()
	return place


## The Surge table, best first, as copies.
func surge_scores() -> Array[Dictionary]:
	var table: Array[Dictionary] = []
	for entry: Dictionary in _surge:
		table.append(entry.duplicate())
	return table


## The highest Surge score on record, or 0 when the mode has never been played.
func surge_best() -> int:
	return int(_surge[0][KEY_SCORE]) if not _surge.is_empty() else 0


## How many levels have been played to an ending.
func played_count() -> int:
	return _levels.size()


## Forgets everything, on disk and in memory.
func erase_scores() -> Error:
	_levels.clear()
	_surge.clear()
	return SaveSystem.erase(slot)


func _record(level_id: String) -> Dictionary:
	return _levels.get(level_id, {})


func _write() -> void:
	var err := save_scores()
	if err != OK:
		push_warning("ScoreStore: could not write slot '%s' (%s)" % [slot, error_string(err)])


func _clean_surge_entry(entry: Dictionary) -> Dictionary:
	return {
		KEY_SCORE: maxi(int(entry.get(KEY_SCORE, 0)), 0),
		KEY_ROWS: maxi(int(entry.get(KEY_ROWS, 0)), 0),
		KEY_CHAIN: maxi(int(entry.get(KEY_CHAIN, 0)), 0),
		KEY_SEED: int(entry.get(KEY_SEED, 0)),
	}


# Best score first; a tie goes to the run that survived more rows. Sorting is
# stable enough for a table this small, and the cut keeps only the top entries.
func _sort_surge() -> void:
	_surge.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			if int(a[KEY_SCORE]) != int(b[KEY_SCORE]):
				return int(a[KEY_SCORE]) > int(b[KEY_SCORE])
			return int(a[KEY_ROWS]) > int(b[KEY_ROWS])
	)
	if _surge.size() > SURGE_ENTRIES:
		_surge.resize(SURGE_ENTRIES)
