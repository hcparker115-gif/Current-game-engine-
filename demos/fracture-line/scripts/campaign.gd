## Fracture Line: every number in the game (weapons, gear, enemies, levels,
## waves) and the player's progress through the campaign. No nodes.
class_name FLCampaign
extends RefCounted

const SAVE_VERSION := 1

## The gear ladder. Each weapon must be bought in order: owning one unlocks the next.
## dmg is per bullet (per pellet for the Breacher, per beam tick for the Javelin); rate is shots
## (or beam ticks) per second. fan: pellets spread sideways in a flat fan. beam: hold to keep a
## piercing beam on after `charge` seconds; each tick costs one unit of charge from the mag.
const WEAPONS := [
	{"id": "revolver", "name": "Service revolver", "cost": 0, "dmg": 42.0, "rate": 2.6, "mag": 6, "reserve": -1,
		"reload": 1.5, "spread": 0.25, "auto": false, "pellets": 1, "head": 2.5, "kick": 3.2,
		"desc": "Six rounds and a Sentinel's patience. Every cadet starts here."},
	{"id": "breacher", "name": "Breacher shotgun", "cost": 700, "dmg": 15.0, "rate": 1.3, "mag": 6, "reserve": 36,
		"reload": 2.0, "spread": 5.5, "fan": true, "auto": false, "pellets": 9, "head": 1.5, "kick": 5.0,
		"desc": "Blue Guard door-kicker. Each charge throws a wide fan of nine hard-light pulses; swap the cassette when it runs dry."},
	{"id": "storm", "name": "Swift SMG", "cost": 1600, "dmg": 15.0, "rate": 13.0, "mag": 36, "reserve": 288,
		"reload": 1.7, "spread": 2.0, "auto": true, "pellets": 1, "head": 1.8, "kick": 0.8,
		"desc": "Storm company issue. A rapid-pulse projector: sprays, but it never stops."},
	{"id": "rifle", "name": "Longwatch line rifle", "cost": 3200, "dmg": 30.0, "rate": 8.5, "mag": 30, "reserve": 240,
		"reload": 2.0, "spread": 0.8, "auto": true, "pellets": 1, "head": 2.2, "kick": 1.1,
		"desc": "The backbone of a Sentinel line. Accurate at any range."},
	{"id": "lance", "name": "Javelin beam emitter", "cost": 5000, "dmg": 21.0, "rate": 10.0, "mag": 60, "reserve": 320,
		"reload": 2.2, "spread": 0.0, "auto": true, "pellets": 1, "head": 1.5, "kick": 0.4, "pierce": true,
		"beam": true, "charge": 0.3,
		"desc": "Hold to keep a hard-light beam on. It goes through everything in a line until the pod runs dry."},
	{"id": "minigun", "name": "Bastion minigun", "cost": 9000, "dmg": 22.0, "rate": 24.0, "mag": 300, "reserve": 600,
		"reload": 4.0, "spread": 2.6, "auto": true, "pellets": 1, "head": 1.6, "kick": 0.5, "spin": 0.65, "slow": 0.7,
		"desc": "Six lenses singing at once. Spins up, slows you down, and ends arguments."},
]
const MAX_TIER := 3   # Mk II, III, IV

## The Riftward, the hard-light sword every Sentinel carries (always owned; not on the gun ladder).
## Swing times are seconds; `hit` is when in the swing the blade connects. cone is the half-angle
## (degrees) in front of the player a target has to be in. stagger is seconds of stagger on a hit.
const MELEE_ID := "riftward"
const MELEE := {
	"name": "Riftward",
	"light": [
		{"dmg": 34.0, "reach": 2.4, "cost": 6.0, "time": 0.4, "hit": 0.13, "cone": 55.0, "targets": 1, "stagger": 0.3},
		{"dmg": 38.0, "reach": 2.4, "cost": 6.0, "time": 0.4, "hit": 0.13, "cone": 55.0, "targets": 1, "stagger": 0.3},
		{"dmg": 52.0, "reach": 2.4, "cost": 6.0, "time": 0.6, "hit": 0.2, "cone": 75.0, "targets": 3, "stagger": 0.45},   # finisher: cleaves
	],
	"combo_window": 0.5,     # seconds after a swing ends in which the next light continues the combo
	"heavy": {"dmg": 92.0, "reach": 2.7, "cost": 24.0, "windup": 0.55, "time": 0.95, "cone": 50.0, "targets": 1, "stagger": 0.6,
		"seam_stagger": 2.0},    # x normal stagger against an exposed armour seam
	"phase": {"dmg": 76.0, "reach": 2.4, "cost": 8.0, "window": 0.35, "lunge": 0.8, "time": 0.4, "hit": 0.1, "cone": 60.0,
		"targets": 1, "stagger": 0.45, "refund": 12.0},
	"seam_mark": 3.0,        # Seam Breaker: seconds a Phase Cut's mark lasts
	"seam_bonus": 0.25,      # Seam Breaker: extra damage on the heavy that consumes it
	"deploy": 0.32,          # seconds for the blade to form
}
## The dodge roll and stamina.
const STAMINA := {"max": 100.0, "regen": 25.0, "delay": 0.75}
const ROLL := {"distance": 3.0, "time": 0.55, "cost": 22.0, "cooldown": 0.25, "evade": [0.08, 0.28], "perfect": [0.08, 0.16],
	"buffer": 0.15}

## Weapon levels: every kill gives the gun that made it XP (the enemy's glass value). Each level
## adds 5% damage, 3% fire rate, 5% magazine and takes 3% off the reload, on top of the Mk tier.
const MAX_LEVEL := 10

const GEAR := [
	{"id": "plating", "name": "Hard-light plating", "max": 4, "cost": 600, "desc": "+25 max health per level."},
	{"id": "capacitor", "name": "Pulse capacitor", "max": 2, "cost": 900, "desc": "Your hard-light pulse recharges 25% faster per level."},
	{"id": "satchel", "name": "Ammo satchel", "max": 2, "cost": 800, "desc": "+50% reserve ammo per level."},
	{"id": "medic", "name": "Field medic kit", "max": 2, "cost": 1000, "desc": "Health comes back twice as fast, and sooner."},
	{"id": "seam_breaker", "name": "Seam Breaker", "max": 1, "cost": 1500,
		"desc": "Riftward perk. A Phase Cut marks the first enemy it hits for 3 s; your next heavy on it deals +25% and spends the mark."},
]

const ENEMIES := {
	"broodling": {"name": "Broodling", "hp": 25.0, "speed": 7.2, "dmg": 6.0, "reach": 1.3, "size": 0.55, "glass": 10,
		"color": Color("7a5aa0")},
	"grunt": {"name": "Grunt", "hp": 75.0, "speed": 4.3, "dmg": 10.0, "reach": 1.7, "size": 1.0, "glass": 20,
		"color": Color("5b3a7a")},
	"runner": {"name": "Runner", "hp": 45.0, "speed": 8.6, "dmg": 8.0, "reach": 1.6, "size": 0.85, "glass": 25,
		"color": Color("8f4dd6")},
	"spitter": {"name": "Spitter", "hp": 60.0, "speed": 3.6, "dmg": 10.0, "reach": 16.0, "size": 0.95, "glass": 35,
		"color": Color("b36cff"), "ranged": true},
	"bulwark": {"name": "Bulwark", "hp": 480.0, "speed": 2.7, "dmg": 28.0, "reach": 2.1, "size": 1.7, "glass": 90,
		"color": Color("3a2450")},
	"apex": {"name": "The Apex", "hp": 7000.0, "speed": 5.2, "dmg": 40.0, "reach": 3.2, "size": 3.0, "glass": 1500,
		"color": Color("2a1440"), "boss": true},
}

## Four arenas. `mix` is the share of each enemy type in a wave's budget.
const LEVELS := [
	{"id": "depot", "name": "Greendale Supply Depot", "waves": 8, "sky": Color("0a0f1e"), "fog": Color("141c30"), "lamp": Color("ffae55"),
		"blurb": "Greendale's converted farm freight yard, after dark. The Hive is coming up through the loading yard.",
		"mix": {"broodling": 0.45, "grunt": 0.4, "runner": 0.15}},
	{"id": "docks", "name": "Greendale River Dock", "waves": 8, "sky": Color("141b26"), "fog": Color("4a525d"), "lamp": Color("ffb35c"),
		"blurb": "Greendale's river landing below the broken bridge: warehouse lamps, a grounded barge, and the Hive coming up out of cold grey water.",
		"mix": {"broodling": 0.3, "grunt": 0.35, "runner": 0.2, "spitter": 0.15}},
	{"id": "foundry", "name": "Cinder Forge", "waves": 9, "sky": Color("100818"), "fog": Color("3a2234"), "lamp": Color("ff7a2a"),
		"blurb": "A ruined Sentinel forge. The great furnace still breathes, and the Hive has come up through the brick.",
		"mix": {"broodling": 0.25, "grunt": 0.3, "runner": 0.2, "spitter": 0.15, "bulwark": 0.1}},
	{"id": "heart", "name": "Crystal Wasteland", "waves": 10, "sky": Color("23232e"), "fog": Color("5e5868"), "lamp": Color("b36cff"),
		"blurb": "Collapsed ground overtaken by memory-glass, under the Memory Spire. Every fracture meets here. Seal it, and the Hive has nowhere to come from.",
		"mix": {"broodling": 0.25, "grunt": 0.25, "runner": 0.2, "spitter": 0.15, "bulwark": 0.15}, "boss_wave": 10},
]

const DIFFICULTY := {
	"recruit": {"name": "Recruit", "hp": 0.75, "dmg": 0.6, "count": 0.8},
	"sentinel": {"name": "Sentinel", "hp": 1.0, "dmg": 1.0, "count": 1.0},
	"veteran": {"name": "Veteran", "hp": 1.35, "dmg": 1.5, "count": 1.25},
}

# --- progress (saved) ---
var glass := 0
var unlocked_level := 0          # highest level index you can start
var owned := {"revolver": 0}     # weapon id -> tier (0 = base)
var xp := {}                     # weapon id -> total XP earned with it
var gear := {}                   # gear id -> level
var best := {}                   # level id -> best wave reached
var completed := {}              # level id -> true
var kills := 0
var play_time := 0.0


static func weapon(id: String) -> Dictionary:
	for w in WEAPONS:
		if w.id == id:
			return w
	return {}


static func weapon_index(id: String) -> int:
	for i in WEAPONS.size():
		if WEAPONS[i].id == id:
			return i
	return -1


## A weapon's numbers at its current tier: Mk II, III, IV each add 25% damage,
## 20% magazine and take 10% off the reload.
func stats(id: String) -> Dictionary:
	var w: Dictionary = weapon(id).duplicate()
	var t: int = owned.get(id, 0)
	w.tier = t
	w.dmg = float(w.dmg) * (1.0 + 0.25 * t)
	w.mag = int(round(float(w.mag) * (1.0 + 0.2 * t)))
	w.reload = float(w.reload) * (1.0 - 0.1 * t)
	var lv := level_of(id) - 1
	w.level = lv + 1
	w.dmg = float(w.dmg) * (1.0 + 0.05 * lv)
	w.rate = float(w.rate) * (1.0 + 0.03 * lv)
	w.mag = int(round(float(w.mag) * (1.0 + 0.05 * lv)))
	w.reload = float(w.reload) * (1.0 - 0.03 * lv)
	if int(w.reserve) > 0:
		w.reserve = int(float(w.reserve) * (1.0 + 0.2 * t) * (1.0 + 0.5 * gear.get("satchel", 0)))
	return w


## XP needed to go from `lv` to lv + 1.
static func xp_step(lv: int) -> int:
	return 100 + 80 * lv


## Total XP at which a gun reaches `lv` (level 1 is 0).
static func xp_for(lv: int) -> int:
	var total := 0
	for l in range(1, lv):
		total += xp_step(l)
	return total


func level_of(id: String) -> int:
	var x: int = xp.get(id, 0)
	var lv := 1
	while lv < MAX_LEVEL and x >= xp_for(lv + 1):
		lv += 1
	return lv


## 0..1 progress towards the next level (1 at the cap).
func level_progress(id: String) -> float:
	var lv := level_of(id)
	if lv >= MAX_LEVEL:
		return 1.0
	return float(int(xp.get(id, 0)) - xp_for(lv)) / float(xp_step(lv))


## Credit a kill to a gun. Returns the new level if it went up, else 0.
func add_xp(id: String, amount: int) -> int:
	if not owned.has(id) and id != MELEE_ID:
		return 0
	var before := level_of(id)
	xp[id] = int(xp.get(id, 0)) + amount
	var after := level_of(id)
	return after if after > before else 0


## One Riftward move at the sword's level (+5% damage a level, like the guns).
func melee_move(kind: String, i := 0) -> Dictionary:
	var m: Dictionary = (MELEE.light[i] if kind == "light" else MELEE[kind]).duplicate()
	m.dmg = float(m.dmg) * (1.0 + 0.05 * (level_of(MELEE_ID) - 1))
	return m


static func tier_name(t: int) -> String:
	return ["Mk I", "Mk II", "Mk III", "Mk IV"][clampi(t, 0, 3)]


func buy_cost(id: String) -> int:
	return int(weapon(id).cost)


func upgrade_cost(id: String) -> int:
	var base: int = maxi(int(weapon(id).cost), 400)
	return int(base * 0.6 * (owned.get(id, 0) + 1))


func can_buy(id: String) -> bool:
	var i := weapon_index(id)
	return not owned.has(id) and i > 0 and owned.has(WEAPONS[i - 1].id) and glass >= buy_cost(id)


func next_weapon() -> String:
	for w in WEAPONS:
		if not owned.has(w.id):
			return w.id
	return ""


func buy(id: String) -> bool:
	if not can_buy(id):
		return false
	glass -= buy_cost(id)
	owned[id] = 0
	return true


func upgrade(id: String) -> bool:
	if not owned.has(id) or owned[id] >= MAX_TIER or glass < upgrade_cost(id):
		return false
	glass -= upgrade_cost(id)
	owned[id] += 1
	return true


static func gear_def(id: String) -> Dictionary:
	for g in GEAR:
		if g.id == id:
			return g
	return {}


func gear_cost(id: String) -> int:
	return int(gear_def(id).cost) * int(pow(2, gear.get(id, 0)))


func buy_gear(id: String) -> bool:
	var g := gear_def(id)
	if gear.get(id, 0) >= int(g.max) or glass < gear_cost(id):
		return false
	glass -= gear_cost(id)
	gear[id] = gear.get(id, 0) + 1
	return true


func max_health() -> float:
	return 100.0 + 25.0 * gear.get("plating", 0)


func pulse_cooldown() -> float:
	return 18.0 * pow(0.75, gear.get("capacitor", 0))


## The enemies in one wave, in spawn order. Deterministic for a given seed.
## Whether wave_plan can ever put enemy kind `k` in a wave of `level` (broodlings are also summoned).
static func can_appear(level: int, k: String) -> bool:
	var L: Dictionary = LEVELS[level]
	return k == "broodling" or L.mix.has(k) or (k == "bulwark" and level > 0) or (k == "apex" and L.has("boss_wave"))


static func wave_plan(level: int, wave: int, difficulty: String, seed_value: int) -> Array[String]:
	var L: Dictionary = LEVELS[level]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + level * 1000 + wave
	var budget := (6.0 + 5.0 * wave) * (1.0 + 0.35 * level) * float(DIFFICULTY[difficulty].count)
	var out: Array[String] = []
	var weights: Dictionary = L.mix
	var cost := {"broodling": 0.5, "grunt": 1.0, "runner": 1.0, "spitter": 1.5, "bulwark": 4.0}
	var spent := 0.0
	while spent < budget:
		var r := rng.randf()
		var pick := "grunt"
		for k in weights:
			r -= float(weights[k])
			if r <= 0.0:
				pick = k
				break
		# bulwarks and spitters only from the third wave; runners from the second
		if (pick == "bulwark" or pick == "spitter") and wave < 3:
			pick = "grunt"
		if pick == "runner" and wave < 2:
			pick = "broodling"
		if pick == "broodling":
			for k in 3:
				out.append("broodling")
		else:
			out.append(pick)
		spent += float(cost[pick]) * (3.0 if pick == "broodling" else 1.0)
	if L.has("boss_wave") and wave == int(L.boss_wave):
		out.insert(mini(6, out.size()), "apex")
	elif wave == int(L.waves) and level > 0:
		# a final wave ends with a Bulwark escort, so it lands as a climax
		for k in level + 1:
			out.append("bulwark")
	return out


# ------------------------------------------------------------------ save

func to_save() -> Dictionary:
	return {"glass": glass, "unlocked_level": unlocked_level, "owned": owned.duplicate(), "xp": xp.duplicate(), "gear": gear.duplicate(),
		"best": best.duplicate(), "completed": completed.keys(), "kills": kills, "play_time": play_time}


func from_save(d: Dictionary) -> void:
	glass = int(d.get("glass", 0))
	unlocked_level = clampi(int(d.get("unlocked_level", 0)), 0, LEVELS.size() - 1)
	owned = {"revolver": 0}
	var o: Dictionary = d.get("owned", {})
	for k in o:
		if weapon_index(str(k)) >= 0:
			owned[str(k)] = clampi(int(o[k]), 0, MAX_TIER)
	xp = {}
	var x: Dictionary = d.get("xp", {})
	for k in x:
		if owned.has(str(k)) or str(k) == MELEE_ID:
			xp[str(k)] = maxi(int(x[k]), 0)
	gear = {}
	var g: Dictionary = d.get("gear", {})
	for k in g:
		if not gear_def(str(k)).is_empty():
			gear[str(k)] = clampi(int(g[k]), 0, int(gear_def(str(k)).max))
	best = {}
	var b: Dictionary = d.get("best", {})
	for k in b:
		best[str(k)] = int(b[k])
	completed = {}
	for k in d.get("completed", []):
		completed[str(k)] = true
	kills = int(d.get("kills", 0))
	play_time = float(d.get("play_time", 0.0))
