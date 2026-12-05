class_name UiKit
extends RefCounted
## The look every Cascade panel shares, built in code: one [Theme] plus a few
## helpers for the controls the HUD and the menus are made of.
##
## Nothing here is a scene. The HUD and the menus build themselves from these
## helpers, so the whole interface is a few hundred lines of text that can be
## read, diffed and tested, and there is no .tscn to drift out of step with the
## scripts that drive it.

## Text colours.
const TEXT := Color(0.93, 0.94, 0.98)
const DIM := Color(0.62, 0.66, 0.8)
const GOLD := Color(0.98, 0.82, 0.33)
const GOOD := Color(0.5, 0.9, 0.58)
const BAD := Color(1.0, 0.5, 0.5)
const COOL := Color(0.62, 0.86, 1.0)
## Panel colours.
const PANEL := Color(0.07, 0.08, 0.15, 0.94)
const CARD := Color(0.12, 0.14, 0.24, 0.9)
const BORDER := Color(0.34, 0.4, 0.66)
const ACCENT := Color(0.36, 0.56, 0.98)

const STAR_FULL: Texture2D = preload("res://assets/textures/star_full.png")
const STAR_EMPTY: Texture2D = preload("res://assets/textures/star_empty.png")
const LOCK: Texture2D = preload("res://assets/textures/lock.png")


## A flat rounded box in [param fill], outlined in [param outline].
static func box(fill: Color, outline: Color, radius: int = 8, border: int = 2) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = outline
	style.set_border_width_all(border)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(10.0)
	return style


## The theme every panel uses: button states a keyboard or gamepad focus can be
## seen on, progress bars, and the default text colour.
static func theme() -> Theme:
	var made := Theme.new()
	made.default_font_size = 16
	made.set_color(&"font_color", &"Label", TEXT)
	made.set_stylebox(&"panel", &"PanelContainer", box(PANEL, BORDER, 10))
	made.set_stylebox(&"normal", &"Button", box(Color(0.16, 0.19, 0.33), BORDER, 7))
	made.set_stylebox(&"hover", &"Button", box(Color(0.22, 0.27, 0.46), ACCENT, 7))
	made.set_stylebox(&"pressed", &"Button", box(Color(0.12, 0.14, 0.26), ACCENT, 7))
	made.set_stylebox(
		&"disabled", &"Button", box(Color(0.1, 0.11, 0.17), Color(0.2, 0.22, 0.32), 7)
	)
	made.set_stylebox(&"focus", &"Button", box(Color(0, 0, 0, 0), GOLD, 7, 3))
	made.set_color(&"font_color", &"Button", TEXT)
	made.set_color(&"font_hover_color", &"Button", Color.WHITE)
	made.set_color(&"font_focus_color", &"Button", Color.WHITE)
	made.set_color(&"font_disabled_color", &"Button", Color(0.4, 0.43, 0.55))
	var track := box(Color(0.05, 0.06, 0.11), Color(0.2, 0.23, 0.38), 5, 1)
	track.set_content_margin_all(0.0)
	var fill := box(ACCENT, ACCENT, 5, 0)
	fill.set_content_margin_all(0.0)
	made.set_stylebox(&"background", &"ProgressBar", track)
	made.set_stylebox(&"fill", &"ProgressBar", fill)
	return made


## A label with its size and colour set.
static func label(text: String, font_size: int = 16, colour: Color = TEXT) -> Label:
	var made := Label.new()
	made.text = text
	made.add_theme_font_size_override(&"font_size", font_size)
	made.add_theme_color_override(&"font_color", colour)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


## A button wide enough to hit with a thumb.
static func button(text: String, min_width: float = 180.0) -> Button:
	var made := Button.new()
	made.text = text
	made.custom_minimum_size = Vector2(min_width, 36.0)
	return made


## A bar with no percentage printed on it.
static func bar(height: float = 10.0) -> ProgressBar:
	var made := ProgressBar.new()
	made.show_percentage = false
	made.custom_minimum_size = Vector2(0.0, height)
	made.max_value = 1.0
	made.step = 0.0
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


## A card: a tinted box holding a column of controls.
static func card(children: Array[Control]) -> PanelContainer:
	var made := PanelContainer.new()
	var style := box(CARD, Color(0.22, 0.26, 0.42), 7, 1)
	style.set_content_margin_all(7.0)
	made.add_theme_stylebox_override(&"panel", style)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 2)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made.add_child(column)
	for child: Control in children:
		column.add_child(child)
	return made


## A row of three stars, [param earned] of them lit, each [param pixels] across.
static func star_row(earned: int, pixels: float = 32.0) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 3:
		var star := TextureRect.new()
		star.texture = STAR_FULL if i < earned else STAR_EMPTY
		star.custom_minimum_size = Vector2(pixels, pixels)
		star.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		star.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		star.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		star.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(star)
	return row


## Relights an existing [method star_row].
static func set_stars(row: HBoxContainer, earned: int) -> void:
	for i in row.get_child_count():
		var star := row.get_child(i) as TextureRect
		if star != null:
			star.texture = STAR_FULL if i < earned else STAR_EMPTY
