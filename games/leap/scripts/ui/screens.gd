class_name Screens
extends CanvasLayer
## Leap's full-screen overlays: the level select, the pause menu and the panel
## shown when a level is won or lost.
##
## Only one is up at a time, over a dimmed view of the level. Every choice is a
## signal; this never touches the session or loads a level itself, so the whole
## flow stays in [Main] and a test can press a button by emitting its signal's
## cause. Buttons are ordinary focusable controls, which is what makes the
## menus work from a keyboard or a gamepad with no code of their own.
##
## What each card and panel says is produced by static functions, so the words
## can be asserted without building the controls.

## Emitted when a level card is chosen, with its index in [LevelCatalog].
signal level_chosen(index: int)
## Emitted by "Resume" on the pause menu.
signal resume_requested
## Emitted by "Retry" or "Restart".
signal restart_requested
## Emitted by "Next level" on the result panel.
signal next_requested
## Emitted by "Levels": go to the level select.
signal select_requested

const SCREEN_NONE := &""
const SCREEN_SELECT := &"select"
const SCREEN_PAUSE := &"pause"
const SCREEN_RESULT := &"result"
const MEDALS := preload("res://assets/textures/medals.png")
const LOCK := preload("res://assets/textures/lock.png")
const PANEL_COLOR := Color(0.09, 0.1, 0.17, 0.94)
const ACCENT := Color(1.0, 0.84, 0.36)
const DIM := Color(0.02, 0.03, 0.08, 0.62)
## The controls, shown under the level cards.
const CONTROLS: PackedStringArray = [
	"Move  A D or stick     Jump  Space or (A)     Dash  Shift or (X)",
	"Pause  Esc or Start     Restart  R or Back     Wall jump: jump while touching a wall",
]

## Which overlay is up: one of the SCREEN constants.
var current := SCREEN_NONE

var _dim: ColorRect
var _panel: PanelContainer
var _content: VBoxContainer
var _buttons: Array[Button] = []
var _lines: PackedStringArray = []


func _init() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_dim = ColorRect.new()
	_dim.color = DIM
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.add_child(centre)
	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOR
	style.set_corner_radius_all(10)
	style.set_border_width_all(2)
	style.border_color = Color(1.0, 1.0, 1.0, 0.16)
	style.set_content_margin_all(22.0)
	_panel.add_theme_stylebox_override(&"panel", style)
	centre.add_child(_panel)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override(&"separation", 12)
	_panel.add_child(_content)
	_dim.visible = false


## True while any overlay is up.
func is_open() -> bool:
	return current != SCREEN_NONE


## The text of every button on the overlay, in order.
func button_texts() -> PackedStringArray:
	var texts: PackedStringArray = []
	for button in _buttons:
		texts.append(button.text)
	return texts


## The lines of text on the overlay, title first.
func lines() -> PackedStringArray:
	return _lines


## Presses the button whose text starts with [param prefix], as a click would.
## Returns false when there is no such button or it is disabled.
func press(prefix: String) -> bool:
	for button in _buttons:
		if button.text.begins_with(prefix) and not button.disabled:
			button.pressed.emit()
			return true
	return false


## Takes the overlay down.
func close() -> void:
	current = SCREEN_NONE
	_dim.visible = false
	_clear()


## Shows the level select: one card per level in [param levels], locked ones
## greyed out, with the card for [param focus_index] focused.
func show_select(levels: Array[LevelData], records: Records, focus_index: int) -> void:
	_open(SCREEN_SELECT, "Leap")
	var ids: Array[String] = []
	for level in levels:
		ids.append(level.id)
	_add_text("Big gems %d / %d" % [records.total_gems(ids), levels.size() * 3], 16, ACCENT)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override(&"h_separation", 12)
	grid.add_theme_constant_override(&"v_separation", 12)
	_content.add_child(grid)
	for i in levels.size():
		var entry := records.entry(levels[i].id)
		var unlocked := records.is_unlocked(i, ids)
		var card := _button(card_text(i, levels[i].name, entry, unlocked), grid)
		card.custom_minimum_size = Vector2(250.0, 104.0)
		card.disabled = not unlocked
		card.pressed.connect(level_chosen.emit.bind(i))
		_decorate_card(card, entry, unlocked)
	for line in CONTROLS:
		_add_text(line, 14, Color(1.0, 1.0, 1.0, 0.6))
	_focus(clampi(focus_index, 0, maxi(_buttons.size() - 1, 0)))


## Shows the pause menu.
func show_pause(level_name: String) -> void:
	_open(SCREEN_PAUSE, "Paused")
	_add_text(level_name, 18, ACCENT)
	_button("Resume", _content).pressed.connect(resume_requested.emit)
	_button("Restart level", _content).pressed.connect(restart_requested.emit)
	_button("Levels", _content).pressed.connect(select_requested.emit)
	_focus(0)


## Shows the end of a round. [param summary] is [method Game.summary];
## [param improved] is what [method Records.submit] returned, and
## [param has_next] says whether a later level exists to move on to.
func show_result(won: bool, summary: Dictionary, improved: Dictionary, has_next: bool) -> void:
	_open(SCREEN_RESULT, "Level clear!" if won else "Out of hearts")
	if won:
		var medal := str(summary.get("medal", Game.MEDAL_NONE))
		var icon := TextureRect.new()
		icon.texture = HUD.strip_frame(MEDALS, 3, Game.medal_rank(medal) - 1)
		icon.custom_minimum_size = Vector2(52.0, 52.0)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_content.add_child(icon)
	for line in result_lines(won, summary, improved):
		_add_text(line, 18, ACCENT if line.begins_with("New") else Color.WHITE)
	if won and has_next:
		_button("Next level", _content).pressed.connect(next_requested.emit)
	_button("Retry", _content).pressed.connect(restart_requested.emit)
	_button("Levels", _content).pressed.connect(select_requested.emit)
	_focus(0)


## What a level's card says: its number and name, then its best time and gems
## once it has been finished, "Not finished" before that, or "Locked".
static func card_text(index: int, level_name: String, entry: Dictionary, unlocked: bool) -> String:
	if not unlocked:
		return "%d. %s\nLocked" % [index + 1, level_name]
	if not entry.get("completed", false):
		return "%d. %s\nNot finished" % [index + 1, level_name]
	var gems: Array = entry.get("gems", [])
	return (
		"%d. %s\nBest %s\nGems %d / 3"
		% [index + 1, level_name, HUD.format_time(entry.get("time", 0.0)), gems.size()]
	)


## The lines under the title of the result panel.
static func result_lines(won: bool, summary: Dictionary, improved: Dictionary) -> PackedStringArray:
	var text: PackedStringArray = []
	if not won:
		text.append("Coins %d / %d" % [summary.get("progress", 0), summary.get("goal", 0)])
		text.append("Every heart is back for the next try.")
		return text
	var medal := str(summary.get("medal", Game.MEDAL_NONE))
	var time := HUD.format_time(summary.get("elapsed", 0.0))
	text.append("%s medal in %s" % [medal.capitalize(), time])
	if improved.get("new_time", false) and not improved.get("first_clear", false):
		text.append("New best time!")
	var gems: Array = summary.get("gems", [])
	var coins := "Coins %d / %d" % [summary.get("progress", 0), summary.get("goal", 0)]
	text.append("Gems %d / 3     %s" % [gems.size(), coins])
	if int(improved.get("new_gems", 0)) > 0:
		text.append("New gems found: %d" % improved["new_gems"])
	var lost := "Hearts lost %d" % summary.get("deaths", 0)
	text.append("%s     Score %d" % [lost, summary.get("score", 0)])
	return text


func _open(screen: StringName, title: String) -> void:
	_clear()
	current = screen
	_dim.visible = true
	_add_text(title, 34, Color.WHITE)


func _clear() -> void:
	_buttons.clear()
	_lines = PackedStringArray()
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()


func _add_text(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	_content.add_child(label)
	_lines.append(text)
	return label


func _button(text: String, parent: Control) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(240.0, 40.0)
	button.add_theme_font_size_override(&"font_size", 18)
	parent.add_child(button)
	_buttons.append(button)
	return button


## Pins a medal or a lock to a level card's corner and its gems along the
## bottom, so the select screen reads at a glance.
func _decorate_card(card: Button, entry: Dictionary, unlocked: bool) -> void:
	var badge := TextureRect.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.custom_minimum_size = Vector2(30.0, 30.0)
	badge.size = Vector2(30.0, 30.0)
	badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_KEEP_SIZE, 6)
	if not unlocked:
		badge.texture = LOCK
	elif entry.get("completed", false):
		var rank := Game.medal_rank(str(entry.get("medal", Game.MEDAL_NONE)))
		badge.texture = HUD.strip_frame(MEDALS, 3, rank - 1)
	card.add_child(badge)


func _focus(index: int) -> void:
	if index < 0 or index >= _buttons.size() or not is_inside_tree():
		return
	var target := _buttons[index]
	if target.disabled:
		for button in _buttons:
			if not button.disabled:
				target = button
				break
	_grab_focus.call_deferred(target)


## Focus is taken a frame late, once the new controls have been laid out, and
## by then the overlay may already have been replaced by another: a button
## pressed in the same frame it appeared, for one. So it is checked again here.
func _grab_focus(button: Button) -> void:
	if is_instance_valid(button) and button.is_inside_tree() and not button.disabled:
		button.grab_focus()
