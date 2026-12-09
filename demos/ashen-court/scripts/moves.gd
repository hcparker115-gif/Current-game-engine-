# Ashen Court's rules as data: the hero's moveset, the enemy types and the waves. Gameplay code reads
# these; the looks (stand-ins now, forged characters later) only follow the timings.
# Times are seconds; distances metres; arcs degrees (full width, centred on the facing).
class_name Moves
extends RefCounted

const HERO := {
	"health": 100.0, "stamina": 100.0,
	"stamina_regen": 32.0, "stamina_delay": 0.6,      # per second, after this long without spending
	"walk": 4.2, "run": 6.4, "sprint_cost": 14.0,      # sprint drains stamina per second
	"turn_rate": 12.0,                                 # radians per second toward the move direction
	"flasks": 3, "flask_heal": 50.0, "flask_time": 0.9,
	"block_reduction": 0.8, "block_stamina_per_damage": 0.6, "block_arc": 140.0,
	"parry_window": 0.18,                              # after raising the shield
	"hurt_stun": 0.35, "invulnerable_after_hurt": 0.7,   # long enough that two attackers can't chain
}

## A swing: wind-up, active (hits land), recovery. The next light attack can be queued from the start of
## the active phase; it starts when this one's cancel point is reached.
const ATTACKS := {
	"light1": {"windup": 0.13, "active": 0.10, "recovery": 0.30, "cancel": 0.12, "damage": 18.0, "reach": 2.1, "arc": 110.0, "stamina": 12.0, "lunge": 1.1, "poise": 10.0, "next": "light2"},
	"light2": {"windup": 0.11, "active": 0.10, "recovery": 0.32, "cancel": 0.12, "damage": 20.0, "reach": 2.1, "arc": 110.0, "stamina": 12.0, "lunge": 1.1, "poise": 10.0, "next": "light3"},
	"light3": {"windup": 0.20, "active": 0.12, "recovery": 0.48, "cancel": 0.30, "damage": 32.0, "reach": 2.3, "arc": 150.0, "stamina": 16.0, "lunge": 1.6, "poise": 35.0, "next": ""},
	"heavy": {"windup": 0.42, "active": 0.14, "recovery": 0.55, "cancel": 0.40, "damage": 46.0, "reach": 2.4, "arc": 130.0, "stamina": 28.0, "lunge": 1.4, "poise": 60.0, "next": ""},
	"riposte": {"windup": 0.10, "active": 0.12, "recovery": 0.40, "cancel": 0.30, "damage": 70.0, "reach": 2.2, "arc": 90.0, "stamina": 0.0, "lunge": 0.8, "poise": 100.0, "next": ""},
}

const DODGE := {"time": 0.46, "distance": 4.2, "iframes": [0.04, 0.36], "stamina": 20.0}

## Enemy types. poise: damage within a short window that staggers them. attack: one telegraphed blow.
const ENEMIES := {
	"skeleton": {
		"name": "Skeleton warrior", "health": 60.0, "speed": 3.3, "radius": 0.35, "height": 1.8, "poise": 20.0,
		"attack": {"windup": 0.6, "active": 0.12, "recovery": 0.7, "damage": 11.0, "reach": 1.9, "arc": 90.0, "lunge": 0.8},
		"stagger": 0.7, "score": 10,
	},
	"ghoul": {
		"name": "Ghoul", "health": 38.0, "speed": 5.2, "radius": 0.32, "height": 1.5, "poise": 12.0,
		"attack": {"windup": 0.38, "active": 0.10, "recovery": 0.55, "damage": 7.0, "reach": 2.4, "arc": 80.0, "lunge": 2.2},
		"stagger": 0.55, "score": 8,
	},
	"brute": {
		"name": "Grave brute", "health": 190.0, "speed": 2.5, "radius": 0.6, "height": 2.3, "poise": 70.0,
		"attack": {"windup": 1.0, "active": 0.16, "recovery": 1.0, "damage": 24.0, "reach": 2.7, "arc": 120.0, "lunge": 0.6},
		"stagger": 1.1, "score": 40,
	},
}

## At most this many enemies may be winding up or striking at the hero at once; the rest circle.
const MAX_ATTACKERS := 2

## Waves: [type, count] groups, entering through the gates in turn. Rest between waves; a flask is
## restored after each.
const WAVES := [
	[["skeleton", 3]],
	[["skeleton", 3], ["ghoul", 2]],
	[["ghoul", 5]],
	[["skeleton", 4], ["brute", 1]],
	[["skeleton", 3], ["ghoul", 4]],
	[["brute", 2], ["skeleton", 3], ["ghoul", 2]],
]
const WAVE_REST := 7.0
const SPAWN_GAP := 0.9            # seconds between enemies entering
