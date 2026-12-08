class_name BoardView
extends Node2D
## Draws a [Puzzle] as a grid of [Sprite2D]s and animates what a move did. No
## physics bodies, no tilemap, no collision: the board's truth is the puzzle
## object, and this node only ever reads it.
##
## Every animation starts by putting the sprites where the puzzle says things
## are [i]now[/i] and then replaying the one move from its report. Nothing is
## carried over from frame to frame, so the picture cannot drift from the
## rules however quickly moves arrive, and an undo is simply a redraw.
##
## The walls, floor and targets are built once per level. Plates, gates and
## pits change with the position and are refreshed when a move lands.

## Emitted when a move's animation has finished and the board is still again.
signal settled

## Pixels in one generated tile. The board is drawn at a whole multiple of it.
const TILE := 16
const FLOOR_TEXTURE := preload("res://assets/textures/floor.png")
const WALL_TEXTURE := preload("res://assets/textures/wall.png")
const WALL_FRONT_TEXTURE := preload("res://assets/textures/wall_front.png")
const ICE_TEXTURE := preload("res://assets/textures/ice.png")
const PIT_TEXTURE := preload("res://assets/textures/pit.png")
const CRATES_TEXTURE := preload("res://assets/textures/crates.png")
const TARGETS_TEXTURE := preload("res://assets/textures/targets.png")
const HOME_TEXTURE := preload("res://assets/textures/home.png")
const PLATES_TEXTURE := preload("res://assets/textures/plates.png")
const GATES_TEXTURE := preload("res://assets/textures/gates.png")
const ONE_WAY_TEXTURE := preload("res://assets/textures/one_way.png")
const PADS_TEXTURE := preload("res://assets/textures/pads.png")
const MOVER_TEXTURE := preload("res://assets/textures/mover.png")
const HINT_TEXTURE := preload("res://assets/textures/hint.png")
## The mover sheet's frames: facing down, up, left, right.
const MOVER_FRAMES: Dictionary[Vector2i, int] = {
	Puzzle.DOWN: 0,
	Puzzle.UP: 1,
	Puzzle.LEFT: 2,
	Puzzle.RIGHT: 3,
}
const HOME_COLOR := Color(1.0, 0.86, 0.36)
const DUST_COLOR := Color(0.72, 0.62, 0.5)
const WARP_COLOR := Color(0.6, 0.95, 1.0)

## Pixel size of one cell. Keep it a multiple of [constant TILE] so the pixel
## art stays square.
@export_range(16, 96, 16) var cell_size := 48
## Seconds a one-cell step takes.
@export_range(0.0, 0.5, 0.005) var step_time := 0.085
## Extra seconds for each further cell of a slide.
@export_range(0.0, 0.2, 0.005) var slide_time := 0.035

## Where sound goes. Optional: a view with no bank is simply silent, which is
## what a test that only cares about sprites wants.
var sounds: SoundBank
## The board's own shake, added to [member rest_position] every frame.
var shake := Shake.new(3)
## Where the board sits when it is not shaking. Set this, not [member position].
var rest_position := Vector2.ZERO

var _puzzle: Puzzle
var _scenery: Node2D
var _fixtures: Node2D
var _actors: Node2D
var _effects: Node2D
var _mover: Sprite2D
var _falling: Sprite2D
var _hint: Sprite2D
var _crate_sprites: Array[Sprite2D] = []
var _crate_at: Dictionary[Vector2i, Sprite2D] = {}
var _fixture_at: Dictionary[Vector2i, Sprite2D] = {}
var _target_at: Dictionary[Vector2i, Sprite2D] = {}
var _pads: Array[Sprite2D] = []
var _gate_open: Dictionary[int, bool] = {}
var _tween: Tween
var _busy := false
var _facing := Puzzle.DOWN
var _hint_direction := Vector2i.ZERO
var _time := 0.0


func _process(delta: float) -> void:
	_time += delta
	shake.update(delta)
	position = rest_position + shake.offset()
	var pulse := 0.5 + 0.5 * sin(_time * 3.0)
	for cell: Vector2i in _target_at:
		var waiting := _puzzle != null and not _puzzle.is_target_satisfied(cell)
		_target_at[cell].modulate.a = lerpf(0.78, 1.0, pulse) if waiting else 0.5
	for pad in _pads:
		pad.scale = Vector2.ONE * _sprite_scale() * lerpf(0.9, 1.0, pulse)
	if _hint != null and _hint.visible:
		var nudge := Vector2(_hint_direction) * (0.72 + 0.1 * pulse) * float(cell_size)
		_hint.position = _mover.position + nudge


## Draws [param puzzle], building the scenery for it. Call once per level;
## after that [method play_move] and [method sync] keep the picture current.
func show_puzzle(puzzle: Puzzle) -> void:
	_puzzle = puzzle
	_ensure_layers()
	_build_scenery()
	clear_hint()
	sync()


## Redraws everything that moves from the puzzle as it stands, with no
## animation. This is what follows an undo, a redo and a restart.
func sync() -> void:
	if _puzzle == null:
		return
	_stop_animation()
	_place_actors()
	_refresh_fixtures(false)


## Animates the move [param report] describes (see
## [member Puzzle.last_report]). The puzzle has already made the move; this
## catches the picture up. A move that arrives while another is still playing
## cuts it short.
func play_move(report: Dictionary) -> void:
	if _puzzle == null or report.is_empty():
		return
	_stop_animation()
	_place_actors()
	_facing = report["direction"]
	_mover.frame = MOVER_FRAMES[_facing]
	var pushed: bool = report["pushed"]
	_busy = true
	_tween = create_tween()
	_tween.set_parallel(true)
	var longest := _animate_mover(report)
	if pushed:
		longest = maxf(longest, _animate_crate(report))
	_play(&"push" if pushed else &"step", 0.06)
	if longest > step_time * 1.5:
		_play(&"slide", 0.05)
	_tween.chain().tween_callback(_on_move_finished.bind(report))


## Nudges the mover towards a move that was refused, so a blocked key press
## reads as "no" and not as a dropped input.
func bump(direction: Vector2i) -> void:
	if _puzzle == null or _mover == null:
		return
	_play(&"bump", 0.05)
	# Mid-move the sound is the whole answer: a nudge would fight the tween
	# that is still carrying the mover.
	if _busy:
		return
	_facing = direction
	_mover.frame = MOVER_FRAMES.get(direction, _mover.frame)
	var home := cell_center(_puzzle.player)
	_mover.position = home
	var nudge := create_tween()
	nudge.tween_property(_mover, ^"position", home + Vector2(direction) * 5.0, 0.04)
	nudge.tween_property(_mover, ^"position", home, 0.06)


## True while a move is still being animated.
func is_busy() -> bool:
	return _busy


## Jumps a running animation to its end.
func finish() -> void:
	if _busy:
		sync()


## Points an arrow from the mover in [param direction]: the hint.
func show_hint(direction: Vector2i) -> void:
	if _hint == null or not Puzzle.DIRECTIONS.has(direction):
		return
	_hint_direction = direction
	_hint.rotation = Vector2(direction).angle()
	_hint.visible = true


func clear_hint() -> void:
	_hint_direction = Vector2i.ZERO
	if _hint != null:
		_hint.visible = false


## The direction the hint arrow is pointing, or zero when none is showing.
func hint_direction() -> Vector2i:
	return _hint_direction


## The solved board's moment: a burst on every target and one firm shake.
func celebrate() -> void:
	if _puzzle == null:
		return
	for cell in _puzzle.targets():
		Fx.burst(_effects, cell_center(cell), HOME_COLOR, 14, 170.0, 0.6, 4.0)
	shake.add(0.4)


## Top-left corner of a cell, in this node's own space.
func cell_to_local(cell: Vector2i) -> Vector2:
	return Vector2(cell) * float(cell_size)


## Centre of a cell, in this node's own space. Sprites are placed by this.
func cell_center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * float(cell_size)


## The cell under a point given in this node's own space.
func local_to_cell(point: Vector2) -> Vector2i:
	return Vector2i((point / float(cell_size)).floor())


## The drawn board's pixel size, for whoever is centring it.
func board_size() -> Vector2:
	if _puzzle == null:
		return Vector2.ZERO
	return Vector2(_puzzle.size) * float(cell_size)


## Sprites making up the scenery. Tests use it to prove a new level replaces
## the old one's instead of piling on top.
func scenery_count() -> int:
	return _scenery.get_child_count() if _scenery != null else 0


## The cell the mover sprite is drawn in.
func mover_cell() -> Vector2i:
	if _mover == null:
		return Puzzle.NO_CELL
	return local_to_cell(_mover.position)


## Which way the mover sprite is facing.
func facing() -> Vector2i:
	return _facing


## The cells crate sprites are drawn in, in reading order.
func crate_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for sprite in _crate_sprites:
		if sprite.visible:
			cells.append(local_to_cell(sprite.position))
	cells.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x)
	)
	return cells


## The colour of the crate sprite drawn at [param cell] (0 plain), or -1 when
## no crate is drawn there.
func crate_colour_shown(cell: Vector2i) -> int:
	if not _crate_at.has(cell):
		return -1
	return _crate_at[cell].frame


## True when the crate drawn at [param cell] is wearing its "home" corners.
func shows_home(cell: Vector2i) -> bool:
	if not _crate_at.has(cell):
		return false
	return (_crate_at[cell].get_child(0) as Sprite2D).visible


## The frame shown by the plate, gate or pit at [param cell], or -1 when that
## cell has none. Odd frames are the changed state: pressed, open, filled.
func fixture_frame(cell: Vector2i) -> int:
	if not _fixture_at.has(cell):
		return -1
	return _fixture_at[cell].frame


func _sprite_scale() -> float:
	return float(cell_size) / float(TILE)


func _ensure_layers() -> void:
	if _scenery != null:
		return
	_scenery = _add_layer("Scenery")
	_fixtures = _add_layer("Fixtures")
	_actors = _add_layer("Actors")
	_effects = _add_layer("Effects")
	_falling = _make_sprite(_actors, CRATES_TEXTURE, Vector2i.ZERO, 4)
	_falling.visible = false
	_mover = _make_sprite(_actors, MOVER_TEXTURE, Vector2i.ZERO, 4)
	_mover.z_index = 1
	_hint = _make_sprite(_effects, HINT_TEXTURE, Vector2i.ZERO)
	_hint.visible = false


func _add_layer(layer_name: String) -> Node2D:
	var layer := Node2D.new()
	layer.name = layer_name
	add_child(layer)
	return layer


func _make_sprite(parent: Node, texture: Texture2D, cell: Vector2i, frames: int = 1) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.hframes = frames
	sprite.scale = Vector2.ONE * _sprite_scale()
	sprite.position = cell_center(cell)
	parent.add_child(sprite)
	return sprite


func _clear_layer(layer: Node) -> void:
	for child in layer.get_children():
		layer.remove_child(child)
		child.queue_free()


func _build_scenery() -> void:
	_clear_layer(_scenery)
	_clear_layer(_fixtures)
	_fixture_at.clear()
	_target_at.clear()
	_pads.clear()
	_gate_open.clear()
	for y in _puzzle.size.y:
		for x in _puzzle.size.x:
			_build_cell(Vector2i(x, y))


func _build_cell(cell: Vector2i) -> void:
	var kind := _puzzle.kind_at(cell)
	var arg := _puzzle.arg_at(cell)
	if kind == Puzzle.Kind.WALL:
		# A wall deep inside the rock is not drawn at all, so an irregular room
		# padded out to a rectangle shows its own outline.
		if _touches_open_cell(cell):
			var open_below := not _puzzle.is_wall(cell + Puzzle.DOWN)
			_make_sprite(_scenery, WALL_FRONT_TEXTURE if open_below else WALL_TEXTURE, cell)
		return
	_make_sprite(_scenery, ICE_TEXTURE if kind == Puzzle.Kind.ICE else FLOOR_TEXTURE, cell)
	match kind:
		Puzzle.Kind.TARGET:
			var mark := _make_sprite(_fixtures, TARGETS_TEXTURE, cell, 4)
			mark.frame = arg
			_target_at[cell] = mark
		Puzzle.Kind.PIT:
			_fixture_at[cell] = _make_sprite(_fixtures, PIT_TEXTURE, cell, 2)
		Puzzle.Kind.PLATE:
			_fixture_at[cell] = _make_sprite(_fixtures, PLATES_TEXTURE, cell, 6)
		Puzzle.Kind.GATE:
			_fixture_at[cell] = _make_sprite(_fixtures, GATES_TEXTURE, cell, 6)
		Puzzle.Kind.ONE_WAY:
			var arrow := _make_sprite(_fixtures, ONE_WAY_TEXTURE, cell)
			# The art points up; turn it to the tile's own direction.
			arrow.rotation = Vector2(Puzzle.DIRECTIONS[arg]).angle() + PI * 0.5
		Puzzle.Kind.TELEPORTER:
			var pad := _make_sprite(_fixtures, PADS_TEXTURE, cell, 3)
			pad.frame = arg - 1
			_pads.append(pad)


func _touches_open_cell(cell: Vector2i) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if not _puzzle.is_wall(cell + Vector2i(dx, dy)):
				return true
	return false


# Puts the mover and one sprite per crate where the puzzle has them, reusing
# sprites from the last position.
func _place_actors() -> void:
	var cells := _puzzle.crates()
	while _crate_sprites.size() < cells.size():
		var sprite := _make_sprite(_actors, CRATES_TEXTURE, Vector2i.ZERO, 4)
		var home := Sprite2D.new()
		home.texture = HOME_TEXTURE
		sprite.add_child(home)
		_crate_sprites.append(sprite)
	_crate_at.clear()
	for i in _crate_sprites.size():
		var sprite := _crate_sprites[i]
		sprite.visible = i < cells.size()
		if not sprite.visible:
			continue
		var cell := cells[i]
		sprite.position = cell_center(cell)
		sprite.scale = Vector2.ONE * _sprite_scale()
		sprite.modulate = Color.WHITE
		sprite.frame = _puzzle.crate_colour(cell)
		_crate_at[cell] = sprite
	_falling.visible = false
	_mover.position = cell_center(_puzzle.player)
	_mover.modulate = Color.WHITE
	_mover.frame = MOVER_FRAMES[_facing]


# Brings plates, gates, pits and the "home" corners up to date. With
# `announce`, a gate that changed says so.
func _refresh_fixtures(announce: bool) -> void:
	var gate_moved := false
	for cell: Vector2i in _fixture_at:
		var sprite := _fixture_at[cell]
		var colour := _puzzle.arg_at(cell)
		match _puzzle.kind_at(cell):
			Puzzle.Kind.PIT:
				sprite.frame = 1 if _puzzle.is_filled_pit(cell) else 0
			Puzzle.Kind.PLATE:
				sprite.frame = (colour - 1) * 2 + (1 if _puzzle.is_plate_pressed(cell) else 0)
			Puzzle.Kind.GATE:
				var open := _puzzle.is_gate_open(colour)
				sprite.frame = (colour - 1) * 2 + (1 if open else 0)
				if _gate_open.has(colour) and _gate_open[colour] != open:
					gate_moved = true
				_gate_open[colour] = open
	for cell: Vector2i in _crate_at:
		var home := _crate_at[cell].get_child(0) as Sprite2D
		home.visible = _puzzle.is_target_satisfied(cell)
	if gate_moved and announce:
		_play(&"gate")


func _animate_mover(report: Dictionary) -> float:
	var from: Vector2i = report["mover_from"]
	var to: Vector2i = report["mover_to"]
	var warp: Vector2i = report["mover_warp"]
	_mover.position = cell_center(from)
	var stop := to if warp == Puzzle.NO_CELL else warp
	var seconds := _travel_time(from, stop)
	_tween.tween_property(_mover, ^"position", cell_center(stop), seconds)
	if warp != Puzzle.NO_CELL:
		_tween.tween_callback(_warp.bind(_mover, to)).set_delay(seconds)
	return seconds


func _animate_crate(report: Dictionary) -> float:
	var from: Vector2i = report["crate_from"]
	var to: Vector2i = report["crate_to"]
	var warp: Vector2i = report["crate_warp"]
	var fell: bool = report["crate_fell"]
	var sprite: Sprite2D = _falling if fell else _crate_at.get(to)
	if sprite == null:
		return 0.0
	if fell:
		sprite.visible = true
		sprite.frame = report["crate_colour"]
		sprite.scale = Vector2.ONE * _sprite_scale()
		sprite.modulate = Color.WHITE
	else:
		# The corners come back, if they are earned, when the crate lands.
		(sprite.get_child(0) as Sprite2D).visible = false
	sprite.position = cell_center(from)
	var stop := to if warp == Puzzle.NO_CELL else warp
	var seconds := _travel_time(from, stop)
	_tween.tween_property(sprite, ^"position", cell_center(stop), seconds)
	if warp != Puzzle.NO_CELL:
		_tween.tween_callback(_warp.bind(sprite, to)).set_delay(seconds)
	if fell:
		var sink := _tween.tween_property(
			sprite, ^"scale", Vector2.ONE * _sprite_scale() * 0.5, 0.12
		)
		sink.set_delay(seconds)
		_tween.tween_property(sprite, ^"modulate:a", 0.0, 0.12).set_delay(seconds)
		return seconds + 0.12
	return seconds


func _travel_time(from: Vector2i, to: Vector2i) -> float:
	var cells := absi(to.x - from.x) + absi(to.y - from.y)
	return step_time + slide_time * maxf(float(cells - 1), 0.0)


func _warp(sprite: Sprite2D, to: Vector2i) -> void:
	Fx.burst(_effects, sprite.position, WARP_COLOR, 8, 110.0, 0.3, 3.0)
	sprite.position = cell_center(to)
	Fx.burst(_effects, sprite.position, WARP_COLOR, 8, 110.0, 0.3, 3.0)
	Fx.flash(sprite, Color(1.6, 2.4, 2.6), 0.2)
	_play(&"warp")


func _on_move_finished(report: Dictionary) -> void:
	_busy = false
	_tween = null
	_falling.visible = false
	_refresh_fixtures(true)
	if report["pushed"]:
		var to: Vector2i = report["crate_to"]
		if report["crate_fell"]:
			Fx.burst(_effects, cell_center(to), DUST_COLOR, 12, 120.0, 0.4, 4.0)
			shake.add(0.3)
			_play(&"fall")
		elif report["crate_home"] and _crate_at.has(to):
			Fx.punch(_crate_at[to], 1.22, 0.2)
			Fx.burst(_effects, cell_center(to), HOME_COLOR, 10, 130.0, 0.45, 3.0)
			_play(&"home")
	settled.emit()


func _stop_animation() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	_busy = false


func _play(sound: StringName, pitch_variation: float = 0.0) -> void:
	if sounds != null and sounds.has(sound):
		sounds.play(sound, pitch_variation)
