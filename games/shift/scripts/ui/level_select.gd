class_name LevelSelect
extends CanvasLayer
## The campaign at a glance: one row per wing, a tile per level, the stars each
## has earned and a lock on what is not open yet.
##
## It builds itself from [Campaign] and a [ProgressStore] every time it opens,
## so it never shows stale stars. It has a cursor of its own, moved with
## [method move_cursor], so the same four actions that walk the mover walk the
## menu, on keyboard and pad alike; tiles also take a mouse click.
##
## The screen decides nothing. It reports a choice with [signal level_chosen]
## and leaves opening the level, or refusing to, to [Level].

## Emitted when an unlocked level is picked.
signal level_chosen(number: int)
## Emitted when the screen is closed without picking anything.
signal dismissed

const STAR_FULL := preload("res://assets/textures/star_full.png")
const STAR_EMPTY := preload("res://assets/textures/star_empty.png")
const LOCK := preload("res://assets/textures/lock.png")
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.62, 0.66, 0.8)
const GOLD := Color(1.0, 0.84, 0.36)
const TILE_SIZE := Vector2(178.0, 58.0)
const FIRST_TILE := Vector2(206.0, 78.0)
const TILE_STEP := Vector2(186.0, 68.0)

## The level the cursor is on, 1-based.
var cursor := 1
## Where the tick and the refusal sounds go. Optional.
var sounds: SoundBank

var _store: ProgressStore
var _root: Control
var _tiles: Array[Panel] = []
var _stars_label: Label
var _footer: Label


func _ready() -> void:
	visible = false


## Shows the screen for [param store]'s progress with the cursor on
## [param current].
func open(store: ProgressStore, current: int) -> void:
	_store = store
	cursor = Campaign.clamped(current)
	_rebuild()
	visible = true


## Hides the screen without a word. [Level] calls this after a choice; a
## player backing out goes through [method dismiss].
func close() -> void:
	visible = false


## Closes the screen because the player backed out of it.
func dismiss() -> void:
	if not visible:
		return
	visible = false
	dismissed.emit()


func is_open() -> bool:
	return visible


## Moves the cursor one tile. It stops at the edges; it does not wrap, because a
## cursor that jumps from the last wing to the first is one more thing to track.
func move_cursor(direction: Vector2i) -> void:
	if not visible:
		return
	@warning_ignore("integer_division")
	var row := (cursor - 1) / Campaign.LEVELS_PER_WING
	var column := (cursor - 1) % Campaign.LEVELS_PER_WING
	row = clampi(row + direction.y, 0, Campaign.WINGS.size() - 1)
	column = clampi(column + direction.x, 0, Campaign.LEVELS_PER_WING - 1)
	var moved_to := row * Campaign.LEVELS_PER_WING + column + 1
	if moved_to != cursor:
		cursor = moved_to
		_play(&"select")
		_refresh_cursor()


## Picks the level under the cursor. Returns false, and says so with a sound and
## a shake of the tile, when that level is still locked.
func choose() -> bool:
	if not visible:
		return false
	if is_locked(cursor):
		_play(&"deny")
		Fx.flash(_tiles[cursor - 1], Color(1.6, 0.7, 0.7), 0.25)
		return false
	_play(&"select")
	level_chosen.emit(cursor)
	return true


## True when the player may not open [param number] yet.
func is_locked(number: int) -> bool:
	return _store == null or not Campaign.is_unlocked(number, _store)


## Stars shown on a level's tile.
func tile_stars(number: int) -> int:
	return _store.stars(Campaign.level_id(number)) if _store != null else 0


## The header's count of stars earned out of stars there are.
func stars_text() -> String:
	return _stars_label.text if _stars_label != null else ""


## The line under the grid: the lesson of the wing the cursor is in.
func footer_text() -> String:
	return _footer.text if _footer != null else ""


func _rebuild() -> void:
	if _root != null:
		remove_child(_root)
		_root.queue_free()
	_tiles.clear()
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var back := ColorRect.new()
	# Fully opaque: at 97% the level behind showed through as faint ghost text,
	# which read as a rendering fault rather than as depth.
	back.color = Color(0.045, 0.05, 0.08, 1.0)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Stop, not ignore: a click on the menu must not also walk the mover.
	back.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(back)
	_label("SHIFT", 30, GOLD, Vector2(24.0, 14.0))
	_label("Choose a level", 16, DIM, Vector2(150.0, 28.0))
	_stars_label = _label("", 18, GOLD, Vector2(700.0, 24.0))
	_stars_label.size = Vector2(236.0, 24.0)
	_stars_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var earned := Campaign.total_stars(_store)
	_stars_label.text = "%d / %d stars" % [earned, Campaign.level_count() * Campaign.MAX_STARS]
	for wing in Campaign.WINGS.size():
		var top := FIRST_TILE.y + wing * TILE_STEP.y
		var title := _label(str(Campaign.WINGS[wing]["name"]), 16, TEXT, Vector2(24.0, top + 8.0))
		title.size = Vector2(176.0, 22.0)
		_label("Wing %d" % (wing + 1), 12, DIM, Vector2(24.0, top + 30.0))
		for column in Campaign.LEVELS_PER_WING:
			var number := wing * Campaign.LEVELS_PER_WING + column + 1
			_tiles.append(_build_tile(number, Vector2(FIRST_TILE.x + column * TILE_STEP.x, top)))
	_footer = _label("", 14, TEXT, Vector2(24.0, 494.0))
	_footer.size = Vector2(912.0, 20.0)
	var keys := "Move to choose     Enter / pad A: play     Esc / pad B: back"
	_label(keys, 12, DIM, Vector2(24.0, 516.0))
	_refresh_cursor()


func _build_tile(number: int, at: Vector2) -> Panel:
	var tile := Panel.new()
	tile.position = at
	tile.size = TILE_SIZE
	tile.mouse_filter = Control.MOUSE_FILTER_STOP
	tile.gui_input.connect(_on_tile_input.bind(number))
	tile.mouse_entered.connect(_on_tile_hovered.bind(number))
	_root.add_child(tile)
	var locked := is_locked(number)
	var colour := DIM if locked else TEXT
	var name_label := Label.new()
	name_label.text = "%d  %s" % [number, Campaign.title(number)]
	name_label.position = Vector2(10.0, 6.0)
	name_label.size = Vector2(TILE_SIZE.x - 16.0, 22.0)
	name_label.clip_text = true
	name_label.add_theme_font_size_override(&"font_size", 15)
	name_label.add_theme_color_override(&"font_color", colour)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(name_label)
	if locked:
		_icon(tile, LOCK, Vector2(10.0, 30.0), 20.0)
	else:
		var earned := tile_stars(number)
		for i in Campaign.MAX_STARS:
			var art := STAR_FULL if i < earned else STAR_EMPTY
			_icon(tile, art, Vector2(10.0 + i * 24.0, 30.0), 20.0)
	return tile


func _icon(parent: Control, texture: Texture2D, at: Vector2, side: float) -> void:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.position = at
	rect.size = Vector2(side, side)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rect)


func _label(text: String, font_size: int, color: Color, at: Vector2) -> Label:
	var label := Label.new()
	label.text = text
	label.position = at
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(label)
	return label


func _refresh_cursor() -> void:
	for i in _tiles.size():
		var number := i + 1
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(5)
		style.set_border_width_all(2)
		var locked := is_locked(number)
		style.bg_color = Color(0.09, 0.1, 0.15) if locked else Color(0.13, 0.15, 0.22)
		style.border_color = Color(0.2, 0.22, 0.32)
		if number == cursor:
			style.border_color = GOLD
			style.bg_color = style.bg_color.lightened(0.08)
		_tiles[i].add_theme_stylebox_override(&"panel", style)
	if _footer != null:
		var lesson := Campaign.wing_lesson(cursor)
		if is_locked(cursor):
			lesson = "Locked. Solve more of the levels before it to open this one."
		_footer.text = lesson


func _on_tile_hovered(number: int) -> void:
	if number != cursor:
		cursor = number
		_refresh_cursor()


func _on_tile_input(event: InputEvent, number: int) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	cursor = number
	_refresh_cursor()
	choose()


func _play(sound: StringName) -> void:
	if sounds != null and sounds.has(sound):
		sounds.play(sound)
