class_name Menus
extends CanvasLayer
## Every screen that sits over the board: the title, the Journey level map, the
## level-complete and level-failed panels, the Surge results and the pause menu.
##
## One screen is open at a time, built from [UiKit] when it is shown and thrown
## away when it closes. The menus decide nothing. Each button emits a signal and
## [Level] does the work, so a test can open a screen, read what it says and
## press a button by name without a pointer.
##
## Buttons are ordinary focusable [Button]s and the first one takes focus when a
## screen opens, so the same screens work from a mouse, the arrow keys and a
## gamepad with no code of their own.

## Journey was picked on the title screen.
signal journey_chosen
## Surge was picked on the title screen.
signal surge_chosen
## A level was picked on the map.
signal level_chosen(number: int)
## Carry on with the paused round.
signal resume_chosen
## Play the same level, or the same Surge seed, again.
signal retry_chosen
## Go on to the next level.
signal next_chosen
## Open the level map.
signal map_chosen
## Go back to the title screen.
signal title_chosen
## Start a Surge run on a fresh seed.
signal new_run_chosen
## A star lit up on the level-complete panel, [param index] counted from 1.
signal star_shown(index: int)

## No screen is open.
const SCREEN_NONE := &""
const SCREEN_TITLE := &"title"
const SCREEN_MAP := &"map"
const SCREEN_COMPLETE := &"complete"
const SCREEN_FAILED := &"failed"
const SCREEN_SURGE_OVER := &"surge_over"
const SCREEN_PAUSE := &"pause"
## Seconds between stars lighting up on the level-complete panel.
const STAR_INTERVAL := 0.32
## Columns on the level map.
const MAP_COLUMNS := 4

## Which screen is open, or [constant SCREEN_NONE].
var screen := SCREEN_NONE
## Stars lit so far on the level-complete panel.
var stars_shown := 0

var _root: Control
var _dim: ColorRect
var _holder: CenterContainer
var _buttons: Dictionary[String, Button] = {}
var _lines: PackedStringArray = []
var _star_row: HBoxContainer


func _ready() -> void:
	layer = 10
	_root = Control.new()
	_root.theme = UiKit.theme()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	_dim = ColorRect.new()
	_dim.color = Color(0.02, 0.02, 0.06, 0.72)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_dim)
	_holder = CenterContainer.new()
	_holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_holder)
	_root.visible = false


## True while any screen is open. [Level] ignores board input while it is.
func is_open() -> bool:
	return screen != SCREEN_NONE


## Closes whatever screen is open.
func close() -> void:
	screen = SCREEN_NONE
	_clear()
	_root.visible = false


## The title screen: the two modes, with the player's standing in each.
func show_title(total_stars: int, max_stars: int, surge_best: int) -> void:
	var column := _open(SCREEN_TITLE, 420.0)
	var title := _line(column, "CASCADE", 60, UiKit.GOLD)
	title.add_theme_constant_override(&"outline_size", 8)
	title.add_theme_color_override(&"font_outline_color", Color(0.3, 0.14, 0.05))
	_line(column, "Pop a group. Build a special. Set off the chain.", 15, UiKit.DIM)
	_gap(column, 10.0)
	_button(
		column, "journey", "Journey    %d / %d stars" % [total_stars, max_stars], journey_chosen
	)
	var best := "best %d" % surge_best if surge_best > 0 else "endless"
	_button(column, "surge", "Surge    %s" % best, surge_chosen)
	_gap(column, 6.0)
	_line(column, "Mouse: click a group.  Keys: arrows and Space.", 12, UiKit.DIM)
	_line(column, "Pad: stick or d-pad and A.  Esc or Start pauses.", 12, UiKit.DIM)
	_focus_first()


## The Journey map: every level with its stars, locked ones greyed out.
func show_map(store: ScoreStore) -> void:
	var column := _open(SCREEN_MAP, 700.0)
	_line(column, "JOURNEY", 28, UiKit.GOLD)
	var total := LevelBuilder.level_count()
	_line(column, "%d / %d stars" % [store.total_stars(), total * 3], 14, UiKit.DIM)
	var grid := GridContainer.new()
	grid.columns = MAP_COLUMNS
	grid.add_theme_constant_override(&"h_separation", 8)
	grid.add_theme_constant_override(&"v_separation", 8)
	column.add_child(grid)
	var resume := store.next_unbeaten()
	for number in range(1, total + 1):
		var id := LevelBuilder.level_id(number)
		var unlocked := store.is_unlocked(number)
		var tile := _map_button(number, LevelBuilder.level_name(number), store.stars(id), unlocked)
		grid.add_child(tile)
		_buttons["level_%d" % number] = tile
		tile.pressed.connect(level_chosen.emit.bind(number))
		if number == resume:
			tile.grab_focus()
	_gap(column, 4.0)
	_button(column, "back", "Back", title_chosen, 160.0)


## The level-complete panel. [param info] carries [code]name[/code],
## [code]stars[/code], [code]score[/code], [code]bonus[/code], [code]best[/code],
## [code]chain[/code], [code]new_best[/code] and [code]has_next[/code].
func show_complete(info: Dictionary) -> void:
	var column := _open(SCREEN_COMPLETE, 380.0)
	_line(column, "LEVEL COMPLETE", 28, UiKit.GOOD)
	_line(column, str(info.get("name", "")), 16, UiKit.DIM)
	_star_row = UiKit.star_row(0, 56.0)
	column.add_child(_star_row)
	_line(column, "Score %d" % int(info.get("score", 0)), 24, UiKit.GOLD)
	var bonus := int(info.get("bonus", 0))
	if bonus > 0:
		_line(column, "includes +%d for moves left and a clean board" % bonus, 12, UiKit.DIM)
	if bool(info.get("new_best", false)):
		_line(column, "New best!", 16, UiKit.GOOD)
	else:
		_line(column, "Best %d" % int(info.get("best", 0)), 14, UiKit.DIM)
	_line(column, "Longest chain x%d" % int(info.get("chain", 0)), 14, UiKit.COOL)
	_gap(column, 6.0)
	if bool(info.get("has_next", false)):
		_button(column, "next", "Next level", next_chosen)
	_button(column, "retry", "Replay", retry_chosen)
	_button(column, "map", "Level map", map_chosen)
	_focus_first()
	_reveal_stars(clampi(int(info.get("stars", 0)), 0, 3))


## The level-failed panel. [param info] carries [code]name[/code],
## [code]reason[/code], [code]objective[/code] and [code]progress[/code].
func show_failed(info: Dictionary) -> void:
	var column := _open(SCREEN_FAILED, 380.0)
	var moves := str(info.get("reason", "")) == Game.REASON_MOVES
	_line(column, "OUT OF MOVES" if moves else "NO POPS LEFT", 28, UiKit.BAD)
	_line(column, str(info.get("name", "")), 16, UiKit.DIM)
	_line(column, str(info.get("objective", "")), 16)
	_line(column, str(info.get("progress", "")), 20, UiKit.GOLD)
	_line(column, "H shows the best pop when you are stuck for an idea.", 12, UiKit.DIM)
	_gap(column, 6.0)
	_button(column, "retry", "Try again", retry_chosen)
	_button(column, "map", "Level map", map_chosen)
	_focus_first()


## The Surge results. [param info] carries [code]score[/code],
## [code]rows[/code], [code]chain[/code], [code]place[/code] (1-based, 0 when the
## run missed the table) and [code]table[/code], the entries best first.
func show_surge_over(info: Dictionary) -> void:
	var column := _open(SCREEN_SURGE_OVER, 380.0)
	_line(column, "TOPPED OUT", 28, UiKit.BAD)
	_line(column, "Score %d" % int(info.get("score", 0)), 26, UiKit.GOLD)
	var rows := int(info.get("rows", 0))
	_line(column, "%d rows survived, longest chain x%d" % [rows, int(info.get("chain", 0))], 14)
	var place := int(info.get("place", 0))
	if place == 1:
		_line(column, "New high score!", 18, UiKit.GOOD)
	elif place > 1:
		_line(column, "Number %d on the table" % place, 16, UiKit.GOOD)
	var table: Array = info.get("table", [])
	for i in table.size():
		var entry: Dictionary = table[i]
		var text := (
			"%d.  %d   (%d rows)"
			% [
				i + 1,
				int(entry.get(ScoreStore.KEY_SCORE, 0)),
				int(entry.get(ScoreStore.KEY_ROWS, 0))
			]
		)
		_line(column, text, 13, UiKit.TEXT if i + 1 == place else UiKit.DIM)
	_gap(column, 6.0)
	_button(column, "retry", "Again, same seed", retry_chosen)
	_button(column, "new_run", "New run", new_run_chosen)
	_button(column, "title", "Menu", title_chosen)
	_focus_first()


## The pause menu. [param surge] swaps the map for the title screen.
func show_pause(surge: bool) -> void:
	var column := _open(SCREEN_PAUSE, 360.0)
	_line(column, "PAUSED", 28, UiKit.GOLD)
	_line(column, "5 tiles leave a BOMB, 7 a LINE, 9 a PRISM.", 13, UiKit.DIM)
	_line(column, "A blast sets off any special it catches.", 13, UiKit.DIM)
	_gap(column, 6.0)
	_button(column, "resume", "Resume", resume_chosen)
	_button(column, "retry", "Restart", retry_chosen)
	if surge:
		_button(column, "title", "Menu", title_chosen)
	else:
		_button(column, "map", "Level map", map_chosen)
	_focus_first()


## Names of the buttons on the open screen, in the order they were added.
func button_names() -> PackedStringArray:
	return PackedStringArray(_buttons.keys())


## True when the open screen has an enabled button called [param button_name].
func has_button(button_name: String) -> bool:
	return _buttons.has(button_name) and not _buttons[button_name].disabled


## Presses a button on the open screen by name, as a click would. Returns false
## when there is no such button or it is disabled.
func press(button_name: String) -> bool:
	if not has_button(button_name):
		return false
	_buttons[button_name].pressed.emit()
	return true


## Every line of text on the open screen, top to bottom, for tests.
func lines() -> PackedStringArray:
	return _lines.duplicate()


func _open(screen_name: StringName, width: float) -> VBoxContainer:
	_clear()
	screen = screen_name
	_root.visible = true
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(width, 0.0)
	var style := UiKit.box(UiKit.PANEL, UiKit.BORDER, 12)
	style.set_content_margin_all(18.0)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	style.shadow_size = 12
	panel.add_theme_stylebox_override(&"panel", style)
	_holder.add_child(panel)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 6)
	panel.add_child(column)
	return column


func _clear() -> void:
	_buttons.clear()
	_lines.clear()
	_star_row = null
	stars_shown = 0
	if _holder == null:
		return
	for child in _holder.get_children():
		# Out of the tree at once, so a screen opened in the same frame is not
		# laid out beside the one it replaces.
		_holder.remove_child(child)
		child.queue_free()


func _line(column: Container, text: String, font_size: int, colour: Color = UiKit.TEXT) -> Label:
	var made := UiKit.label(text, font_size, colour)
	made.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(made)
	_lines.append(text)
	return made


func _gap(column: Container, height: float) -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0.0, height)
	column.add_child(spacer)


func _button(
	column: Container, button_name: String, text: String, chosen: Signal, width: float = 240.0
) -> Button:
	var made := UiKit.button(text, width)
	made.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	made.pressed.connect(chosen.emit)
	column.add_child(made)
	_buttons[button_name] = made
	return made


func _map_button(number: int, level_name: String, stars: int, unlocked: bool) -> Button:
	var made := Button.new()
	made.custom_minimum_size = Vector2(158.0, 66.0)
	made.disabled = not unlocked
	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 1)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made.add_child(column)
	var tint := UiKit.TEXT if unlocked else Color(0.42, 0.45, 0.58)
	var title := UiKit.label("%d  %s" % [number, level_name], 14, tint)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	if unlocked:
		column.add_child(UiKit.star_row(stars, 20.0))
	else:
		var lock := TextureRect.new()
		lock.texture = UiKit.LOCK
		lock.custom_minimum_size = Vector2(22.0, 22.0)
		lock.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		lock.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		lock.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(lock)
	_lines.append("%d %s %d%s" % [number, level_name, stars, "" if unlocked else " locked"])
	return made


func _focus_first() -> void:
	for button_name: String in _buttons:
		if not _buttons[button_name].disabled:
			_buttons[button_name].grab_focus()
			return


## Lights the earned stars one at a time, announcing each so [Level] can ring
## it. The count is final at once in [member stars_shown] terms only when the
## last one has lit; a test waits for [signal star_shown] or reads the info it
## passed in.
func _reveal_stars(earned: int) -> void:
	if _star_row == null or earned <= 0:
		return
	var tween := _star_row.create_tween()
	for i in earned:
		tween.tween_interval(STAR_INTERVAL)
		tween.tween_callback(_light_star.bind(_star_row, i))


func _light_star(row: HBoxContainer, index: int) -> void:
	if not is_instance_valid(row) or row != _star_row:
		return
	var star := row.get_child(index) as TextureRect
	star.texture = UiKit.STAR_FULL
	stars_shown = index + 1
	star_shown.emit(stars_shown)
