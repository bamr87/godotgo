class_name HUD
extends CanvasLayer
## Swarm's heads-up display: hull, experience, wave, score, combo, dash, the
## build, a boss's health and the banner that announces a wave.
##
## Pure presentation. Everything it shows is a reaction to a [code]Game[/code]
## signal, apart from three things only the arena can know (the dash charge,
## the boss and the banner), which it is told. The formatters are static
## because a test should be able to assert what the player reads without
## building a CanvasLayer.

const PIP_FULL := preload("res://assets/textures/pip_full.png")
const PIP_EMPTY := preload("res://assets/textures/pip_empty.png")

var _hull_row: HBoxContainer
var _xp_bar: ProgressBar
var _level_label: Label
var _wave_label: Label
var _left_label: Label
var _score_label: Label
var _combo_label: Label
var _dash_bar: ProgressBar
var _upgrade_row: HBoxContainer
var _boss_box: VBoxContainer
var _boss_label: Label
var _boss_bar: ProgressBar
var _banner: Label
var _flash: ColorRect
var _banner_tween: Tween
var _flash_tween: Tween


func _ready() -> void:
	_build()
	Game.wave_started.connect(_on_wave_changed)
	Game.progress_changed.connect(_on_wave_changed)
	Game.kills_changed.connect(_on_kills_changed)
	Game.score_changed.connect(_on_score_changed)
	Game.hull_changed.connect(_on_hull_changed)
	Game.combo_changed.connect(_on_combo_changed)
	Game.xp_changed.connect(_on_xp_changed)
	_refresh_wave()
	_on_score_changed(Game.score)
	_on_hull_changed(Game.hull, Game.max_hull)
	_on_combo_changed(Game.combo, Game.multiplier())
	_on_xp_changed(Game.xp, Game.xp_needed(Game.level), Game.level)
	set_upgrades(Game.loadout)


## "WAVE 3 / 10". A wave of 0 (nothing begun yet) reads as wave 1 upcoming.
static func format_wave(wave: int, goal: int) -> String:
	return "WAVE %d / %d" % [maxi(wave, 1), goal]


## A score with thousands separators: 1234567 becomes "1,234,567".
static func format_score(score: int) -> String:
	var digits := str(absi(score))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return ("-" if score < 0 else "") + digits + out


## The combo line: empty below two kills, then the multiplier and the chain.
static func format_combo(combo: int, multiplier: int) -> String:
	if combo < 2:
		return ""
	return "x%d   %d CHAIN" % [multiplier, combo]


## "LV 4".
static func format_level(level: int) -> String:
	return "LV %d" % level


## "ENEMIES 12", or an empty string when none are left.
static func format_enemies(count: int) -> String:
	return "ENEMIES %d" % count if count > 0 else ""


## Seconds as minutes and seconds: 75.4 becomes "1:15".
static func format_time(seconds: float) -> String:
	var whole := maxi(int(seconds), 0)
	return "%d:%02d" % [whole / 60, whole % 60]


func wave_text() -> String:
	return _wave_label.text


func score_text() -> String:
	return _score_label.text


func combo_text() -> String:
	return _combo_label.text


func level_text() -> String:
	return _level_label.text


func enemies_text() -> String:
	return _left_label.text


## The banner's current text, whether or not it has faded yet.
func announcement_text() -> String:
	return _banner.text


## How many hull pips are drawn lit.
func hull_pips() -> int:
	var lit := 0
	for pip: TextureRect in _hull_row.get_children():
		if pip.texture == PIP_FULL:
			lit += 1
	return lit


## How many hull pips are drawn in all, lit or not.
func hull_slots() -> int:
	return _hull_row.get_child_count()


## The experience bar's fill, 0.0 to 1.0.
func xp_fraction() -> float:
	return _xp_bar.value


## How many different upgrades the build row shows.
func upgrade_icons() -> int:
	return _upgrade_row.get_child_count()


## True while a boss's health bar is on screen.
func boss_visible() -> bool:
	return _boss_box.visible


## The boss bar's fill, 0.0 to 1.0.
func boss_fraction() -> float:
	return _boss_bar.value


## Shows how ready the dash is, 0.0 (just used) to 1.0 (ready).
func set_dash_charge(charge: float) -> void:
	_dash_bar.value = clampf(charge, 0.0, 1.0)
	_dash_bar.modulate = Color.WHITE if charge >= 1.0 else Color(0.6, 0.6, 0.7)


## Shows or updates the boss bar.
func set_boss(boss_name: String, fraction: float) -> void:
	_boss_box.visible = true
	_boss_label.text = boss_name.to_upper()
	_boss_bar.value = clampf(fraction, 0.0, 1.0)


## Hides the boss bar.
func clear_boss() -> void:
	_boss_box.visible = false


## Redraws the build row from [param build]: one icon per upgrade held, with
## its stack count.
func set_upgrades(build: Loadout) -> void:
	for child in _upgrade_row.get_children():
		_upgrade_row.remove_child(child)
		child.queue_free()
	if build == null:
		return
	for id in build.owned():
		var slot := HBoxContainer.new()
		slot.add_theme_constant_override(&"separation", 1)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon := TextureRect.new()
		icon.texture = load(Upgrades.icon_path(id))
		icon.custom_minimum_size = Vector2(24.0, 24.0)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(icon)
		slot.add_child(UiKit.label(str(build.stacks(id)), 13, UiKit.GOLD))
		_upgrade_row.add_child(slot)


## Shows [param text] across the middle of the screen and fades it. A warning
## is drawn in red and held a little longer.
func announce(text: String, warning: bool) -> void:
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner.text = text
	_banner.add_theme_color_override(&"font_color", UiKit.ROSE if warning else UiKit.TEXT)
	_banner.modulate.a = 1.0
	_banner_tween = create_tween()
	_banner_tween.tween_interval(1.3 if warning else 0.8)
	_banner_tween.tween_property(_banner, ^"modulate:a", 0.0, 0.5)


## Flashes the whole screen red: the ship was hit.
func flash_damage() -> void:
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash.color.a = 0.32
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash, ^"color:a", 0.0, 0.35)


func _build() -> void:
	_flash = ColorRect.new()
	_flash.color = Color(1.0, 0.15, 0.2, 0.0)
	UiKit.fill_parent(_flash)
	add_child(_flash)

	var margin := MarginContainer.new()
	UiKit.fill_parent(margin)
	for side: StringName in [&"margin_left", &"margin_right", &"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 14)
	add_child(margin)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(top)
	var left := _column(top, BoxContainer.ALIGNMENT_BEGIN)
	_hull_row = HBoxContainer.new()
	_hull_row.add_theme_constant_override(&"separation", 3)
	_hull_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(_hull_row)
	var xp_row := HBoxContainer.new()
	xp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(xp_row)
	_xp_bar = UiKit.bar(UiKit.MINT, Vector2(150.0, 10.0))
	_xp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	xp_row.add_child(_xp_bar)
	_level_label = UiKit.label("LV 1", 14, UiKit.MINT)
	xp_row.add_child(_level_label)

	var middle := _column(top, BoxContainer.ALIGNMENT_CENTER)
	_wave_label = UiKit.label("WAVE 1 / 10", 18)
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	middle.add_child(_wave_label)
	_left_label = UiKit.label("", 12, UiKit.DIM)
	_left_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	middle.add_child(_left_label)
	_boss_box = VBoxContainer.new()
	_boss_box.visible = false
	_boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.add_child(_boss_box)
	_boss_label = UiKit.label("", 14, UiKit.ROSE)
	_boss_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_box.add_child(_boss_label)
	_boss_bar = UiKit.bar(UiKit.ROSE, Vector2(320.0, 12.0))
	_boss_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_boss_box.add_child(_boss_bar)

	var right := _column(top, BoxContainer.ALIGNMENT_BEGIN)
	_score_label = UiKit.label("0", 22, UiKit.GOLD)
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(_score_label)
	_combo_label = UiKit.label("", 15, UiKit.ROSE)
	_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(_combo_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(spacer)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override(&"separation", 10)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(bottom)
	bottom.add_child(UiKit.label("DASH", 12, UiKit.DIM))
	_dash_bar = UiKit.bar(UiKit.EDGE, Vector2(70.0, 8.0))
	_dash_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bottom.add_child(_dash_bar)
	_upgrade_row = HBoxContainer.new()
	_upgrade_row.add_theme_constant_override(&"separation", 8)
	_upgrade_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(_upgrade_row)

	_banner = UiKit.label("", 44)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_banner.offset_left = -400.0
	_banner.offset_right = 400.0
	_banner.offset_top = 120.0
	_banner.modulate.a = 0.0
	add_child(_banner)


func _column(parent: HBoxContainer, alignment: BoxContainer.AlignmentMode) -> VBoxContainer:
	var out := VBoxContainer.new()
	out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	out.alignment = alignment
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(out)
	return out


func _refresh_wave() -> void:
	_wave_label.text = format_wave(Game.wave, Game.goal)
	_left_label.text = format_enemies(Game.enemies_left)


func _on_wave_changed(_a: int, _b: int) -> void:
	_refresh_wave()


func _on_kills_changed(_kills: int) -> void:
	_refresh_wave()


func _on_score_changed(score: int) -> void:
	_score_label.text = format_score(score)


func _on_hull_changed(hull: int, max_hull: int) -> void:
	while _hull_row.get_child_count() > max_hull:
		var extra := _hull_row.get_child(_hull_row.get_child_count() - 1)
		_hull_row.remove_child(extra)
		extra.queue_free()
	while _hull_row.get_child_count() < max_hull:
		var pip := TextureRect.new()
		pip.custom_minimum_size = Vector2(16.0, 16.0)
		pip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hull_row.add_child(pip)
	for i in _hull_row.get_child_count():
		(_hull_row.get_child(i) as TextureRect).texture = PIP_FULL if i < hull else PIP_EMPTY


func _on_combo_changed(combo: int, multiplier: int) -> void:
	_combo_label.text = format_combo(combo, multiplier)
	if combo >= 2 and is_inside_tree():
		Fx.punch(_combo_label, 1.15, 0.12)


func _on_xp_changed(xp: int, needed: int, level: int) -> void:
	_xp_bar.value = float(xp) / float(maxi(needed, 1))
	_level_label.text = format_level(level)
