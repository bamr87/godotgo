class_name HUD
extends CanvasLayer
## Leap's heads-up display: hearts, coins, big gems, keys, the clock with the
## medal it is currently worth, the level's name and a hint line.
##
## Pure presentation, driven by the [code]Game[/code] session's signals. The
## clock is the one thing polled, because it counts up and the framework only
## announces a countdown; it rebuilds its text when the tenths digit changes
## and not before. The formatters are static so a test can assert what the
## player reads without building a CanvasLayer.

const HEART := preload("res://assets/textures/heart.png")
const HEART_EMPTY := preload("res://assets/textures/heart_empty.png")
const GEM := preload("res://assets/textures/gem.png")
const GEM_EMPTY := preload("res://assets/textures/gem_empty.png")
const COIN := preload("res://assets/textures/coin.png")
const KEY := preload("res://assets/textures/key.png")
const MEDALS := preload("res://assets/textures/medals.png")
const ICON_SIZE := Vector2(26.0, 26.0)
const SHADOW := Color(0.0, 0.0, 0.0, 0.7)
## Seconds the level's hint stays up before it fades.
const HINT_TIME := 6.0

var _hearts_row: HBoxContainer
var _gems_row: HBoxContainer
var _coins_label: Label
var _keys_box: HBoxContainer
var _keys_label: Label
var _time_label: Label
var _medal_icon: TextureRect
var _title_label: Label
var _hint_label: Label
var _shown_tenths := -1
var _hint_timer := 0.0


func _init() -> void:
	layer = 5
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(root)

	var left := VBoxContainer.new()
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_theme_constant_override(&"separation", 4)
	root.add_child(left)
	_hearts_row = _row(left)
	var coins := _row(left)
	coins.add_child(_icon(strip_frame(COIN, 4, 0)))
	_coins_label = _label(18)
	coins.add_child(_coins_label)
	_gems_row = _row(left)
	_keys_box = _row(left)
	_keys_box.add_child(_icon(KEY))
	_keys_label = _label(18)
	_keys_box.add_child(_keys_label)

	_title_label = _label(20)
	_title_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_title_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_title_label)

	var right := HBoxContainer.new()
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.add_theme_constant_override(&"separation", 8)
	root.add_child(right)
	_medal_icon = _icon(strip_frame(MEDALS, 3, 2))
	right.add_child(_medal_icon)
	_time_label = _label(22)
	right.add_child(_time_label)

	_hint_label = _label(18)
	_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_hint_label)


func _ready() -> void:
	Game.hearts_changed.connect(_on_hearts_changed)
	Game.gems_changed.connect(_on_gems_changed)
	Game.keys_changed.connect(_on_keys_changed)
	Game.progress_changed.connect(_on_progress_changed)
	Game.state_changed.connect(_on_state_changed)
	_on_hearts_changed(Game.hearts, Game.HEART_CAP)
	_on_gems_changed(Game.gems_found, Game.gem_total)
	_on_keys_changed(Game.keys)
	_on_progress_changed(Game.progress, Game.goal)
	_refresh_clock()


func _process(delta: float) -> void:
	_refresh_clock()
	if _hint_timer > 0.0:
		_hint_timer -= delta
		_hint_label.modulate.a = clampf(_hint_timer, 0.0, 1.0)


## Shows the level's name and, for a few seconds, its hint.
func set_level(level_name: String, hint: String) -> void:
	_title_label.text = level_name
	_hint_label.text = hint
	_hint_label.modulate.a = 1.0
	_hint_timer = HINT_TIME


func title_text() -> String:
	return _title_label.text


func hint_text() -> String:
	return _hint_label.text


func coins_text() -> String:
	return _coins_label.text


func time_text() -> String:
	return _time_label.text


func keys_text() -> String:
	return _keys_label.text if _keys_box.visible else ""


## How many full hearts are drawn.
func hearts_shown() -> int:
	return _count_showing(_hearts_row, HEART)


## How many heart slots are drawn, full or empty.
func heart_slots() -> int:
	return _hearts_row.get_child_count()


## How many collected gems are drawn.
func gems_shown() -> int:
	return _count_showing(_gems_row, GEM)


## How many gem slots are drawn, collected or not.
func gem_slots() -> int:
	return _gems_row.get_child_count()


## Which medal the clock is showing: one of the [code]Game.MEDAL_[/code] names.
func medal_shown() -> String:
	return str(_medal_icon.get_meta(&"medal", Game.MEDAL_NONE))


## Formats seconds as mm:ss.t, clamped at zero.
static func format_time(seconds: float) -> String:
	var tenths := int(floor(maxf(seconds, 0.0) * 10.0))
	@warning_ignore("integer_division")
	var minutes := tenths / 600
	@warning_ignore("integer_division")
	var whole_seconds := (tenths / 10) % 60
	return "%02d:%02d.%d" % [minutes, whole_seconds, tenths % 10]


## The coin counter's text.
static func format_coins(progress: int, goal: int) -> String:
	return "%d / %d" % [progress, goal]


## How many heart slots to draw: the starting three, or more once the player
## holds more than that.
static func heart_slots_for(hearts: int) -> int:
	return maxi(hearts, Game.START_HEARTS)


func _refresh_clock() -> void:
	var tenths := int(floor(Game.elapsed * 10.0))
	if tenths == _shown_tenths:
		return
	_shown_tenths = tenths
	_time_label.text = format_time(Game.elapsed)
	var medal := Game.medal()
	if medal != medal_shown():
		_medal_icon.set_meta(&"medal", medal)
		_medal_icon.texture = strip_frame(MEDALS, 3, Game.medal_rank(medal) - 1)


func _on_hearts_changed(hearts: int, _cap: int) -> void:
	_fill(_hearts_row, heart_slots_for(hearts), hearts, HEART, HEART_EMPTY)
	Fx.punch(_hearts_row, 1.25, 0.25)


func _on_gems_changed(found: Array[int], total: int) -> void:
	for child in _gems_row.get_children():
		_gems_row.remove_child(child)
		child.queue_free()
	for i in total:
		_gems_row.add_child(_icon(GEM if found.has(i) else GEM_EMPTY))


func _on_keys_changed(keys: int) -> void:
	_keys_box.visible = keys > 0
	_keys_label.text = "x%d" % keys


func _on_progress_changed(progress: int, goal: int) -> void:
	_coins_label.text = format_coins(progress, goal)
	if progress > 0:
		Fx.punch(_coins_label, 1.2, 0.15)


func _on_state_changed(_state: Session.State) -> void:
	_shown_tenths = -1
	_refresh_clock()


func _fill(row: HBoxContainer, slots: int, full: int, on: Texture2D, off: Texture2D) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()
	for i in slots:
		row.add_child(_icon(on if i < full else off))


func _count_showing(row: HBoxContainer, texture: Texture2D) -> int:
	var count := 0
	for child in row.get_children():
		if (child as TextureRect).texture == texture:
			count += 1
	return count


func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 4)
	parent.add_child(row)
	return row


func _icon(texture: Texture2D) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = texture
	icon.custom_minimum_size = ICON_SIZE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


func _label(font_size: int) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_outline_color", SHADOW)
	label.add_theme_constant_override(&"outline_size", 5)
	return label


## One frame of a horizontal strip, as a texture of its own.
static func strip_frame(strip: Texture2D, frames: int, frame: int) -> AtlasTexture:
	var atlas := AtlasTexture.new()
	atlas.atlas = strip
	var width := strip.get_width() / float(frames)
	atlas.region = Rect2(width * clampi(frame, 0, frames - 1), 0.0, width, strip.get_height())
	return atlas
