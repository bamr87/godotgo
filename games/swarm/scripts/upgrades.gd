class_name Upgrades
extends RefCounted
## The upgrade catalogue: every card a level-up can offer, as data.
##
## An upgrade is a name, a line of text, a stack limit and a draw weight.
## What a stack actually does lives in [Loadout], which turns stack counts into
## numbers, so adding an upgrade is one entry here and one line of maths there.
## Nothing in this file touches a node.

const RAPID := &"rapid"
const POWER := &"power"
const SPLIT := &"split"
const PIERCE := &"pierce"
const BLAST := &"blast"
const CRIT := &"crit"
const VELOCITY := &"velocity"
const BLADES := &"blades"
const REAR := &"rear"
const NOVA := &"nova"
const MAGNET := &"magnet"
const THRUSTERS := &"thrusters"
const PLATING := &"plating"
const DASH := &"dash"
const REPAIR := &"repair"

## Stack limit used for [constant REPAIR], which is spent on the spot and so
## never fills up.
const UNLIMITED := 999

## Every upgrade in the order the HUD lists them. [code]max[/code] is the stack
## limit and [code]weight[/code] the relative chance of being drawn.
const CATALOG := {
	RAPID: {"title": "Rapid Fire", "text": "Fire 15% faster", "max": 5, "weight": 3.0},
	POWER: {"title": "Heavy Rounds", "text": "+1 damage per shot", "max": 5, "weight": 3.0},
	SPLIT: {"title": "Split Shot", "text": "+1 bullet in a wider fan", "max": 3, "weight": 2.5},
	PIERCE: {"title": "Piercing", "text": "Shots pass through +1 enemy", "max": 3, "weight": 2.0},
	BLAST: {"title": "Explosive Rounds", "text": "Hits burst in a radius", "max": 3, "weight": 2.0},
	CRIT: {"title": "Critical", "text": "+12% chance of triple damage", "max": 4, "weight": 2.0},
	VELOCITY: {"title": "Rail Coils", "text": "Shots fly 25% faster", "max": 3, "weight": 1.5},
	BLADES: {"title": "Orbit Blade", "text": "+1 blade circling the ship", "max": 3, "weight": 2.0},
	REAR: {"title": "Tail Gun", "text": "+1 shot fired behind you", "max": 2, "weight": 1.5},
	NOVA: {"title": "Pulse Nova", "text": "A shockwave every few seconds", "max": 3, "weight": 2.0},
	MAGNET: {"title": "Magnet", "text": "Pull shards in from further", "max": 3, "weight": 1.5},
	THRUSTERS: {"title": "Thrusters", "text": "Fly 12% faster", "max": 3, "weight": 2.0},
	PLATING: {"title": "Plating", "text": "+1 hull, and repair it", "max": 3, "weight": 2.0},
	DASH: {"title": "Phase Dash", "text": "Dash recharges 22% sooner", "max": 3, "weight": 1.5},
	REPAIR:
	{"title": "Field Repair", "text": "Restore 2 hull now", "max": UNLIMITED, "weight": 1.2},
}


## Every upgrade id, in catalogue order.
static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(CATALOG.keys())
	return out


## True when [param id] names an upgrade.
static func has(id: StringName) -> bool:
	return CATALOG.has(id)


## The card title for [param id], or an empty string for an unknown one.
static func title(id: StringName) -> String:
	return str(_field(id, "title", ""))


## The one-line description for [param id].
static func text(id: StringName) -> String:
	return str(_field(id, "text", ""))


## The most stacks of [param id] a loadout may hold. 0 for an unknown id.
static func max_stacks(id: StringName) -> int:
	return int(_field(id, "max", 0))


## Relative chance of [param id] being drawn against the others on offer.
static func weight(id: StringName) -> float:
	return float(_field(id, "weight", 0.0))


## True for an upgrade that is spent the moment it is chosen and never stacks.
static func is_instant(id: StringName) -> bool:
	return id == REPAIR


## Resource path of the icon drawn on the card and in the HUD.
static func icon_path(id: StringName) -> String:
	return "res://assets/textures/icons/%s.png" % id


static func _field(id: StringName, key: String, fallback: Variant) -> Variant:
	if not CATALOG.has(id):
		return fallback
	return (CATALOG[id] as Dictionary).get(key, fallback)
