class_name HUD
extends CanvasLayer
## Heads-up display and menus, bound to the [code]Game[/code] session's signals.
##
## It shows the orb tally, the clock, the medal the clock is on pace for, the
## objective of the current act, how ready the dash and the mid-air jump are,
## and, during the escape, how far below the player the hazard is. It also owns
## the one panel used for pausing, finishing, failing and choosing a sector.
##
## Pure presentation: it never changes the session. Buttons emit signals and the
## sector decides what they mean. Everything a player reads is produced by a
## static formatter, so a test can assert the words without building the layer.

## The player asked to carry on from a pause.
signal resume_requested
## The player asked to play the same sector again.
signal retry_requested
## The player asked for the sector after this one.
signal next_requested
## The player asked to see the sector list.
signal sectors_requested
## The player picked [param index] from the sector list.
signal sector_chosen(index: int)

const COLOR_TEXT := Color(0.92, 0.96, 1.0)
const COLOR_DIM := Color(0.6, 0.68, 0.78)
const COLOR_ALARM := Color(1.0, 0.36, 0.2)
## Text shown over the alarm's red and orange: a red line would vanish into it.
const COLOR_URGENT := Color(1.0, 0.94, 0.6)
const COLOR_READY := Color(0.3, 0.9, 1.0)
const MEDAL_COLORS: Dictionary[int, Color] = {
	0: Color(0.6, 0.68, 0.78),
	1: Color(0.86, 0.56, 0.32),
	2: Color(0.82, 0.88, 0.95),
	3: Color(1.0, 0.84, 0.3),
}
## Shown small at the bottom for the first seconds of a sector.
const CONTROLS_HINT := (
	"Move WASD / left stick    Look mouse / right stick    Jump Space / A (twice in the air)"
	+ "    Dash Q / X    Sprint Shift / LB    Pause Esc / Start"
)
## Seconds the controls hint stays up.
const HINT_SECONDS := 12.0
const VIGNETTE := preload("res://assets/textures/vignette.png")
const CROSSHAIR := preload("res://assets/textures/crosshair.png")

var _title_label: Label
var _orbs_label: Label
var _time_label: Label
var _pace_label: Label
var _hazard_label: Label
var _message_label: Label
var _banner_label: Label
var _intro_label: Label
var _hint_label: Label
var _dash_bar: ProgressBar
var _jump_label: Label
var _vignette: TextureRect
var _panel: PanelContainer
var _panel_title: Label
var _panel_body: Label
var _panel_buttons: VBoxContainer
var _banner_tween: Tween
var _vignette_tween: Tween
var _alarm_glow := 0.0


func _ready() -> void:
	# The panel has to answer while the tree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	Game.progress_changed.connect(_on_progress_changed)
	Game.time_changed.connect(_on_time_changed)
	Game.state_changed.connect(_on_state_changed)
	Game.phase_changed.connect(_on_phase_changed)
	_on_progress_changed(Game.progress, Game.goal)
	_on_time_changed(Game.time_left)
	_refresh_message()
	_on_phase_changed(Game.phase)


## Formats seconds as mm:ss.t, clamped at zero.
static func format_time(seconds: float) -> String:
	var tenths := int(round(maxf(seconds, 0.0) * 10.0))
	@warning_ignore("integer_division")
	var minutes := tenths / 600
	@warning_ignore("integer_division")
	var whole_seconds := (tenths / 10) % 60
	return "%02d:%02d.%d" % [minutes, whole_seconds, tenths % 10]


## The objective line for the act and state the round is in.
static func objective_for(state: Session.State, phase: int, orbs_left: int) -> String:
	match state:
		Session.State.PLAYING:
			if phase == Game.Phase.ESCAPE:
				return "SECTOR CRITICAL - get to the gate!"
			if orbs_left == 1:
				return "One orb left. Taking it starts the escape."
			return "Collect every orb to power the gate."
		Session.State.PAUSED:
			return "Paused."
		Session.State.WON:
			return "You escaped!"
		Session.State.LOST:
			return "Sector lost."
	return ""


## The pace line under the clock, e.g. "GOLD PACE".
static func pace_text_for(medal: int) -> String:
	return "%s PACE" % String(Game.MEDAL_NAMES[medal]).to_upper()


## Why a round was lost, in the player's words.
static func failure_text(reason: String) -> String:
	match reason:
		Session.REASON_TIME:
			return "The clock ran out."
		Game.REASON_ENGULFED:
			return "The hazard caught you with no checkpoint left above it."
	return "The run was abandoned."


## The hazard readout: how far below the player's feet the surface is.
static func hazard_text_for(gap: float) -> String:
	return "HAZARD %.1f m BELOW" % maxf(gap, 0.0)


## One row of the sector list.
static func sector_line(
	index: int, sector_name: String, unlocked: bool, medal: int, best_time_left: float
) -> String:
	if not unlocked:
		return "%d  %s  -  locked" % [index + 1, sector_name]
	if medal == Game.Medal.NONE:
		return "%d  %s" % [index + 1, sector_name]
	return (
		"%d  %s  -  %s, %s left"
		% [index + 1, sector_name, Game.MEDAL_NAMES[medal], format_time(best_time_left)]
	)


## The body of the sector-complete panel. [param result] carries
## [code]medal[/code], [code]time_left[/code], [code]best_time_left[/code],
## [code]new_best[/code], [code]hits[/code] and [code]score[/code].
static func complete_text(result: Dictionary) -> String:
	var lines := PackedStringArray()
	lines.append("%s medal" % Game.MEDAL_NAMES[int(result.get("medal", Game.Medal.BRONZE))])
	lines.append("Time left  %s" % format_time(float(result.get("time_left", 0.0))))
	var best := format_time(float(result.get("best_time_left", 0.0)))
	lines.append("Best  %s%s" % [best, "  NEW BEST" if result.get("new_best", false) else ""])
	lines.append("Hits taken  %d" % int(result.get("hits", 0)))
	lines.append("Score  %d" % int(result.get("score", 0)))
	return "\n".join(lines)


## Sets the sector title shown in the corner.
func set_title(title: String) -> void:
	_title_label.text = title


## Current title text (for tests and tools).
func title_text() -> String:
	return _title_label.text


## Current orb tally text, e.g. "Orbs 2 / 5".
func orbs_text() -> String:
	return _orbs_label.text


## Current clock text, e.g. "01:29.5".
func time_text() -> String:
	return _time_label.text


## Current pace text, e.g. "GOLD PACE".
func pace_text() -> String:
	return _pace_label.text


## Current objective line.
func message_text() -> String:
	return _message_label.text


## Text of the big transient banner; empty when none is showing.
func banner_text() -> String:
	return _banner_label.text if _banner_label.visible else ""


## Text of the briefing line under the banner; empty when none is showing.
func intro_text() -> String:
	return _intro_label.text if _intro_label.visible else ""


## Text of the controls hint; empty once it has faded.
func hint_text() -> String:
	return _hint_label.text if _hint_label.visible else ""


## Text of the hazard readout; empty outside the escape.
func hazard_text() -> String:
	return _hazard_label.text if _hazard_label.visible else ""


## True while the menu panel is open.
func is_panel_open() -> bool:
	return _panel.visible


func panel_title() -> String:
	return _panel_title.text


func panel_body() -> String:
	return _panel_body.text


## The captions of the panel's buttons, top to bottom.
func panel_buttons() -> PackedStringArray:
	var captions := PackedStringArray()
	for child in _panel_buttons.get_children():
		if child is Button and not child.is_queued_for_deletion():
			captions.append((child as Button).text)
	return captions


## Presses the panel button captioned [param caption], as a click would.
## Returns false when there is no such button or it is disabled.
func press_panel_button(caption: String) -> bool:
	for child in _panel_buttons.get_children():
		var button := child as Button
		if button != null and button.text == caption and not button.disabled:
			button.pressed.emit()
			return true
	return false


## Shows [param text] large in the middle of the screen for [param seconds].
func show_banner(text: String, color: Color = COLOR_TEXT, seconds: float = 2.0) -> void:
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	# A briefing left under a new banner would read as its subtitle.
	_intro_label.visible = false
	_banner_label.text = text
	_banner_label.modulate = color
	_banner_label.visible = true
	_banner_tween = create_tween()
	_banner_tween.tween_interval(maxf(seconds - 0.4, 0.05))
	_banner_tween.tween_property(_banner_label, ^"modulate:a", 0.0, 0.4)
	_banner_tween.tween_callback(_banner_label.hide)


## Opens a sector: its name as the banner, its one-line briefing underneath,
## and the controls along the bottom for [constant HINT_SECONDS].
func show_intro(sector_name: String, briefing: String) -> void:
	show_banner(sector_name.to_upper(), COLOR_TEXT, 3.0)
	_intro_label.text = briefing
	_intro_label.modulate = COLOR_TEXT
	_intro_label.visible = not briefing.is_empty()
	var fade := create_tween()
	fade.tween_interval(3.4)
	fade.tween_property(_intro_label, ^"modulate:a", 0.0, 0.5)
	fade.tween_callback(_intro_label.hide)
	_hint_label.modulate = COLOR_DIM
	_hint_label.visible = true
	var hint := create_tween()
	hint.tween_interval(HINT_SECONDS)
	hint.tween_property(_hint_label, ^"modulate:a", 0.0, 1.0)
	hint.tween_callback(_hint_label.hide)


## Flashes the red vignette: the player was hit.
func flash_hit() -> void:
	if _vignette_tween != null and _vignette_tween.is_valid():
		_vignette_tween.kill()
	_vignette.modulate.a = 0.95
	_vignette_tween = create_tween()
	_vignette_tween.tween_property(_vignette, ^"modulate:a", _alarm_glow, 0.6)


## How visible the vignette is right now, from 0.0 to 1.0.
func vignette_alpha() -> float:
	return _vignette.modulate.a


## Updates the readiness readouts: [param dash] from 0.0 to 1.0, and whether the
## mid-air jump is still in hand.
func set_readiness(dash: float, air_jump: bool) -> void:
	_dash_bar.value = clampf(dash, 0.0, 1.0)
	_dash_bar.modulate = Color.WHITE if dash >= 1.0 else Color(1.0, 1.0, 1.0, 0.55)
	_jump_label.modulate = COLOR_READY if air_jump else Color(COLOR_DIM, 0.4)


## Updates the hazard readout with the metres between the player and the hazard.
func set_hazard_gap(gap: float) -> void:
	_hazard_label.text = hazard_text_for(gap)
	_hazard_label.modulate = Color.WHITE if gap < 4.0 else COLOR_URGENT


## Opens the panel for a finished sector. See [method complete_text] for
## [param result]; [code]has_next[/code] adds the button for the next sector.
func show_complete(result: Dictionary) -> void:
	var medal := int(result.get("medal", Game.Medal.BRONZE))
	_open_panel("SECTOR CLEAR", complete_text(result), MEDAL_COLORS[medal])
	if result.get("has_next", false):
		_add_button("Next sector", next_requested.emit)
	_add_button("Run it again", retry_requested.emit)
	_add_button("Sectors", sectors_requested.emit)
	_focus_first()


## Opens the panel for a lost round.
func show_failed(reason: String) -> void:
	_open_panel("SECTOR LOST", failure_text(reason), COLOR_ALARM)
	_add_button("Try again", retry_requested.emit)
	_add_button("Sectors", sectors_requested.emit)
	_focus_first()


## Opens the pause panel.
func show_pause() -> void:
	_open_panel("PAUSED", "", COLOR_TEXT)
	_add_button("Resume", resume_requested.emit)
	_add_button("Restart sector", retry_requested.emit)
	_add_button("Sectors", sectors_requested.emit)
	_focus_first()


## Opens the sector list. Each entry is a Dictionary with [code]name[/code],
## [code]unlocked[/code], [code]medal[/code] and [code]best_time_left[/code].
## [param can_resume] adds a way back to a paused round.
func show_sector_list(entries: Array[Dictionary], can_resume: bool = false) -> void:
	_open_panel("SECTORS", "", COLOR_TEXT)
	for i in entries.size():
		var entry := entries[i]
		var unlocked: bool = entry.get("unlocked", false)
		var medal := int(entry.get("medal", Game.Medal.NONE))
		var caption := sector_line(
			i, str(entry.get("name", "")), unlocked, medal, float(entry.get("best_time_left", 0.0))
		)
		var button := _add_button(caption, sector_chosen.emit.bind(i))
		button.disabled = not unlocked
		button.add_theme_color_override(&"font_color", MEDAL_COLORS[medal])
	if can_resume:
		_add_button("Back", resume_requested.emit)
	_focus_first()


## Closes the panel.
func close_panel() -> void:
	_panel.visible = false
	_clear_buttons()


func _build() -> void:
	_vignette = TextureRect.new()
	_vignette.texture = VIGNETTE
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.modulate.a = 0.0
	add_child(_vignette)

	var crosshair := TextureRect.new()
	crosshair.texture = CROSSHAIR
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.position -= Vector2(16, 16)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair.modulate.a = 0.8
	add_child(crosshair)

	var left := _column(Control.PRESET_TOP_LEFT, Vector2(20, 14))
	_title_label = _label(left, "Orb Run", 22, COLOR_DIM, HORIZONTAL_ALIGNMENT_LEFT)
	_orbs_label = _label(left, "Orbs 0 / 0", 28, COLOR_TEXT, HORIZONTAL_ALIGNMENT_LEFT)

	var top := _column(Control.PRESET_CENTER_TOP, Vector2(0, 10))
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	_time_label = _label(top, "00:00.0", 40, COLOR_TEXT)
	_pace_label = _label(top, "", 16, COLOR_DIM)

	var right := _column(Control.PRESET_TOP_RIGHT, Vector2(-20, 14))
	_hazard_label = _label(right, "", 22, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	_hazard_label.visible = false

	_banner_label = Label.new()
	_style(_banner_label, 44, COLOR_TEXT)
	_banner_label.set_anchors_preset(Control.PRESET_CENTER)
	_banner_label.anchor_top = 0.3
	_banner_label.anchor_bottom = 0.3
	_banner_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.visible = false
	add_child(_banner_label)

	_intro_label = Label.new()
	_style(_intro_label, 22, COLOR_TEXT)
	_intro_label.set_anchors_preset(Control.PRESET_CENTER)
	_intro_label.anchor_top = 0.42
	_intro_label.anchor_bottom = 0.42
	_intro_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_intro_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intro_label.visible = false
	add_child(_intro_label)

	_hint_label = Label.new()
	_style(_hint_label, 13, COLOR_DIM)
	_hint_label.text = CONTROLS_HINT
	_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_label.position.y -= 84.0
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.visible = false
	add_child(_hint_label)

	var bottom := _column(Control.PRESET_CENTER_BOTTOM, Vector2(0, -18))
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_message_label = _label(bottom, "", 20, COLOR_TEXT)
	var ready_row := HBoxContainer.new()
	ready_row.alignment = BoxContainer.ALIGNMENT_CENTER
	ready_row.add_theme_constant_override(&"separation", 10)
	ready_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(ready_row)
	var dash_caption := Label.new()
	_style(dash_caption, 14, COLOR_DIM)
	dash_caption.text = "DASH"
	ready_row.add_child(dash_caption)
	_dash_bar = ProgressBar.new()
	_dash_bar.min_value = 0.0
	_dash_bar.max_value = 1.0
	_dash_bar.value = 1.0
	_dash_bar.show_percentage = false
	_dash_bar.custom_minimum_size = Vector2(150, 10)
	_dash_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var trough := StyleBoxFlat.new()
	trough.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	trough.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = COLOR_READY
	fill.set_corner_radius_all(3)
	_dash_bar.add_theme_stylebox_override(&"background", trough)
	_dash_bar.add_theme_stylebox_override(&"fill", fill)
	_dash_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ready_row.add_child(_dash_bar)
	_jump_label = Label.new()
	_style(_jump_label, 14, COLOR_TEXT)
	_jump_label.text = "AIR JUMP"
	ready_row.add_child(_jump_label)

	_build_panel()


func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.custom_minimum_size = Vector2(440, 0)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.03, 0.05, 0.08, 0.9)
	box.border_color = Color(0.2, 0.85, 1.0, 0.8)
	box.set_border_width_all(2)
	box.set_corner_radius_all(6)
	box.set_content_margin_all(24)
	_panel.add_theme_stylebox_override(&"panel", box)
	_panel.visible = false
	add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 12)
	_panel.add_child(column)
	_panel_title = _label(column, "", 34, COLOR_TEXT)
	_panel_body = _label(column, "", 20, COLOR_TEXT)
	_panel_buttons = VBoxContainer.new()
	_panel_buttons.add_theme_constant_override(&"separation", 8)
	column.add_child(_panel_buttons)


func _column(preset: Control.LayoutPreset, offset: Vector2) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.set_anchors_preset(preset)
	column.grow_horizontal = Control.GROW_DIRECTION_BOTH
	if preset == Control.PRESET_TOP_LEFT:
		column.grow_horizontal = Control.GROW_DIRECTION_END
	elif preset == Control.PRESET_TOP_RIGHT:
		column.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	column.position += offset
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 0)
	add_child(column)
	return column


func _label(
	parent: Control,
	text: String,
	font_size: int,
	color: Color,
	alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER
) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = alignment
	_style(label, font_size, color)
	parent.add_child(label)
	return label


func _style(label: Label, font_size: int, color: Color) -> void:
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	label.add_theme_constant_override(&"outline_size", 6)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _open_panel(title: String, body: String, title_color: Color) -> void:
	_clear_buttons()
	# A banner still fading behind the panel would read as part of it.
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_label.visible = false
	_intro_label.visible = false
	_hint_label.visible = false
	_panel_title.text = title
	_panel_title.add_theme_color_override(&"font_color", title_color)
	_panel_body.text = body
	_panel_body.visible = not body.is_empty()
	_panel.visible = true


func _clear_buttons() -> void:
	for child in _panel_buttons.get_children():
		_panel_buttons.remove_child(child)
		child.queue_free()


func _add_button(caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.add_theme_font_size_override(&"font_size", 20)
	button.custom_minimum_size = Vector2(0, 40)
	button.pressed.connect(action)
	_panel_buttons.add_child(button)
	return button


# Deferred, because a button cannot take focus in the frame it was added. The
# search happens when the call lands, not when it was made: a panel replaced in
# the same frame has already freed the buttons the first call saw.
func _focus_first() -> void:
	_focus_first_now.call_deferred()


func _focus_first_now() -> void:
	if not _panel.visible:
		return
	for child in _panel_buttons.get_children():
		var button := child as Button
		if button != null and not button.disabled and button.is_inside_tree():
			button.grab_focus()
			return


func _refresh_message() -> void:
	_message_label.text = objective_for(Game.state, Game.phase, Game.goal - Game.progress)
	_message_label.modulate = (
		COLOR_URGENT if Game.phase == Game.Phase.ESCAPE and Game.is_playing() else COLOR_TEXT
	)


func _on_progress_changed(progress: int, goal: int) -> void:
	_orbs_label.text = "Orbs %d / %d" % [progress, goal]
	_refresh_message()


func _on_time_changed(time_left: float) -> void:
	_time_label.text = format_time(time_left)
	_time_label.modulate = (
		COLOR_URGENT if time_left < 10.0 and Game.time_limit > 0.0 else COLOR_TEXT
	)
	var medal: int = Game.medal_pace()
	_pace_label.text = pace_text_for(medal)
	_pace_label.modulate = MEDAL_COLORS[medal]


func _on_state_changed(_state: Session.State) -> void:
	_refresh_message()


func _on_phase_changed(phase: int) -> void:
	var escaping := phase == Game.Phase.ESCAPE
	_hazard_label.visible = escaping
	_alarm_glow = 0.28 if escaping else 0.0
	_vignette.modulate.a = _alarm_glow
	_refresh_message()
