class_name SectorCatalog
extends RefCounted
## The shipped sectors, in the order they unlock.
##
## Adding a sector is adding its file to [constant PATHS]; the test suite then
## holds it to the same standard as the others, including a full
## [SectorValidator] pass.

## Sector files in play order.
const PATHS: PackedStringArray = [
	"res://sectors/sector_1.txt",
	"res://sectors/sector_2.txt",
	"res://sectors/sector_3.txt",
	"res://sectors/sector_4.txt",
	"res://sectors/sector_5.txt",
]


## How many sectors ship.
static func count() -> int:
	return PATHS.size()


## The file for [param index], clamped into range.
static func path_for(index: int) -> String:
	return PATHS[clampi(index, 0, PATHS.size() - 1)]


## Parses sector [param index].
static func load_def(index: int) -> SectorDef:
	return SectorDef.from_file(path_for(index))


## The display name of every sector, in order, for the sector list.
static func names() -> PackedStringArray:
	var result := PackedStringArray()
	for index in count():
		result.append(load_def(index).name)
	return result
