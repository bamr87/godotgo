class_name ProgressStore
extends RefCounted
## Best results per sector, kept in one [SaveSystem] slot.
##
## A sector's record is the most time ever left on its clock at the gate and
## the best medal earned. A better run replaces a worse one and a worse one
## changes nothing. A sector is unlocked when the one before it has been
## finished, and the first is always open.
##
## The slot name is a static so the test suite can point every store at a slot
## of its own and never touch a player's real progress.

## The player's slot.
const DEFAULT_SLOT := "orb_run_progress"

## Slot every new store reads and writes. Tests change it and put it back.
static var slot_name := DEFAULT_SLOT

var _records: Dictionary = {}


func _init() -> void:
	reload()


## Reads the slot again, discarding what is in memory.
func reload() -> void:
	_records = {}
	var data := SaveSystem.fetch(slot_name, {})
	var sectors: Variant = data.get("sectors", {})
	if sectors is Dictionary:
		for key: Variant in (sectors as Dictionary).keys():
			var entry: Variant = (sectors as Dictionary)[key]
			if entry is Dictionary:
				_records[str(key)] = {
					"best_time_left": float((entry as Dictionary).get("best_time_left", 0.0)),
					"medal": int((entry as Dictionary).get("medal", Game.Medal.NONE)),
				}


## Records a finished run of [param sector]. Returns true when it beat the
## stored record (more time left), which is when the slot is rewritten.
func record(sector: int, time_left: float, medal: int) -> bool:
	var key := str(sector)
	var improved := not _records.has(key) or time_left > best_time_left(sector)
	if not improved:
		return false
	_records[key] = {
		"best_time_left": time_left,
		"medal": maxi(medal, medal_for(sector)),
	}
	SaveSystem.store(slot_name, {"sectors": _records})
	return true


## True once [param sector] has been finished at least once.
func is_complete(sector: int) -> bool:
	return _records.has(str(sector))


## Most time ever left at the gate of [param sector]; 0.0 when never finished.
func best_time_left(sector: int) -> float:
	if not is_complete(sector):
		return 0.0
	return float(_records[str(sector)]["best_time_left"])


## Best [enum Game.Medal] earned on [param sector].
func medal_for(sector: int) -> int:
	if not is_complete(sector):
		return Game.Medal.NONE
	return int(_records[str(sector)]["medal"])


## True when [param sector] may be played: the first, or one whose predecessor
## is finished.
func is_unlocked(sector: int) -> bool:
	return sector <= 0 or is_complete(sector - 1)


## The first sector not yet finished, out of [param count]. When all are done
## it is the first again.
func next_unbeaten(count: int) -> int:
	for sector in count:
		if not is_complete(sector):
			return sector
	return 0


## How many of the first [param count] sectors have been finished.
func completed(count: int) -> int:
	var total := 0
	for sector in count:
		if is_complete(sector):
			total += 1
	return total


## Deletes every record and the slot with them.
func clear() -> void:
	_records = {}
	SaveSystem.erase(slot_name)
