class_name Parallax
extends Node2D
## A layered scrolling background. Give it layers from farthest to nearest and
## it builds a [Parallax2D] for each, tiled without seams and repeated often
## enough to cover the view at the widest zoom the camera uses.
##
## Godot's [Parallax2D] does the scrolling. What it leaves to every game is the
## arithmetic, and a mistake there shows as a gap at the edge of the screen,
## the one place nobody looks while testing. The repeat size has to be the
## texture's size times its scale exactly, or a seam opens between copies.
##
## And the default of one extra copy covers the view only while the texture is
## at least a view wide and the camera is not zoomed out. [Parallax2D] wraps a
## layer to within one tile of the view's corner, and the renderer draws the
## [member Parallax2D.repeat_times] copies unevenly: half of them, rounded up,
## ahead of the original and the rest behind it. A narrower texture or a wider
## view needs more, and [method copies_needed] works out how many.
##
## [codeblock]
## var parallax := Parallax.new()
## parallax.layers = [
##     ParallaxLayerSpec.new(preload("res://assets/textures/stars.png"), Vector2(0.05, 0.0)),
##     ParallaxLayerSpec.new(preload("res://assets/textures/hills.png"), Vector2(0.5, 0.1)),
## ]
## add_child(parallax)   # the layers are built in _ready
## [/codeblock]
##
## Put it in the world rather than under a [CanvasLayer], so the camera reaches
## it, and ahead of the level in the tree, so it draws behind. The layers follow
## whichever [Camera2D] is current. With no camera they stay where they are and
## only [member ParallaxLayerSpec.autoscroll] moves them, which is enough for a
## drifting starfield behind a fixed arena.
##
## Leave this node and its ancestors at the world origin, neither scaled nor
## rotated. [Parallax2D] places a layer relative to its parent, so a transform
## here moves the drawn copies off the view the count was made for and can
## leave a strip at its edge uncovered. An offset is safe only when an ancestor
## at that same offset clips the layers to its own rect.

## The layers, farthest first; each one draws over the one before it. Changes
## made after the node is ready take effect at the next [method build].
@export var layers: Array[ParallaxLayerSpec] = []
## The view every layer must cover, in pixels. Zero uses the viewport's visible
## size, and keeps up with it if the window is resized. A change takes effect
## at once, in place.
@export var view_size := Vector2.ZERO:
	set(value):
		view_size = value
		_recount()
## The farthest the camera zooms out, as a [member Camera2D.zoom] value: 0.5
## shows twice as much of the world. Layers carry enough copies to cover that
## view. Zooming in needs nothing extra. Values below 0.01 are read as 0.01. A
## change takes effect at once, in place.
@export_range(0.05, 1.0, 0.05) var min_zoom := 1.0:
	set(value):
		min_zoom = value
		_recount()

var _built: Array[Parallax2D] = []
var _built_specs: Array[ParallaxLayerSpec] = []


func _enter_tree() -> void:
	var viewport := get_viewport()
	if not viewport.size_changed.is_connected(_refit):
		viewport.size_changed.connect(_refit)
	# A node moved into another viewport may now have a different view to cover.
	_refit()


func _exit_tree() -> void:
	var viewport := get_viewport()
	if viewport.size_changed.is_connected(_refit):
		viewport.size_changed.disconnect(_refit)


func _ready() -> void:
	build()


## The [member Parallax2D.repeat_times] that a tile [param tile] pixels across
## needs so that a view [param view] pixels across, at camera zoom
## [param zoom], never shows a gap. Returns 0 when there is nothing to tile.
##
## Two facts about the engine, both measured against Godot 4.7, decide it.
## [Parallax2D] wraps the original to within one tile [i]before[/i] the view's
## [i]unzoomed[/i] corner, whatever the zoom. And with [code]n[/code] copies
## the renderer draws [code]ceil(n / 2)[/code] ahead of the original and
## [code]floor(n / 2)[/code] behind it, not [code]n[/code] each side. So the
## copies ahead have to reach the far edge of the widest view, the copies
## behind have to reach back to its near edge when it is zoomed out, and the
## answer is the smallest [code]n[/code] that splits that way: 1 for a tile a
## view wide at zoom 1, 3 for a tile half a view wide, 19 for a tenth.
##
## Each copy is another draw (per axis, so a layer repeating both ways costs
## [code](n + 1)²[/code]), so draw a small texture at a larger
## [member ParallaxLayerSpec.scale] rather than tiling it dozens of times.
static func copies_needed(tile: float, view: float, zoom: float = 1.0) -> int:
	if tile <= 0.0:
		return 0
	var half := maxf(view, 0.0) * 0.5
	var inverse := 1.0 / maxf(zoom, 0.01)
	# The tolerance keeps an exact fit (a 960 px tile on a 960 px view) at one
	# tile instead of rounding a hair of float error up to two.
	var ahead := ceili(half * (1.0 + inverse) / tile - 0.0001)
	var behind := maxi(ceili(half * (inverse - 1.0) / tile - 0.0001), 0)
	return maxi(1, maxi(2 * ahead - 1, 2 * behind))


## Builds a [Parallax2D] for every entry in [member layers], replacing any built
## before, and returns them farthest first. A spec with no texture is skipped
## and has no layer.
func build() -> Array[Parallax2D]:
	for layer in _built:
		if is_instance_valid(layer):
			remove_child(layer)
			layer.queue_free()
	_built.clear()
	_built_specs.clear()
	for spec in layers:
		_build_layer(spec)
	return built_layers()


## Adds [param spec] above the existing layers and returns its node. Returns
## null when the spec has no texture, or when this node is not ready yet: the
## spec is then built with the rest in [method _ready].
func add_layer(spec: ParallaxLayerSpec) -> Parallax2D:
	layers.append(spec)
	if not is_node_ready():
		return null
	return _build_layer(spec)


## The layers built so far, farthest first. The array is a copy.
func built_layers() -> Array[Parallax2D]:
	return _built.duplicate()


## The spec a built layer came from, or null for a node this did not build.
func spec_of(layer: Parallax2D) -> ParallaxLayerSpec:
	var index := _built.find(layer)
	return _built_specs[index] if index >= 0 else null


## The view the layers cover: [member view_size] when it is set, otherwise the
## viewport's visible size, or the project's configured window size before this
## node is in a tree.
func cover_size() -> Vector2:
	if view_size.x > 0.0 and view_size.y > 0.0:
		return view_size
	if is_inside_tree():
		return get_viewport_rect().size
	return Vector2(
		float(ProjectSettings.get_setting("display/window/size/viewport_width", 1152)),
		float(ProjectSettings.get_setting("display/window/size/viewport_height", 648))
	)


## The [member Parallax2D.repeat_times] that [param spec] needs to cover
## [method cover_size] at [member min_zoom]: the larger of the counts for the
## axes it repeats along, and 1 when it repeats along neither.
func copies_for(spec: ParallaxLayerSpec) -> int:
	var tile := spec.repeat_size()
	var cover := cover_size()
	return maxi(
		1, maxi(copies_needed(tile.x, cover.x, min_zoom), copies_needed(tile.y, cover.y, min_zoom))
	)


func _build_layer(spec: ParallaxLayerSpec) -> Parallax2D:
	if spec == null or spec.texture == null:
		return null
	var layer := Parallax2D.new()
	layer.name = spec.resource_name if spec.resource_name != "" else "Layer%d" % _built.size()
	layer.scroll_scale = spec.scroll_scale
	layer.autoscroll = spec.autoscroll
	layer.scroll_offset = spec.offset
	layer.repeat_size = spec.repeat_size()
	layer.repeat_times = copies_for(spec)
	layer.modulate = spec.modulate

	# Not centred: Parallax2D wraps the node's origin, so the texture has to start
	# there for the copy count to cover what it promises.
	var sprite := Sprite2D.new()
	sprite.name = "Sprite"
	sprite.texture = spec.texture
	sprite.centered = false
	sprite.scale = spec.scale
	layer.add_child(sprite)

	if spec.has_fill():
		var fill := ColorRect.new()
		fill.name = "Fill"
		fill.color = spec.fill_below
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(fill)
		_size_fill(fill, spec)

	add_child(layer, true)
	_built.append(layer)
	_built_specs.append(spec)
	return layer


# One tile wide, so the copies join up, and a whole view tall at the widest
# zoom, so it reaches the bottom of the screen from anywhere the art can be.
func _size_fill(fill: ColorRect, spec: ParallaxLayerSpec) -> void:
	var tile := spec.tile_size()
	fill.position = Vector2(0.0, tile.y)
	fill.size = Vector2(tile.x, ceilf(cover_size().y / maxf(min_zoom, 0.01)))


# The viewport changed size, which matters only while the layers cover it.
func _refit() -> void:
	if view_size.x > 0.0 and view_size.y > 0.0:
		return
	_recount()


# Recounts the copies and stretches the fills in place rather than rebuilding,
# so drifting layers keep their place. Does nothing before the first build.
func _recount() -> void:
	for index in _built.size():
		var layer := _built[index]
		if not is_instance_valid(layer):
			continue
		var spec := _built_specs[index]
		layer.repeat_times = copies_for(spec)
		var fill := layer.get_node_or_null(^"Fill") as ColorRect
		if fill != null:
			_size_fill(fill, spec)
