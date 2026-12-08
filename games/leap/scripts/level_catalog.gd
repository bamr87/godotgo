class_name LevelCatalog
extends RefCounted
## The shipped levels, in the order they unlock.
##
## Adding a level is adding its file under [code]levels/[/code] and its
## identifier here. The test suite then holds it to the same standard as the
## rest: it must parse, use only known symbols and be proven finishable by
## [LevelValidator].

## Level identifiers. Each is the stem of a file in [constant DIRECTORY].
const IDS: Array[String] = ["level_1", "level_2", "level_3", "level_4", "level_5", "level_6"]
const DIRECTORY := "res://levels"


## How many levels ship.
static func size() -> int:
	return IDS.size()


## Path of the file for level [param id].
static func path_for(id: String) -> String:
	return "%s/%s.txt" % [DIRECTORY, id]


## Identifier of the level at [param index], clamped into range.
static func id_at(index: int) -> String:
	return IDS[clampi(index, 0, IDS.size() - 1)]


## Loads the level with identifier [param id].
static func load_level(id: String) -> LevelData:
	return LevelData.from_file(path_for(id), id)


## Loads the level at [param index], clamped into range.
static func load_index(index: int) -> LevelData:
	return load_level(id_at(index))
