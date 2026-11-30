class_name RoomView
extends Node3D
## Draws the directory the hero stands in as a stone room: a door for every
## subdirectory, a pedestal for every file, a monster for every process.
##
## The room is rebuilt from the [code]Game[/code] session's filesystem, never
## the other way round. [RoomScene] decides [i]what[/i] can be seen - nothing on
## the floor until [code]ls[/code], dotfiles after [code]ls -a[/code], doors
## sealed until [code]cd[/code], PIDs after [code]ps[/code] - as plain data;
## this node only turns that data into meshes, lights and labels.
##
## Doors are detected by arithmetic rather than physics areas, so walking into
## one is testable headlessly and survives the room being redrawn under the
## hero's feet.

## Emitted when the hero walks into a door. [param state] is one of the DOOR_
## constants; the door back to the parent is named [code]..[/code].
signal door_touched(door_name: String, state: StringName)
## Emitted when the torches light (the room was listed for the first time).
signal lit

## The door states, as [RoomScene] names them.
const DOOR_OPEN := RoomScene.DOOR_OPEN
const DOOR_SEALED := RoomScene.DOOR_SEALED
const DOOR_LOCKED := RoomScene.DOOR_LOCKED

## Wall, floor and torch colours per manifest [code]theme[/code].
const THEMES := {
	"hall":
	{
		"wall": Color(0.66, 0.62, 0.56),
		"floor": Color(0.55, 0.52, 0.48),
		"torch": Color(1.0, 0.72, 0.38)
	},
	"cellar":
	{
		"wall": Color(0.44, 0.42, 0.38),
		"floor": Color(0.34, 0.31, 0.28),
		"torch": Color(1.0, 0.62, 0.3)
	},
	"armoury":
	{
		"wall": Color(0.56, 0.52, 0.54),
		"floor": Color(0.42, 0.4, 0.43),
		"torch": Color(1.0, 0.7, 0.42)
	},
	"library":
	{
		"wall": Color(0.6, 0.45, 0.31),
		"floor": Color(0.45, 0.32, 0.23),
		"torch": Color(1.0, 0.84, 0.56)
	},
	"crypt":
	{
		"wall": Color(0.37, 0.44, 0.49),
		"floor": Color(0.26, 0.31, 0.36),
		"torch": Color(0.45, 0.85, 1.0)
	},
	"camp":
	{
		"wall": Color(0.47, 0.52, 0.39),
		"floor": Color(0.38, 0.35, 0.25),
		"torch": Color(1.0, 0.8, 0.48)
	},
	"void":
	{
		"wall": Color(0.26, 0.23, 0.38),
		"floor": Color(0.17, 0.16, 0.26),
		"torch": Color(0.72, 0.62, 1.0)
	},
}
const DEFAULT_THEME := "hall"

const WALL_TEXTURE := preload("res://assets/textures/wall.png")
const FLOOR_TEXTURE := preload("res://assets/textures/floor.png")

## Energy of each torch once lit.
const TORCH_ENERGY := 2.6
## Seconds the torches take to catch.
const IGNITE_TIME := 0.5
## Door names are read from across the room, so they are drawn larger than
## the labels on pedestals.
const DOOR_LABEL_PIXEL_SIZE := 0.009
## Props are built at life size and shown larger, so they read from the door.
const PROP_SCALE := 1.35
## How far in front of a door the hero triggers it.
const DOOR_REACH := 1.0
## How near, and how nearly centred in view, something must be to be described.
const FOCUS_RANGE := 5.0
const FOCUS_ALIGNMENT := 0.9

## The directory being shown, as an absolute path.
var path := ""
## What the monsters hunt and the doors watch for: the player.
var hero: Node3D
## True while the world holds still because the player is typing.
var frozen := false:
	set(value):
		frozen = value
		for monster: Monster in _monsters.values():
			monster.frozen = value

var _contents: Node3D
var _monster_root: Node3D
var _torches: Array[OmniLight3D] = []
var _flames: Array[Node3D] = []
var _light_level := 0.0
var _is_lit := false
var _signature := ""
var _scene: Dictionary = {}
var _doors: Dictionary = {}
var _items: Dictionary = {}
var _monsters: Dictionary = {}
var _monster_texts: Dictionary = {}
var _inside_door := ""
var _time := 0.0


func _process(delta: float) -> void:
	_time += delta
	for index in _torches.size():
		var flicker := (
			0.9 + 0.07 * sin(_time * 7.0 + index * 1.7) + 0.04 * sin(_time * 13.0 + index)
		)
		_torches[index].light_energy = TORCH_ENERGY * _light_level * flicker
		_flames[index].visible = _light_level > 0.05


func _physics_process(_delta: float) -> void:
	if is_instance_valid(hero):
		check_doors(hero.global_position)


## Rebuilds the room for the directory at [param new_path].
func show_room(new_path: String) -> void:
	path = new_path
	for child in get_children():
		child.queue_free()
	_torches.clear()
	_flames.clear()
	_doors.clear()
	_items.clear()
	_monsters.clear()
	_monster_texts.clear()
	_scene = {}
	_signature = ""
	_inside_door = ""
	_contents = null
	var node := _node()
	if node == null:
		return
	var theme: Dictionary = THEMES.get(node.meta.get("theme", DEFAULT_THEME), THEMES[DEFAULT_THEME])
	_build_shell(theme)
	_build_torches(theme["torch"])
	_monster_root = Node3D.new()
	_monster_root.name = "Monsters"
	add_child(_monster_root)
	_is_lit = node.listed
	_light_level = 1.0 if _is_lit else 0.0
	refresh()


## Brings the room up to date with the filesystem after a command: lights the
## torches if the directory has now been listed, redraws doors and pedestals if
## anything about them changed, and adds or removes monsters.
func refresh() -> void:
	if _node() == null:
		return
	_scene = RoomScene.snapshot(Game.vfs, Game.procs, path, Game.shell.user)
	if _scene["lit"] and not _is_lit:
		_is_lit = true
		create_tween().tween_property(self, "_light_level", 1.0, IGNITE_TIME)
		lit.emit()
	var signature := var_to_str([_scene["doors"], _scene["items"]])
	if signature != _signature:
		_signature = signature
		_rebuild_contents()
	_sync_monsters()


## True once the room's torches are lit.
func is_lit() -> bool:
	return _is_lit


## Names of the doors that can be seen, [code]..[/code] included, in byte order.
func door_names() -> PackedStringArray:
	var names := PackedStringArray(_doors.keys())
	names.sort()
	return names


## One of the DOOR_ constants for the door called [param door_name], or an
## empty StringName when no such door is shown.
func door_state(door_name: String) -> StringName:
	return _doors[door_name]["state"] if _doors.has(door_name) else &""


## The [RoomLayout] slot of the door called [param door_name], or an empty
## Dictionary. Hidden doors have a slot even before they can be seen.
func door_slot(door_name: String) -> Dictionary:
	var node := _node()
	if door_name == "..":
		return RoomLayout.exit_slot()
	if node == null:
		return {}
	var dirs := RoomScene.dir_names(node)
	var index := dirs.find(door_name)
	if index < 0 or index >= RoomLayout.MAX_DOORS:
		return {}
	return RoomLayout.door_slot(index, dirs.size())


## Names of the files standing on pedestals, in the order they are placed.
func item_names() -> PackedStringArray:
	return PackedStringArray(_items.keys())


## PIDs of the monsters in the room, lowest first.
func monster_pids() -> Array[int]:
	var pids: Array[int] = []
	pids.assign(_monsters.keys())
	pids.sort()
	return pids


## The monster with this PID, or null.
func monster(pid: int) -> Monster:
	return _monsters.get(pid) as Monster


## Fires [signal door_touched] when [param point] (in world space) has just
## come within reach of a door. Called every physics frame with the hero's
## position.
func check_doors(point: Vector3) -> void:
	var touching := ""
	for door_name: String in _doors:
		var slot: Dictionary = _doors[door_name]["slot"]
		var inward: Vector3 = slot["inward"]
		var offset: Vector3 = to_local(point) - slot["position"]
		offset.y = 0.0
		var depth := offset.dot(inward)
		var across := (offset - inward * depth).length()
		if depth < DOOR_REACH and across < RoomLayout.DOOR_WIDTH * 0.5:
			touching = door_name
	if touching != _inside_door:
		_inside_door = touching
		if not touching.is_empty():
			door_touched.emit(touching, _doors[touching]["state"])


## A line about whatever the hero is looking at from [param origin] along
## [param forward]: what it is and which command deals with it. Empty when
## nothing is close and centred.
func describe_focus(origin: Vector3, forward: Vector3) -> String:
	var best := ""
	var best_alignment := FOCUS_ALIGNMENT
	for entry in _focus_points():
		var offset: Vector3 = entry["position"] - origin
		var alignment := offset.normalized().dot(forward)
		if offset.length() <= FOCUS_RANGE and alignment > best_alignment:
			best_alignment = alignment
			best = entry["text"]
	return best


## The directory being shown, or null before [method show_room] or between rounds.
func _node() -> VfsNode:
	return null if Game.vfs == null or path.is_empty() else Game.vfs.lookup(path)


func _rebuild_contents() -> void:
	if _contents != null:
		_contents.queue_free()
	_contents = Node3D.new()
	_contents.name = "Contents"
	add_child(_contents)
	_doors.clear()
	_items.clear()
	for door: Dictionary in _scene["doors"]:
		var slot := RoomLayout.exit_slot()
		if door["name"] != RoomScene.PARENT:
			slot = RoomLayout.door_slot(door["index"], door["count"])
		_add_door(door, slot)
	for item: Dictionary in _scene["items"]:
		_add_item(item, RoomLayout.item_slot(item["slot"]))


## Builds the door described by [param door], a [RoomScene] entry, at [param slot].
func _add_door(door: Dictionary, slot: Dictionary) -> void:
	var door_name: String = door["name"]
	var state: StringName = door["state"]
	var ghost: bool = door["hidden"]
	var frame := Node3D.new()
	frame.name = "Door_" + door_name.validate_node_name()
	_contents.add_child(frame)
	frame.position = slot["position"]
	frame.basis = Basis.looking_at(-slot["inward"])
	var width := RoomLayout.DOOR_WIDTH
	var height := RoomLayout.DOOR_HEIGHT
	var stone := Props.material(Props.STONE.darkened(0.25), 0.0, ghost)
	for side: float in [-1.0, 1.0]:
		var post := Vector3(side * (width * 0.5 + 0.15), height * 0.5, 0.15)
		Props.part(frame, Props.box(Vector3(0.3, height, 0.3)), stone, post)
	var lintel := Props.box(Vector3(width + 0.6, 0.36, 0.3))
	Props.part(frame, lintel, stone, Vector3(0, height + 0.18, 0.15))
	var panel := Props.material(Color(0.03, 0.04, 0.08), 0.0, ghost)
	match state:
		DOOR_SEALED:
			# A dull amber slab with a brighter seal set into it.
			panel = Props.material(Color(0.5, 0.3, 0.1), 0.35, ghost)
			var seal := Props.material(Color(1.0, 0.68, 0.22), 1.6, ghost)
			var band := Props.box(Vector3(width - 0.5, 0.12, 0.06))
			for level: float in [0.28, 0.5, 0.72]:
				Props.part(frame, band, seal, Vector3(0, height * level, 0.1))
			var stem := Props.box(Vector3(0.12, height - 0.5, 0.06))
			Props.part(frame, stem, seal, Vector3(0, height * 0.5, 0.1))
		DOOR_LOCKED:
			panel = Props.material(Props.IRON.darkened(0.3), 0.0, ghost)
			var iron := Props.material(Props.IRON, 0.0, ghost)
			for bar in 4:
				var x := lerpf(-width * 0.5 + 0.3, width * 0.5 - 0.3, bar / 3.0)
				var rod := Props.box(Vector3(0.1, height, 0.1))
				Props.part(frame, rod, iron, Vector3(x, height * 0.5, 0.16))
	var slab := Props.box(Vector3(width, height, 0.08))
	Props.part(frame, slab, panel, Vector3(0, height * 0.5, 0.05))
	if door["named"]:
		var shown := door_name if door_name == RoomScene.PARENT else door_name + "/"
		var color := Props.LABEL_HIDDEN if ghost else Props.LABEL_DIR
		var tag := Props.label(shown, color, height + 0.95)
		tag.pixel_size = DOOR_LABEL_PIXEL_SIZE
		tag.position.z = 0.35
		frame.add_child(tag)
	if door["named"] and state == DOOR_LOCKED:
		# What ls -l would say about it, cut into the bars.
		var mode := Label3D.new()
		mode.text = door["mode"]
		mode.modulate = Color(1.0, 0.42, 0.36)
		mode.font_size = 56
		mode.outline_size = 14
		mode.pixel_size = 0.0075
		mode.position = Vector3(0, height * 0.62, 0.24)
		frame.add_child(mode)
	_doors[door_name] = {"slot": slot, "state": state, "text": door["text"]}


## Builds the pedestal and prop for [param item], a [RoomScene] entry, at [param spot].
func _add_item(item: Dictionary, spot: Vector3) -> void:
	var item_name: String = item["name"]
	var ghost: bool = item["hidden"]
	var runnable: bool = item["runnable"]
	var body := StaticBody3D.new()
	body.name = "Item_" + item_name.validate_node_name()
	body.collision_layer = 1
	body.collision_mask = 0
	_contents.add_child(body)
	body.position = spot
	body.rotation.y = atan2(-spot.x, -spot.z) + PI
	var shape := CollisionShape3D.new()
	var column := CylinderShape3D.new()
	column.radius = 0.42
	column.height = Props.PEDESTAL_HEIGHT
	shape.shape = column
	shape.position.y = Props.PEDESTAL_HEIGHT * 0.5
	body.add_child(shape)
	body.add_child(Props.pedestal(ghost))
	var prop := Props.build(item["kind"], runnable, ghost)
	prop.position.y = Props.PEDESTAL_HEIGHT
	prop.scale = Vector3.ONE * PROP_SCALE
	body.add_child(prop)
	var color := Props.LABEL_FILE
	if ghost:
		color = Props.LABEL_HIDDEN
	elif runnable:
		color = Props.LABEL_PROGRAM
	body.add_child(Props.label(item["label"], color, Props.PEDESTAL_HEIGHT + 1.15))
	_items[item_name] = {"position": spot, "text": item["text"]}


func _sync_monsters() -> void:
	var alive := {}
	for entry: Dictionary in _scene["monsters"]:
		var pid: int = entry["pid"]
		alive[pid] = true
		if not _monsters.has(pid):
			var newcomer := Monster.new()
			newcomer.setup(Game.procs.find(pid))
			newcomer.position = RoomLayout.monster_slot(_monsters.size())
			_monster_root.add_child(newcomer)
			_monsters[pid] = newcomer
		var body: Monster = _monsters[pid]
		body.target = hero
		body.frozen = frozen
		body.set_spotted(entry["spotted"])
		_monster_texts[pid] = entry["text"]
	for pid: int in _monsters.keys():
		if not alive.has(pid):
			var gone: Monster = _monsters[pid]
			_monsters.erase(pid)
			_monster_texts.erase(pid)
			gone.die()


## Everything that can be described, with where it is and what to say about it.
func _focus_points() -> Array[Dictionary]:
	var points: Array[Dictionary] = []
	for door_name: String in _doors:
		var door: Dictionary = _doors[door_name]
		var slot: Dictionary = door["slot"]
		var centre: Vector3 = slot["position"] + Vector3(0, 1.7, 0)
		points.append({"position": to_global(centre), "text": door["text"]})
	for item_name: String in _items:
		var item: Dictionary = _items[item_name]
		var top: Vector3 = item["position"] + Vector3(0, Props.PEDESTAL_HEIGHT + 0.2, 0)
		points.append({"position": to_global(top), "text": item["text"]})
	for pid: int in _monsters:
		var body: Monster = _monsters[pid]
		var chest := body.global_position + Vector3(0, 0.5, 0)
		points.append({"position": chest, "text": _monster_texts[pid]})
	return points


func _build_shell(theme: Dictionary) -> void:
	var width := RoomLayout.WIDTH
	var depth := RoomLayout.DEPTH
	var height := RoomLayout.HEIGHT
	var wall := _stone(WALL_TEXTURE, theme["wall"])
	var ground := _stone(FLOOR_TEXTURE, theme["floor"])
	var roof := _stone(FLOOR_TEXTURE, Color(theme["wall"]).darkened(0.45))
	_slab("Floor", Vector3(width + 1, 0.5, depth + 1), Vector3(0, -0.25, 0), ground)
	_slab("Ceiling", Vector3(width + 1, 0.5, depth + 1), Vector3(0, height + 0.25, 0), roof)
	_slab(
		"WallNorth",
		Vector3(width + 1, height, 0.5),
		Vector3(0, height * 0.5, -depth * 0.5 - 0.25),
		wall
	)
	_slab(
		"WallSouth",
		Vector3(width + 1, height, 0.5),
		Vector3(0, height * 0.5, depth * 0.5 + 0.25),
		wall
	)
	_slab(
		"WallEast",
		Vector3(0.5, height, depth + 1),
		Vector3(width * 0.5 + 0.25, height * 0.5, 0),
		wall
	)
	_slab(
		"WallWest",
		Vector3(0.5, height, depth + 1),
		Vector3(-width * 0.5 - 0.25, height * 0.5, 0),
		wall
	)


## A solid box on the world layer.
func _slab(slab_name: String, size: Vector3, centre: Vector3, surface: Material) -> void:
	var body := StaticBody3D.new()
	body.name = slab_name
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = centre
	var shape := CollisionShape3D.new()
	var extent := BoxShape3D.new()
	extent.size = size
	shape.shape = extent
	body.add_child(shape)
	Props.part(body, Props.box(size), surface)
	add_child(body)


## A tiling stone material, mapped in world space so every wall lines up.
func _stone(texture: Texture2D, tint: Color) -> StandardMaterial3D:
	var surface := StandardMaterial3D.new()
	surface.albedo_texture = texture
	surface.albedo_color = tint
	surface.roughness = 0.95
	surface.uv1_triplanar = true
	surface.uv1_world_triplanar = true
	surface.uv1_scale = Vector3(0.5, 0.5, 0.5)
	surface.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	return surface


## A sconce in each corner. They burn only once the room has been listed.
func _build_torches(color: Color) -> void:
	var inset := 0.45
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var spot := Vector3(
			corner.x * (RoomLayout.WIDTH * 0.5 - inset),
			2.7,
			corner.y * (RoomLayout.DEPTH * 0.5 - inset)
		)
		var sconce := Node3D.new()
		sconce.name = "Torch%d" % _torches.size()
		sconce.position = spot
		add_child(sconce)
		Props.part(
			sconce, Props.cylinder(0.05, 0.6), Props.material(Props.WOOD), Vector3(0, -0.3, 0)
		)
		var flame := Props.part(sconce, Props.sphere(0.13), Props.material(color, 4.0))
		var light := OmniLight3D.new()
		light.light_color = color
		light.light_energy = 0.0
		light.omni_range = 12.0
		light.omni_attenuation = 1.2
		light.position = Vector3(-corner.x * 0.3, 0.1, -corner.y * 0.3)
		sconce.add_child(light)
		_torches.append(light)
		_flames.append(flame)
	# And an iron ring of candles overhead, so the middle of the floor is lit too.
	var ring := Node3D.new()
	ring.name = "Chandelier"
	ring.position = Vector3(0, RoomLayout.HEIGHT - 0.9, 0)
	add_child(ring)
	var hoop := TorusMesh.new()
	hoop.inner_radius = 0.62
	hoop.outer_radius = 0.7
	Props.part(ring, hoop, Props.material(Props.IRON))
	Props.part(ring, Props.cylinder(0.02, 0.9), Props.material(Props.IRON), Vector3(0, 0.45, 0))
	var candles := Node3D.new()
	ring.add_child(candles)
	for candle in 6:
		var angle := TAU * candle / 6.0
		var wick := Vector3(0.66 * cos(angle), 0.1, 0.66 * sin(angle))
		Props.part(candles, Props.sphere(0.06), Props.material(color, 4.0), wick)
	var glow := OmniLight3D.new()
	glow.light_color = color
	glow.light_energy = 0.0
	glow.omni_range = 11.0
	glow.omni_attenuation = 1.0
	glow.position = Vector3(0, -0.4, 0)
	ring.add_child(glow)
	_torches.append(glow)
	_flames.append(candles)
