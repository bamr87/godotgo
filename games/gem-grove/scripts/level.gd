class_name Level
extends RefCounted
## Reads a map scene from either importer the same way: Tiled maps through
## YATI and LDtk projects through godot-ldtk-importer.
##
## Both follow one convention. A tile layer named [code]solid[/code] (any case)
## blocks movement, and the nodes under a layer named [code]entities[/code] are
## spawn points whose kind is the LDtk entity identifier, or the Tiled object
## name without its trailing number ([code]gem2[/code] is a gem).

## Map tile size in pixels.
const TILE := 16


## The kind of spawn [param node] marks, in lower case.
static func kind_of(node: Node) -> String:
	if "identifier" in node:
		return String(node.get("identifier")).to_lower()
	var name := String(node.name).to_lower()
	while name.length() > 0 and "0123456789".contains(name[name.length() - 1]):
		name = name.substr(0, name.length() - 1)
	return name


## Spawn positions in map pixels, keyed by kind.
static func spawns(map: Node) -> Dictionary:
	var out := {}
	for layer in _layers(map, "entities"):
		for child in layer.get_children():
			if child is Node2D:
				var kind := kind_of(child)
				if not out.has(kind):
					out[kind] = []
				out[kind].append(offset_in(map, child))
	return out


## One rectangle per solid tile, in map pixels.
static func solid_rects(map: Node) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for layer in _layers(map, "solid"):
		if layer is TileMapLayer:
			var origin := offset_in(map, layer)
			for cell: Vector2i in (layer as TileMapLayer).get_used_cells():
				out.append(Rect2(origin + Vector2(cell * TILE), Vector2(TILE, TILE)))
	return out


## [param node]'s position relative to [param map], summing the parents in
## between; works before the map is in the scene tree.
static func offset_in(map: Node, node: Node) -> Vector2:
	var total := Vector2.ZERO
	var n := node
	while n != null and n != map:
		if n is Node2D:
			total += (n as Node2D).position
		n = n.get_parent()
	return total


static func _layers(map: Node, wanted: String) -> Array[Node]:
	var out: Array[Node] = []
	for node in map.find_children("*", "", true, false):
		if String(node.name).to_lower() == wanted:
			out.append(node)
	return out
