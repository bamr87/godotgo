class_name EnemyStats
extends Resource
## Everything that makes one enemy kind different from another, as data.
##
## Swarm ships nine instances in [code]resources/[/code]: seven rank-and-file
## kinds that share [code]scenes/enemy.tscn[/code] and two bosses that share
## [code]scenes/boss.tscn[/code]. A kind is a sprite, a body, a set of numbers
## and a [member behaviour] name; [Enemy] builds its [StateMachine] from that
## name. Keeping the difference in a resource is what lets [WavePlanner]
## compose a wave from kind names alone, with no scene in sight.

## How a kind fights. [Enemy] reads this once, when it builds its states.
const BEHAVIOUR_CHASE := &"chase"
## Stalks to [member preferred_range], winds up, then lunges in a straight line.
const BEHAVIOUR_LUNGE := &"lunge"
## Holds [member preferred_range] and fires [EnemyBullet]s.
const BEHAVIOUR_RANGED := &"ranged"
## Chases, then lights a fuse and blows up, hurting everything nearby.
const BEHAVIOUR_BOMB := &"bomb"
## A boss: phases keyed off [member phase_thresholds]. Needs [Boss].
const BEHAVIOUR_BOSS := &"boss"

## Identifier used by [WavePlanner]. Must be unique across the roster.
@export var kind: StringName = &"drone"
## Name shown on a boss's health bar.
@export var display_name := ""
## One of the BEHAVIOUR constants.
@export var behaviour: StringName = BEHAVIOUR_CHASE
## Sprite strip drawn for this kind: [member frames] cells side by side.
@export var texture: Texture2D
## Animation cells in [member texture].
@export_range(1, 8, 1) var frames := 2
## True for a sprite drawn facing right that should turn to face its heading.
@export var turns_to_face := false
## Colour of the burst this kind dies in.
@export var tint := Color(1.0, 0.5, 0.5)
## Body radius in pixels. Drives the collision circle, so bullets hit the shape
## the player actually sees.
@export_range(3.0, 80.0, 1.0) var radius := 9.0
## Health. A base bullet removes 1.
@export_range(1, 2000, 1) var max_health := 2
## Top speed in pixels per second.
@export_range(0.0, 800.0, 5.0) var speed := 130.0
## Steering acceleration in pixels per second squared. Low values read as
## momentum, which is how a brute feels heavy without being unfair.
@export_range(10.0, 4000.0, 10.0) var acceleration := 600.0
## Distance to the ship at which the enemy stops chasing and starts hitting.
@export_range(4.0, 200.0, 1.0) var attack_range := 22.0
## Hull points removed per landed hit.
@export_range(0, 5, 1) var attack_damage := 1
## Seconds between landed hits while in range.
@export_range(0.1, 5.0, 0.05) var attack_cooldown := 0.9
## Seconds the spawn ring telegraphs before the enemy becomes solid and
## dangerous. Without it enemies could materialise on top of the ship.
@export_range(0.0, 3.0, 0.05) var spawn_time := 0.7
## Base score for a kill, before the combo multiplier.
@export_range(0, 5000, 5) var score_value := 25
## Experience its shards are worth in total.
@export_range(0, 100, 1) var xp_value := 1

@export_group("Ranged and lunge")
## Distance a ranged kind tries to hold, and the distance inside which a
## lunging kind starts its wind-up.
@export_range(20.0, 600.0, 5.0) var preferred_range := 200.0
## Seconds of telegraph before a lunge or a shot.
@export_range(0.05, 3.0, 0.05) var windup_time := 0.5
## Speed of the lunge itself.
@export_range(50.0, 1500.0, 10.0) var lunge_speed := 520.0
## Seconds a lunge lasts.
@export_range(0.05, 2.0, 0.05) var lunge_time := 0.45
## Seconds spent recovering after a lunge, when the kind is easy to punish.
@export_range(0.0, 3.0, 0.05) var recover_time := 0.6
## Seconds between a ranged kind's shots.
@export_range(0.1, 10.0, 0.05) var shot_cooldown := 1.8
## Speed of the bullets a ranged kind or a boss fires.
@export_range(40.0, 800.0, 5.0) var shot_speed := 210.0

@export_group("Bomb and split")
## Seconds between a bomb lighting its fuse and going off.
@export_range(0.05, 3.0, 0.05) var fuse_time := 0.55
## Reach of the explosion. 0 for a kind that does not explode.
@export_range(0.0, 300.0, 1.0) var blast_radius := 0.0
## Health the explosion removes from other enemies caught in it.
@export_range(0, 50, 1) var blast_damage := 0
## Kind spawned when this one dies, or an empty name for none.
@export var split_into: StringName = &""
## How many of [member split_into] appear.
@export_range(0, 8, 1) var split_count := 0

@export_group("Boss")
## Health fractions at which a boss moves to its next phase, highest first.
## Two entries make a three-phase boss.
@export var phase_thresholds := PackedFloat32Array()
