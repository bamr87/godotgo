class_name Fx
extends RefCounted
## One-line visual feedback for 2D games: particle bursts, floating text, a
## scale punch and a colour flash.
##
## These are the four things every game here wants the moment something is hit,
## collected or cleared, and each is the same dozen lines wherever it is
## written. Every effect cleans up after itself, so a caller fires it and
## forgets it:
##
## [codeblock]
## Fx.burst(self, enemy.position, Color.ORANGE_RED)
## Fx.popup(self, enemy.position, "+100", Color.YELLOW)
## Fx.punch(score_label)
## Fx.flash(ship_sprite)
## [/codeblock]
##
## All four are static. [method burst] and [method popup] add a node to
## [param parent], which must be in the scene tree; [method punch] and
## [method flash] animate a node that already exists and always return it to
## where it started, however often they are retriggered.

## Brighter than white, so a flash lightens a sprite instead of leaving an
## already-white one unchanged.
const FLASH_COLOR := Color(2.6, 2.6, 2.6, 1.0)

const _META_REST_SCALE := &"_fx_rest_scale"
const _META_PUNCH_TWEEN := &"_fx_punch_tween"
const _META_REST_MODULATE := &"_fx_rest_modulate"
const _META_FLASH_TWEEN := &"_fx_flash_tween"


## Throws [param amount] square particles of [param color] outwards from
## [param at] (in [param parent]'s local space) and frees them when they have
## faded. Returns the emitter, or null when [param parent] is not in the tree.
static func burst(
	parent: Node,
	at: Vector2,
	color: Color,
	amount: int = 12,
	speed: float = 140.0,
	lifetime: float = 0.45,
	size: float = 3.0
) -> CPUParticles2D:
	if parent == null or not parent.is_inside_tree() or amount <= 0:
		return null
	var particles := CPUParticles2D.new()
	particles.position = at
	particles.amount = amount
	particles.lifetime = maxf(lifetime, 0.05)
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.direction = Vector2.ZERO
	particles.spread = 180.0
	particles.gravity = Vector2.ZERO
	particles.initial_velocity_min = speed * 0.35
	particles.initial_velocity_max = speed
	particles.damping_min = speed * 0.9
	particles.damping_max = speed * 1.6
	particles.scale_amount_min = size * 0.6
	particles.scale_amount_max = size
	particles.color = color
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	particles.color_ramp = fade
	parent.add_child(particles)
	particles.emitting = true
	_free_later(particles, particles.lifetime + 0.2)
	return particles


## Shows [param text] at [param at], drifting up by [param rise] pixels while it
## fades over [param lifetime] seconds, then frees it. The label is centred on
## the point. Returns it, or null when [param parent] is not in the tree.
static func popup(
	parent: Node,
	at: Vector2,
	text: String,
	color: Color = Color.WHITE,
	rise: float = 28.0,
	lifetime: float = 0.7,
	font_size: int = 16
) -> Label:
	if parent == null or not parent.is_inside_tree():
		return null
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.modulate = color
	label.z_index = 100
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_constant_override(&"outline_size", 4)
	label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	parent.add_child(label)
	label.reset_size()
	label.position = at - label.size * 0.5
	var seconds := maxf(lifetime, 0.05)
	var tween := label.create_tween()
	tween.set_parallel(true)
	(
		tween
		. tween_property(label, ^"position:y", label.position.y - rise, seconds)
		. set_trans(Tween.TRANS_CUBIC)
		. set_ease(Tween.EASE_OUT)
	)
	tween.tween_property(label, ^"modulate:a", 0.0, seconds * 0.5).set_delay(seconds * 0.5)
	tween.chain().tween_callback(label.queue_free)
	return label


## Snaps [param node] to [param amount] times its resting scale and eases it
## back over [param duration] seconds. [param node] is a [Node2D] or a
## [Control]. Retriggering mid-punch restarts from the resting scale, so a
## rapid series cannot ratchet the node larger. Returns the tween, or null when
## the node is not in the tree or has no scale.
static func punch(node: Node, amount: float = 1.3, duration: float = 0.18) -> Tween:
	if node == null or not node.is_inside_tree() or not (&"scale" in node):
		return null
	_kill_tween(node, _META_PUNCH_TWEEN)
	if not node.has_meta(_META_REST_SCALE):
		node.set_meta(_META_REST_SCALE, node.get(&"scale"))
	var rest: Vector2 = node.get_meta(_META_REST_SCALE)
	node.set(&"scale", rest * amount)
	var tween := node.create_tween()
	(
		tween
		. tween_property(node, ^"scale", rest, maxf(duration, 0.01))
		. set_trans(Tween.TRANS_BACK)
		. set_ease(Tween.EASE_OUT)
	)
	node.set_meta(_META_PUNCH_TWEEN, tween)
	return tween


## Tints [param node] with [param color] and fades back to its resting modulate
## over [param duration] seconds: the "this was hit" flash. Returns the tween,
## or null when the node is not in the tree.
static func flash(node: CanvasItem, color: Color = FLASH_COLOR, duration: float = 0.12) -> Tween:
	if node == null or not node.is_inside_tree():
		return null
	_kill_tween(node, _META_FLASH_TWEEN)
	if not node.has_meta(_META_REST_MODULATE):
		node.set_meta(_META_REST_MODULATE, node.modulate)
	var rest: Color = node.get_meta(_META_REST_MODULATE)
	node.modulate = color
	var tween := node.create_tween()
	tween.tween_property(node, ^"modulate", rest, maxf(duration, 0.01))
	node.set_meta(_META_FLASH_TWEEN, tween)
	return tween


static func _kill_tween(node: Node, key: StringName) -> void:
	if not node.has_meta(key):
		return
	var running: Variant = node.get_meta(key)
	if running is Tween and (running as Tween).is_valid():
		(running as Tween).kill()


# Connected straight to the node's own method rather than through a lambda: a
# connection to a freed object is dropped silently, where a lambda that captured
# it reports an error when the timer fires after the parent has gone.
static func _free_later(node: Node, seconds: float) -> void:
	node.get_tree().create_timer(seconds).timeout.connect(node.queue_free)
