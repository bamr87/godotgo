class_name SpriteSheet
extends RefCounted
## Builds [SpriteFrames] from a sprite sheet and the JSON data LibreSprite
## writes next to it ([code]--data --format json-array[/code]).
##
## Frames are found by filename, so the sheet's layout does not matter: the
## animation [code]walk_down[/code] with prefix [code]hero_down_[/code] takes
## every frame whose filename starts with that prefix, in sheet order.


## Frame rectangles keyed by filename, in the order the JSON lists them.
static func regions(json_path: String) -> Dictionary:
	var json := load(json_path) as JSON
	var out := {}
	if json == null:
		push_error("SpriteSheet: cannot load %s" % json_path)
		return out
	for entry: Dictionary in json.data.get("frames", []):
		var f: Dictionary = entry["frame"]
		out[String(entry["filename"])] = Rect2(f["x"], f["y"], f["w"], f["h"])
	return out


## One looping animation per entry of [param animations] (name to filename
## prefix), each at [param fps].
static func frames(
	json_path: String, texture: Texture2D, animations: Dictionary, fps := 6.0
) -> SpriteFrames:
	var sprite_frames := SpriteFrames.new()
	sprite_frames.remove_animation(&"default")
	var all := regions(json_path)
	for anim: String in animations:
		sprite_frames.add_animation(anim)
		sprite_frames.set_animation_speed(anim, fps)
		for filename: String in all:
			if filename.begins_with(animations[anim]):
				var atlas := AtlasTexture.new()
				atlas.atlas = texture
				atlas.region = all[filename]
				sprite_frames.add_frame(anim, atlas)
	return sprite_frames


## An [AnimatedSprite2D] playing [param animation] from [param sprite_frames].
static func sprite(sprite_frames: SpriteFrames, animation: StringName) -> AnimatedSprite2D:
	var node := AnimatedSprite2D.new()
	node.sprite_frames = sprite_frames
	node.animation = animation
	node.play()
	return node
