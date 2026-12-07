class_name ParallaxLayerSpec
extends Resource
## One layer of a [Parallax] background: what it shows, how far away it is,
## and whether it drifts on its own.
##
## A layer is data, so a background can live in a scene file, in a
## [code].tres[/code], or be built in code:
##
## [codeblock]
## var hills := ParallaxLayerSpec.new(preload("res://assets/textures/hills.png"), Vector2(0.5, 0.1))
## hills.offset = Vector2(0, 260)
## hills.fill_below = Color("161a2a")
## [/codeblock]
##
## Set [member Resource.resource_name] to name the layer's node, which makes a
## scene tree or a failing test easier to read.

## The image to tile. A spec with no texture builds no layer.
@export var texture: Texture2D
## How far the layer moves for each pixel the camera moves, per axis. 0 pins it
## to the screen, 1 moves it with the world, and anything between reads as
## distance: about 0.1 for far mountains, 0.5 for near hills. Above 1 is a
## foreground that passes in front of the world faster than it.
@export var scroll_scale := Vector2(0.5, 0.5)
## Pixels per second the layer drifts by itself, with or without a camera:
## clouds, stars, fog. Drift only along an axis that repeats: along one that
## does not, the layer drifts away and never comes back.
@export var autoscroll := Vector2.ZERO
## Where the texture's top-left corner sits while the camera's view starts at
## the world origin. Along an axis that repeats it only shifts where the copies
## fall; along one that does not, it places the layer on screen.
@export var offset := Vector2.ZERO
## The drawn size of one texture pixel. A small texture drawn at 2 or 3 stays
## crisp under nearest filtering and keeps the generated file small.
@export var scale := Vector2.ONE
## Tints the whole layer, the [member fill_below] included.
@export var modulate := Color.WHITE
## Tile the texture horizontally. Almost every layer wants this.
@export var repeat_x := true
## Tile vertically as well, for a starfield or a pattern that fills the view
## rather than a horizon.
@export var repeat_y := false
## Colour drawn under the texture for a full view height, so a horizon layer
## never shows its bottom edge when the camera looks lower than the art
## reaches. Usually the colour of the art's bottom row. Fully transparent draws
## nothing, and a layer that repeats vertically has no bottom to fill.
@export var fill_below := Color(0.0, 0.0, 0.0, 0.0)


func _init(
	image: Texture2D = null, scroll: Vector2 = Vector2(0.5, 0.5), drift: Vector2 = Vector2.ZERO
) -> void:
	texture = image
	scroll_scale = scroll
	autoscroll = drift


## The size of one copy on screen: the texture's size times [member scale].
## Zero without a texture.
func tile_size() -> Vector2:
	if texture == null:
		return Vector2.ZERO
	return texture.get_size() * scale


## The distance between copies on each axis, as [member Parallax2D.repeat_size]
## takes it: the tile size along an axis that repeats and zero along one that
## does not. Anything else opens a seam or overlaps the copies.
func repeat_size() -> Vector2:
	var tile := tile_size()
	return Vector2(tile.x if repeat_x else 0.0, tile.y if repeat_y else 0.0)


## True when [member fill_below] will draw: it is not transparent, there is a
## texture to fill under, and the layer has a bottom edge.
func has_fill() -> bool:
	return fill_below.a > 0.0 and texture != null and not repeat_y
