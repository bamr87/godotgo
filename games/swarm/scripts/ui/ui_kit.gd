class_name UiKit
extends RefCounted
## The few shared pieces Swarm's three UI layers are built from, so the HUD,
## the upgrade cards and the screens look like one game.
##
## Swarm's interface is built in code rather than laid out in scenes. Every
## piece is a couple of labels and bars whose content comes from the session,
## and code keeps the look in one place.

const INK := Color(0.05, 0.06, 0.11, 0.86)
const EDGE := Color(0.35, 0.75, 1.0, 0.9)
const TEXT := Color(0.92, 0.96, 1.0)
const DIM := Color(0.62, 0.7, 0.84)
const GOLD := Color(1.0, 0.86, 0.42)
const MINT := Color(0.5, 1.0, 0.75)
const ROSE := Color(1.0, 0.45, 0.55)


## A rounded, bordered panel background.
static func panel(fill: Color = INK, edge: Color = EDGE, border: int = 2) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(border)
	box.set_corner_radius_all(6)
	box.set_content_margin_all(12.0)
	return box


## A label with an outline, readable over anything the arena puts behind it.
static func label(text: String, size: int = 16, color: Color = TEXT) -> Label:
	var out := Label.new()
	out.text = text
	out.add_theme_font_size_override(&"font_size", size)
	out.add_theme_color_override(&"font_color", color)
	out.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.8))
	out.add_theme_constant_override(&"outline_size", 4)
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return out


## A thin progress bar from 0.0 to 1.0 with no percentage text.
static func bar(fill: Color, size: Vector2) -> ProgressBar:
	var out := ProgressBar.new()
	out.min_value = 0.0
	out.max_value = 1.0
	out.step = 0.0
	out.show_percentage = false
	out.custom_minimum_size = size
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.04, 0.05, 0.1, 0.8)
	back.border_color = Color(0.0, 0.0, 0.0, 0.9)
	back.set_border_width_all(1)
	back.set_corner_radius_all(3)
	var front := StyleBoxFlat.new()
	front.bg_color = fill
	front.set_corner_radius_all(3)
	out.add_theme_stylebox_override(&"background", back)
	out.add_theme_stylebox_override(&"fill", front)
	return out


## Makes [param control] fill its parent and let the mouse through.
static func fill_parent(control: Control) -> void:
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
