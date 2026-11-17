class_name LevelData
extends RefCounted
## One level as authored: a few header lines, then the ASCII map.
##
## A level file looks like this:
## [codeblock]
## :name First Steps
## :theme meadow
## :gold 25
## :silver 40
## :hint Hold jump to go higher.
##
## ..........F.
## ..@....###..
## ########....
## [/codeblock]
##
## Header lines start with a colon, which no map symbol uses, so the two cannot
## be confused. Everything else is the map and goes to [TextGrid] unchanged.
## Keeping the description beside the map means a level is one diffable file.

const HEADER_PREFIX := ":"

## Identifier used by [LevelCatalog] and as the key in saved records.
var id := ""
## Display name.
var name := "Untitled"
## Which palette from [LevelThemes] dresses the level.
var theme := "meadow"
## Seconds at or under which the level earns gold.
var gold := 30.0
## Seconds at or under which the level earns silver.
var silver := 60.0
## One line shown when the level starts.
var hint := ""
## The parsed map.
var grid := TextGrid.new()


## Parses a level from text. Unknown header keys are ignored, and a file with
## no header at all is simply a map with default settings.
static func parse(text: String, level_id: String = "") -> LevelData:
	var data := LevelData.new()
	data.id = level_id
	var map_lines: PackedStringArray = []
	for line in text.split("\n"):
		if not line.begins_with(HEADER_PREFIX):
			map_lines.append(line)
			continue
		var entry := line.substr(HEADER_PREFIX.length()).strip_edges()
		var key := entry.get_slice(" ", 0)
		var value := entry.substr(key.length()).strip_edges()
		match key:
			"name":
				data.name = value
			"theme":
				data.theme = value
			"gold":
				data.gold = value.to_float()
			"silver":
				data.silver = value.to_float()
			"hint":
				data.hint = value
	data.grid = TextGrid.parse("\n".join(map_lines))
	return data


## Reads a level file. Returns a level with an empty map when it cannot be read.
static func from_file(path: String, level_id: String = "") -> LevelData:
	if not FileAccess.file_exists(path):
		push_warning("LevelData: no such file %s" % path)
		return parse("", level_id)
	return parse(FileAccess.get_file_as_string(path), level_id)


## How many cells hold [param symbol].
func count(symbol: String) -> int:
	return grid.count(symbol)
