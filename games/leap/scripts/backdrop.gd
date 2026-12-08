class_name Backdrop
extends Node2D
## A level's sky and its parallax layers: clouds, far hills and near hills,
## each scrolling slower than the level in front of it.
##
## Everything is tinted from a [LevelThemes] palette, so the same three
## silhouettes are meadow hills in one level and cavern rock in the next.

const FAR := preload("res://assets/textures/bg_far.png")
const NEAR := preload("res://assets/textures/bg_near.png")
const CLOUDS := preload("res://assets/textures/bg_clouds.png")
## How much each silhouette is enlarged.
const SCALE := 3.0
## Layers from the back forward: name, texture, palette key, how fast it scrolls
## relative to the level, distance of its top from the top of the screen, and
## how fast it drifts on its own.
const LAYERS: Array[Dictionary] = [
	{
		"name": "Clouds",
		"texture": CLOUDS,
		"tint": "cloud",
		"scroll": 0.08,
		"top": 40.0,
		"drift": -6.0
	},
	{"name": "Far", "texture": FAR, "tint": "far", "scroll": 0.2, "top": 200.0, "drift": 0.0},
	{"name": "Near", "texture": NEAR, "tint": "near", "scroll": 0.42, "top": 268.0, "drift": 0.0},
]

var _sky: TextureRect
var _layers: Dictionary[String, Parallax2D] = {}


func _init() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "Sky"
	canvas.layer = -10
	add_child(canvas)
	_sky = TextureRect.new()
	_sky.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sky.stretch_mode = TextureRect.STRETCH_SCALE
	_sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_sky)
	for spec in LAYERS:
		var texture: Texture2D = spec["texture"]
		var layer := Parallax2D.new()
		layer.name = spec["name"]
		layer.z_index = -100
		layer.scroll_scale = Vector2(spec["scroll"], 0.0)
		layer.repeat_size = Vector2(texture.get_width() * SCALE, 0.0)
		layer.repeat_times = 4
		layer.autoscroll = Vector2(spec["drift"], 0.0)
		var sprite := Sprite2D.new()
		sprite.texture = texture
		sprite.centered = false
		sprite.scale = Vector2(SCALE, SCALE)
		sprite.position = Vector2(0.0, spec["top"])
		layer.add_child(sprite)
		add_child(layer)
		_layers[spec["name"]] = layer


## Recolours the sky and every layer from [param palette].
func apply(palette: Dictionary) -> void:
	var gradient := Gradient.new()
	gradient.set_color(0, palette.get("sky_top", Color.BLACK))
	gradient.set_color(1, palette.get("sky_bottom", Color.BLACK))
	var sky := GradientTexture2D.new()
	sky.gradient = gradient
	sky.fill_from = Vector2(0.0, 0.0)
	sky.fill_to = Vector2(0.0, 1.0)
	sky.width = 8
	sky.height = 128
	_sky.texture = sky
	for spec in LAYERS:
		_layers[spec["name"]].modulate = palette.get(spec["tint"], Color.WHITE)


## The colour layer [param layer_name] is tinted with.
func layer_tint(layer_name: String) -> Color:
	return _layers[layer_name].modulate if _layers.has(layer_name) else Color.WHITE
