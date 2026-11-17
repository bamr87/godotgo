class_name UpgradeCards
extends CanvasLayer
## The level-up screen: three upgrade cards over a dimmed arena.
##
## It opens when the session offers upgrades and closes when one is chosen.
## The round is already paused by then (the session did that), so this layer
## only has to show the cards and report the pick: a click, the keys 1 to 3,
## or the focus keys and accept, which is also how a gamepad chooses.
##
## Cards ignore input for [constant ARM_DELAY] after they appear. The fire
## button and "pick this card" are the same button, and a player who was
## shooting when the level landed should not lose the choice to a stray click.

## Seconds after opening before a card can be picked.
const ARM_DELAY := 0.35
const CARD_SIZE := Vector2(210.0, 230.0)
## Opaque, so the fight behind a card cannot be mistaken for its picture.
const CARD_FILL := Color(0.05, 0.06, 0.11, 1.0)

var _dim: ColorRect
var _heading: Label
var _row: HBoxContainer
var _cards: Array[Button] = []
var _opened_at := 0


func _ready() -> void:
	_build()
	visible = false
	Game.upgrades_offered.connect(_on_upgrades_offered)
	Game.upgrade_chosen.connect(_on_upgrade_chosen)
	Game.state_changed.connect(_on_state_changed)
	if Game.is_choosing():
		_open(Game.choices)


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event.is_pressed() or event.is_echo():
		return
	var key := event as InputEventKey
	if key == null:
		return
	var index := key.physical_keycode - KEY_1
	if index >= 0 and index < _cards.size():
		get_viewport().set_input_as_handled()
		choose(index)


## True while cards are on screen.
func is_open() -> bool:
	return visible


## True once the cards have been up long enough to be picked.
func is_armed() -> bool:
	return visible and Time.get_ticks_msec() - _opened_at >= int(ARM_DELAY * 1000.0)


## How many cards are showing.
func card_count() -> int:
	return _cards.size()


## The title on the card at [param index], or an empty string.
func card_title(index: int) -> String:
	if index < 0 or index >= _cards.size():
		return ""
	return str(_cards[index].get_meta(&"title", ""))


## Picks the card at [param index]. Returns false when the cards are closed,
## not yet armed, or the index is out of range.
func choose(index: int) -> bool:
	if not is_armed():
		return false
	return Game.choose_upgrade(index)


## Lets the cards be picked at once. For tests and tools, which do not click
## by accident.
func arm_now() -> void:
	_opened_at = Time.get_ticks_msec() - int(ARM_DELAY * 1000.0) - 1


func _build() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.01, 0.02, 0.06, 0.66)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 18)
	centre.add_child(column)
	_heading = UiKit.label("LEVEL UP", 34, UiKit.MINT)
	_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_heading)
	_row = HBoxContainer.new()
	_row.add_theme_constant_override(&"separation", 16)
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(_row)
	var hint := UiKit.label(
		"Click a card, press 1 - 3, or pick with the stick and A", 13, UiKit.DIM
	)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(hint)


func _open(choices: Array[StringName]) -> void:
	for card in _cards:
		_row.remove_child(card)
		card.queue_free()
	_cards.clear()
	for i in choices.size():
		var card := _make_card(i, choices[i])
		_row.add_child(card)
		_cards.append(card)
	_heading.text = "LEVEL %d" % Game.level
	_opened_at = Time.get_ticks_msec()
	visible = true
	if not _cards.is_empty():
		_cards[0].grab_focus()


func _make_card(index: int, id: StringName) -> Button:
	var card := Button.new()
	card.custom_minimum_size = CARD_SIZE
	card.focus_mode = Control.FOCUS_ALL
	card.set_meta(&"title", Upgrades.title(id))
	card.add_theme_stylebox_override(&"normal", UiKit.panel(CARD_FILL, Color(0.3, 0.4, 0.6), 2))
	card.add_theme_stylebox_override(
		&"hover", UiKit.panel(Color(0.1, 0.14, 0.24, 1.0), UiKit.EDGE, 3)
	)
	card.add_theme_stylebox_override(
		&"focus", UiKit.panel(Color(0.1, 0.14, 0.24, 0.0), UiKit.GOLD, 3)
	)
	card.add_theme_stylebox_override(
		&"pressed", UiKit.panel(Color(0.16, 0.22, 0.36, 1.0), UiKit.GOLD, 3)
	)
	card.pressed.connect(choose.bind(index))

	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 8)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(column)
	column.add_child(UiKit.label(str(index + 1), 13, UiKit.DIM))
	var icon := TextureRect.new()
	icon.texture = load(Upgrades.icon_path(id))
	icon.custom_minimum_size = Vector2(72.0, 72.0)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(icon)
	var title := UiKit.label(Upgrades.title(id), 18, UiKit.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var body := UiKit.label(Upgrades.text(id), 13)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(CARD_SIZE.x - 30.0, 0.0)
	column.add_child(body)
	var rank := UiKit.label(_rank_text(id), 12, UiKit.MINT)
	rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(rank)
	return card


func _rank_text(id: StringName) -> String:
	if Upgrades.is_instant(id):
		return "INSTANT"
	var held := Game.loadout.stacks(id)
	if held == 0:
		return "NEW"
	return "RANK %d  >  %d" % [held, held + 1]


func _on_upgrades_offered(choices: Array[StringName]) -> void:
	_open(choices)


func _on_upgrade_chosen(_id: StringName) -> void:
	if not Game.is_choosing():
		visible = false


func _on_state_changed(_state: Session.State) -> void:
	if not Game.is_choosing():
		visible = false
