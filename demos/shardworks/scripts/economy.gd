## Shardworks: the whole game state and rules, with no nodes and no rendering.
## The 3D world and the HUD read from it and call into it; tests/sim.gd plays it
## headless at high speed to check the pacing.
##
## Positions are on the foundry floor, in metres: Vector2(x, z), the shard at the
## origin, the camera looking from +z.
class_name ShardEconomy
extends RefCounted

signal toast(text: String, kind: String)          # kind: info, good, bad, big
signal event(name: String, data: Dictionary)      # for sound and effects

const GROWTH := 1.15
## Glass this run before the fracture can be sealed. Commendations = sqrt(all-time glass / 5M).
const SEAL_AT := 5.0e7
const SAVE_VERSION := 1

## The machines, in unlock order. `rate` is glass per second for one of them.
const MACHINES := [
	{"id": "cutter", "name": "Hand cutter", "cost": 15.0, "rate": 0.3,
		"desc": "A bench, a saw, and a Sentinel apprentice who doesn't mind the noise."},
	{"id": "drone", "name": "Cutter drone", "cost": 120.0, "rate": 1.6,
		"desc": "Hovers over the shard and shaves glass off it all day."},
	{"id": "kiln", "name": "Resonance kiln", "cost": 1300.0, "rate": 9.0,
		"desc": "Sings the Hive out of the glass. What's left is clear."},
	{"id": "press", "name": "Glasswater press", "cost": 15000.0, "rate": 50.0,
		"desc": "Glasswater archipelago design. Presses offcuts into plates."},
	{"id": "loom", "name": "Hard-light loom", "cost": 200000.0, "rate": 280.0,
		"desc": "Weaves clear glass into hard-light: gate panels by the mile."},
	{"id": "forge", "name": "Beacon forge", "cost": 2.8e6, "rate": 1600.0,
		"desc": "Where Beacon lances are born. Hums loud enough to hear in the city."},
	{"id": "spire", "name": "Aegis spire", "cost": 4.0e7, "rate": 9500.0,
		"desc": "Pulls glass straight out of the fracture before it sets."},
]

## Where each machine stands: pads on a ring round the shard, leaving the front
## (towards the camera) open.
const PAD_RADIUS := 7.0
const TURRET_PADS := [Vector2(-3.6, 2.6), Vector2(3.6, 2.6), Vector2(-3.4, -3.2), Vector2(3.4, -3.2)]
const TURRET_BASE_COST := 400.0
const TURRET_GROWTH := 3.0

const UPGRADES := [
	# id, name, cost, what it does, when it shows
	{"id": "edge1", "name": "Tempered edge", "cost": 100.0, "desc": "Clicks cut twice as much.", "need": {"lifetime": 40.0}},
	{"id": "crit", "name": "Clean cut", "cost": 400.0, "desc": "1 click in 10 is a clean cut: x6 glass.", "need": {"lifetime": 200.0}},
	{"id": "edge2", "name": "Glass-cutter's grip", "cost": 2500.0, "desc": "Clicks cut twice as much again.", "need": {"cutter": 10}},
	{"id": "plating", "name": "Hardened plating", "cost": 3000.0, "desc": "Cracked machines need half the repair clicks.", "need": {"surges": 1}},
	{"id": "gauntlet", "name": "Beacon gauntlet", "cost": 6000.0, "desc": "Your clicks hit Hive twice as hard.", "need": {"surges": 2}},
	{"id": "tap1", "name": "Resonant tap", "cost": 8000.0, "desc": "Each click also cuts 2% of your glass per second.", "need": {"kiln": 1}},
	{"id": "contracts", "name": "Blue Guard charter", "cost": 25000.0, "desc": "Contract rewards are doubled.", "need": {"contracts": 1}},
	{"id": "sights", "name": "Lance sights", "cost": 80000.0, "desc": "Turrets fire twice as fast.", "need": {"turrets": 2}},
	{"id": "flares", "name": "Flare beacons", "cost": 150000.0, "desc": "Flares appear twice as often.", "need": {"flares": 1}},
	{"id": "edge3", "name": "Hard-light edge", "cost": 1.0e6, "desc": "Clicks cut three times as much.", "need": {"loom": 1}},
	{"id": "tap2", "name": "Deep tap", "cost": 2.5e7, "desc": "Each click cuts another 4% of your glass per second.", "need": {"forge": 1}},
	{"id": "crit2", "name": "Saint's eye", "cost": 6.0e7, "desc": "Clean cuts happen twice as often.", "need": {"forge": 3}},
]

const CONTRACTS := ["clicks", "stockpile", "hold"]
const MAX_CRAWLERS := 40

var rng := RandomNumberGenerator.new()

# --- persistent (saved) ---
var glass := 0.0
var lifetime := 0.0          # glass this run
var all_time := 0.0          # glass over every run
var commendations := 0
var seals := 0
var counts := {}             # machine id -> owned
var cracked := {}            # machine id -> cracked instances
var repair := {}             # machine id -> clicks into the current repair
var turrets := 0
var upgrades := {}           # id -> true
var stats := {"clicks": 0, "crits": 0, "surges": 0, "kills": 0, "contracts": 0, "flares": 0, "best_combo": 0}
var play_time := 0.0

# --- live ---
var time := 0.0
var combo := 0
var _last_click := -10.0
var crawlers: Array[Dictionary] = []   # {id, pos: Vector2, hp, max_hp, target: String, speed, hit: float}
var _next_id := 1
var surge_at := 0.0           # time the next surge starts (0 = not scheduled)
var surge_warn := false
var surge_left := 0           # crawlers still to come out in this surge
var _spawn_at := 0.0
var turret_cool: Array[float] = []
var turret_target: Array[int] = []    # crawler id each turret last fired at, for the beam
var flare := {}               # {pos: Vector3, ttl} when one is up
var flare_at := 0.0
var frenzy := 0.0             # seconds of x7 left
var rush := 0.0               # seconds of x2 left (contract reward)
var contract := {}            # offered or running contract
var contract_at := 0.0
var _milestones := {}


func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	for m in MACHINES:
		counts[m.id] = 0
		cracked[m.id] = 0
		repair[m.id] = 0
	_schedule()


func _schedule() -> void:
	surge_at = 0.0
	flare_at = time + rng.randf_range(50.0, 90.0)
	contract_at = time + rng.randf_range(70.0, 100.0)


# ------------------------------------------------------------------ numbers

static func machine(id: String) -> Dictionary:
	for m in MACHINES:
		if m.id == id:
			return m
	return {}


static func pad_pos(id: String) -> Vector2:
	var i := 0
	for m in MACHINES:
		if m.id == id:
			break
		i += 1
	# seven pads 40 degrees apart, from front left round the back to front right;
	# the front (towards the camera, +z) stays open
	var a := deg_to_rad(300.0 - i * 40.0)
	return Vector2(sin(a), cos(a)) * PAD_RADIUS


func prestige_mult() -> float:
	return 1.0 + 0.1 * commendations


func machine_mult(id: String) -> float:
	var n: int = counts[id]
	var m := 1.0
	if n >= 10:
		m *= 1.5
	if n >= 25:
		m *= 2.0
	if n >= 50:
		m *= 2.0
	if n >= 100:
		m *= 3.0
	return m


func machine_rate(id: String) -> float:
	var working: int = counts[id] - cracked[id]
	return maxf(working, 0) * float(machine(id).rate) * machine_mult(id)


func base_gps() -> float:
	var g := 0.0
	for m in MACHINES:
		g += machine_rate(m.id)
	return g * prestige_mult()


func gps() -> float:
	var g := base_gps()
	if frenzy > 0.0:
		g *= 7.0
	if rush > 0.0:
		g *= 2.0
	return g


func click_value() -> float:
	var v := 1.0
	if upgrades.has("edge1"):
		v *= 2.0
	if upgrades.has("edge2"):
		v *= 2.0
	if upgrades.has("edge3"):
		v *= 3.0
	var tap := 0.0
	if upgrades.has("tap1"):
		tap += 0.02
	if upgrades.has("tap2"):
		tap += 0.04
	v = v * prestige_mult() + tap * base_gps()
	if frenzy > 0.0:
		v *= 7.0
	return v * (1.0 + combo * 0.05)


func crit_chance() -> float:
	if not upgrades.has("crit"):
		return 0.0
	return 0.2 if upgrades.has("crit2") else 0.1


func cost(id: String, n := 1) -> float:
	var c := 0.0
	var owned: int = counts[id]
	for k in n:
		c += float(machine(id).cost) * pow(GROWTH, owned + k)
	return ceilf(c)


func turret_cost() -> float:
	return ceilf(TURRET_BASE_COST * pow(TURRET_GROWTH, turrets))


func unlocked(id: String) -> bool:
	# a machine shows once you own the one before it, or could nearly afford it
	var i := 0
	for m in MACHINES:
		if m.id == id:
			break
		i += 1
	if i == 0 or counts[id] > 0:
		return true
	return counts[MACHINES[i - 1].id] > 0 and lifetime >= float(MACHINES[i].cost) * 0.4


func upgrade_visible(u: Dictionary) -> bool:
	if upgrades.has(u.id):
		return false
	for k in u.need:
		var want: float = u.need[k]
		var have := 0.0
		if k == "lifetime":
			have = lifetime
		elif counts.has(k):
			have = counts[k]
		elif k == "turrets":
			have = turrets
		else:
			have = stats.get(k, 0)
		if have < want:
			return false
	return true


func seal_gain() -> int:
	return maxi(int(floorf(sqrt(all_time / 5.0e6))) - commendations, 0)


func can_seal() -> bool:
	return lifetime >= SEAL_AT and seal_gain() > 0


func owned_total() -> int:
	var n := 0
	for m in MACHINES:
		n += counts[m.id]
	return n


# ------------------------------------------------------------------ actions

func earn(v: float) -> void:
	glass += v
	lifetime += v
	all_time += v


## Click the shard. Returns {value, crit}.
func click_shard() -> Dictionary:
	if time - _last_click < 0.45:
		combo = mini(combo + 1, 20)
	else:
		combo = 0
	_last_click = time
	stats.best_combo = maxi(stats.best_combo, combo)
	var v := click_value()
	var crit := rng.randf() < crit_chance()
	if crit:
		v *= 6.0
		stats.crits += 1
	stats.clicks += 1
	earn(v)
	if contract.get("state", "") == "running" and contract.kind == "clicks":
		contract.progress += 1
	return {"value": v, "crit": crit}


func buy(id: String, n := 1) -> bool:
	var c := cost(id, n)
	if glass < c or not unlocked(id):
		return false
	glass -= c
	counts[id] += n
	event.emit("buy", {"id": id, "count": counts[id]})
	for step in [10, 25, 50, 100]:
		if counts[id] >= step and counts[id] - n < step:
			toast.emit("%s x%d: they work %s as fast" % [machine(id).name, step, {10: "half again", 25: "twice", 50: "twice", 100: "three times"}[step]], "good")
	return true


## How many of a machine the player can afford now (for "buy max").
func affordable(id: String) -> int:
	var n := 0
	while n < 500 and cost(id, n + 1) <= glass:
		n += 1
	return n


func buy_turret() -> bool:
	if turrets >= TURRET_PADS.size() or glass < turret_cost():
		return false
	glass -= turret_cost()
	turrets += 1
	_fit_turrets()
	event.emit("turret", {"index": turrets - 1})
	return true


func _fit_turrets() -> void:
	while turret_cool.size() < turrets:
		turret_cool.append(0.0)
		turret_target.append(0)


func buy_upgrade(id: String) -> bool:
	for u in UPGRADES:
		if u.id == id and upgrade_visible(u) and glass >= float(u.cost):
			glass -= float(u.cost)
			upgrades[id] = true
			event.emit("upgrade", {"id": id})
			return true
	return false


## Click a cracked machine. Returns true when it is mended.
func click_repair(id: String) -> bool:
	if cracked.get(id, 0) <= 0:
		return false
	repair[id] += 1
	var need := 4 if upgrades.has("plating") else 8
	if repair[id] >= need:
		repair[id] = 0
		cracked[id] -= 1
		event.emit("repaired", {"id": id})
		if cracked[id] == 0:
			toast.emit("%s is running again" % machine(id).name, "good")
		return true
	return false


func repair_need() -> int:
	return 4 if upgrades.has("plating") else 8


## Click a crawler. Returns true if it died.
func hit_crawler(cid: int, dmg := -1.0) -> bool:
	for i in crawlers.size():
		var c := crawlers[i]
		if c.id == cid:
			c.hp -= (2.0 if upgrades.has("gauntlet") else 1.0) if dmg < 0.0 else dmg
			c.hit = 0.15
			var away: Vector2 = c.pos.normalized()
			c.pos += away * 0.35   # knocked back towards the fracture
			if c.hp <= 0.0:
				_kill(i)
				return true
			event.emit("hit", {"id": cid})
			return false
	return false


func _kill(i: int) -> void:
	var c := crawlers[i]
	var reward := maxf(15.0, base_gps() * 3.0)
	earn(reward)
	stats.kills += 1
	crawlers.remove_at(i)
	event.emit("kill", {"id": c.id, "pos": c.pos, "reward": reward})
	if contract.get("state", "") == "running" and contract.kind == "hold":
		contract.progress += 1


func click_flare() -> Dictionary:
	if flare.is_empty():
		return {}
	var pos: Vector3 = flare.pos
	flare = {}
	stats.flares += 1
	var out := {"pos": pos}
	if rng.randf() < 0.55 or base_gps() < 5.0:
		var v := maxf(60.0, minf(glass * 0.12, base_gps() * 300.0) + base_gps() * 15.0)
		earn(v)
		out.kind = "lucky"
		out.value = v
		toast.emit("Lucky cut! +%s glass" % fmt(v), "big")
	else:
		frenzy = 20.0
		out.kind = "frenzy"
		toast.emit("Beacon frenzy! Everything x7 for 20 seconds", "big")
	event.emit("flare", out)
	return out


func accept_contract() -> void:
	if contract.get("state", "") != "offered":
		return
	contract.state = "running"
	contract.ttl = contract.time
	if contract.kind == "hold":
		_start_surge(true)
	event.emit("contract_start", {})


func seal() -> bool:
	if not can_seal():
		return false
	var gain := seal_gain()
	commendations += gain
	seals += 1
	glass = 0.0
	lifetime = 0.0
	for m in MACHINES:
		counts[m.id] = 0
		cracked[m.id] = 0
		repair[m.id] = 0
	turrets = 0
	turret_cool.clear()
	turret_target.clear()
	upgrades.clear()
	crawlers.clear()
	flare = {}
	frenzy = 0.0
	rush = 0.0
	contract = {}
	combo = 0
	_schedule()
	toast.emit("Fracture sealed. +%d commendations: everything +%d%%" % [gain, 10 * commendations], "big")
	event.emit("seal", {"gain": gain})
	return true


# ------------------------------------------------------------------ time

func step(dt: float) -> void:
	time += dt
	play_time += dt
	earn(gps() * dt)
	frenzy = maxf(frenzy - dt, 0.0)
	rush = maxf(rush - dt, 0.0)
	_step_surge(dt)
	_step_crawlers(dt)
	_step_turrets(dt)
	_step_flare(dt)
	_step_contract(dt)
	_check_milestones()


func _step_surge(dt: float) -> void:
	# surges start once the foundry has something to break
	if surge_at == 0.0 and owned_total() >= 3:
		surge_at = time + rng.randf_range(45.0, 60.0)
	if surge_at > 0.0 and not surge_warn and time >= surge_at - 6.0:
		surge_warn = true
		event.emit("surge_warning", {})
		toast.emit("The fracture is stirring. Broodlings in 6 seconds", "bad")
	if surge_at > 0.0 and time >= surge_at:
		_start_surge(false)
	if surge_left > 0 and time >= _spawn_at:
		_spawn()
		surge_left -= 1
		_spawn_at = time + rng.randf_range(0.35, 0.9)


func _start_surge(for_contract: bool) -> void:
	var size := 3 + int(floorf(log(maxf(base_gps(), 1.0)) / log(10.0) * 1.6))
	surge_left = mini(size + stats.surges / 3, 16)
	_spawn_at = time + (2.0 if for_contract else 0.0)
	surge_warn = false
	surge_at = time + rng.randf_range(75.0, 110.0)
	stats.surges += 1
	event.emit("surge", {"count": surge_left})


func _spawn() -> void:
	if crawlers.size() >= MAX_CRAWLERS:
		return
	var targets: Array[String] = []
	for m in MACHINES:
		if counts[m.id] - cracked[m.id] > 0:
			targets.append(m.id)
	if targets.is_empty():
		return
	var target: String = targets[rng.randi() % targets.size()]
	var dir := (pad_pos(target) + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))).normalized()
	var hp := 2.0 + floorf(log(maxf(base_gps(), 1.0)) / log(10.0))
	var grunt := rng.randf() < 0.25
	if grunt:
		hp *= 2.5
	crawlers.append({"id": _next_id, "pos": dir * 1.8, "hp": hp, "max_hp": hp, "target": target,
		"speed": rng.randf_range(0.9, 1.3) * (0.7 if grunt else 1.0), "hit": 0.0, "grunt": grunt})
	event.emit("spawn", {"id": _next_id})
	_next_id += 1


func _step_crawlers(dt: float) -> void:
	var i := crawlers.size() - 1
	while i >= 0:
		var c := crawlers[i]
		c.hit = maxf(c.hit - dt, 0.0)
		var goal := pad_pos(c.target)
		var to: Vector2 = goal - c.pos
		if counts[c.target] - cracked[c.target] <= 0:
			# its machine is already down: pick another, or burrow back
			var found := false
			for m in MACHINES:
				if counts[m.id] - cracked[m.id] > 0:
					c.target = m.id
					found = true
					break
			if not found:
				crawlers.remove_at(i)
				event.emit("burrow", {"id": c.id})
				i -= 1
				continue
		elif to.length() < 1.1:
			cracked[c.target] += 1
			event.emit("cracked", {"id": c.target, "crawler": c.id})
			toast.emit("A broodling cracked a %s. Click it to repair" % machine(c.target).name, "bad")
			if contract.get("state", "") == "running" and contract.kind == "hold":
				_fail_contract()
			crawlers.remove_at(i)
		else:
			c.pos += to.normalized() * c.speed * dt
		i -= 1


func _step_turrets(dt: float) -> void:
	_fit_turrets()
	var rate := 1.6 if not upgrades.has("sights") else 0.8
	for t in turrets:
		turret_cool[t] = maxf(turret_cool[t] - dt, 0.0)
		if turret_cool[t] > 0.0 or crawlers.is_empty():
			continue
		var tp: Vector2 = TURRET_PADS[t]
		var best := -1
		var bd := 9.0   # range
		for k in crawlers.size():
			var d: float = crawlers[k].pos.distance_to(tp)
			if d < bd:
				bd = d
				best = k
		if best >= 0:
			turret_cool[t] = rate
			var cid: int = crawlers[best].id
			turret_target[t] = cid
			event.emit("turret_fire", {"turret": t, "crawler": cid, "pos": crawlers[best].pos})
			hit_crawler(cid, 1.0)


func _step_flare(dt: float) -> void:
	if not flare.is_empty():
		flare.ttl -= dt
		if flare.ttl <= 0.0:
			flare = {}
			event.emit("flare_gone", {})
	elif time >= flare_at and owned_total() >= 1:
		var a := rng.randf_range(0.0, TAU)
		var r := rng.randf_range(3.0, 8.5)
		flare = {"pos": Vector3(sin(a) * r, rng.randf_range(1.8, 3.2), cos(a) * r * 0.7), "ttl": 12.0}
		var gap := rng.randf_range(70.0, 140.0)
		flare_at = time + (gap * 0.5 if upgrades.has("flares") else gap)
		event.emit("flare_up", {})


func _step_contract(dt: float) -> void:
	var st: String = contract.get("state", "")
	if st == "":
		if time >= contract_at and owned_total() >= 2:
			_offer()
	elif st == "offered":
		contract.offer -= dt
		if contract.offer <= 0.0:
			contract = {}
			contract_at = time + rng.randf_range(60.0, 90.0)
	elif st == "running":
		contract.ttl -= dt
		if contract.kind == "stockpile":
			contract.progress = lifetime - contract.start
		if contract.progress >= contract.goal:
			_complete_contract()
		elif contract.kind == "hold" and contract.ttl <= 0.0 and surge_left == 0 and crawlers.is_empty():
			_complete_contract()   # the whole surge dealt with
		elif contract.ttl <= 0.0 and contract.kind != "hold":
			_fail_contract()


func _offer() -> void:
	var kind: String = CONTRACTS[rng.randi() % CONTRACTS.size()]
	if kind == "hold" and owned_total() < 5:
		kind = "clicks"
	var c := {"kind": kind, "state": "offered", "offer": 25.0, "progress": 0.0, "start": 0.0}
	match kind:
		"clicks":
			c.goal = 70.0
			c.time = 25.0
			c.title = "Rush order: gate panels"
			c.text = "Blue Guard needs gate panels tonight. Click the shard 70 times in 25 seconds."
		"stockpile":
			c.goal = ceilf(maxf(base_gps() * 60.0 * 1.6, 300.0))
			c.time = 60.0
			c.title = "Lance glass for the Night company"
			c.text = "Cut %s glass in 60 seconds. The machines alone won't make it." % fmt(c.goal)
		"hold":
			c.goal = 1.0e9   # finished when the surge is over, not by a count
			c.time = 8.0
			c.title = "Hold the line"
			c.text = "A surge is coming up now. Don't let a single machine crack."
	contract = c
	event.emit("contract_offer", {})


func _complete_contract() -> void:
	var reward := maxf(150.0, base_gps() * 60.0) * (2.0 if upgrades.has("contracts") else 1.0)
	earn(reward)
	rush = 30.0
	stats.contracts += 1
	toast.emit("Contract done: +%s glass and a commission rush (x2 for 30 s)" % fmt(reward), "big")
	event.emit("contract_done", {"reward": reward})
	contract = {}
	contract_at = time + rng.randf_range(90.0, 140.0)


func _fail_contract() -> void:
	toast.emit("Contract lost: %s" % contract.title, "bad")
	event.emit("contract_failed", {})
	contract = {}
	contract_at = time + rng.randf_range(90.0, 140.0)


func _check_milestones() -> void:
	for pair in [[1e3, "A thousand glass. The apprentices are impressed."], [1e5, "A hundred thousand glass. Blue Guard knows your name."],
			[1e7, "Ten million glass. The city sleeps behind your gates."], [1e9, "A billion glass. The Hive is afraid of you."]]:
		var key := "life%d" % int(pair[0])
		if lifetime >= pair[0] and not _milestones.has(key):
			_milestones[key] = true
			toast.emit(pair[1], "good")
	if lifetime >= SEAL_AT and not _milestones.has("seal") and seal_gain() > 0:
		_milestones["seal"] = true
		toast.emit("You can seal the fracture now, for permanent commendations", "big")


# ------------------------------------------------------------------ save

func to_save() -> Dictionary:
	return {"glass": glass, "lifetime": lifetime, "all_time": all_time, "commendations": commendations,
		"seals": seals, "counts": counts.duplicate(), "cracked": cracked.duplicate(), "turrets": turrets,
		"upgrades": upgrades.keys(), "stats": stats.duplicate(), "play_time": play_time,
		"milestones": _milestones.keys(), "saved_at": Time.get_unix_time_from_system()}


## Load a save. Returns the glass earned while away (half rate, at most 8 hours).
func from_save(d: Dictionary) -> Dictionary:
	glass = float(d.get("glass", 0.0))
	lifetime = float(d.get("lifetime", 0.0))
	all_time = float(d.get("all_time", lifetime))
	commendations = int(d.get("commendations", 0))
	seals = int(d.get("seals", 0))
	var c: Dictionary = d.get("counts", {})
	var k: Dictionary = d.get("cracked", {})
	for m in MACHINES:
		counts[m.id] = int(c.get(m.id, 0))
		cracked[m.id] = clampi(int(k.get(m.id, 0)), 0, counts[m.id])
	turrets = clampi(int(d.get("turrets", 0)), 0, TURRET_PADS.size())
	_fit_turrets()
	upgrades.clear()
	for u in d.get("upgrades", []):
		upgrades[str(u)] = true
	var s: Dictionary = d.get("stats", {})
	for key in stats:
		stats[key] = int(s.get(key, stats[key]))
	play_time = float(d.get("play_time", 0.0))
	for m in d.get("milestones", []):
		_milestones[str(m)] = true
	var away := clampf(Time.get_unix_time_from_system() - float(d.get("saved_at", Time.get_unix_time_from_system())), 0.0, 8 * 3600.0)
	var earned := base_gps() * away * 0.5
	if earned > 0.0:
		earn(earned)
	return {"away": away, "earned": earned}


# ------------------------------------------------------------------ text

static func fmt(v: float) -> String:
	if v < 1000.0:
		return str(int(floorf(v))) if v >= 100.0 or v == floorf(v) else "%.1f" % v
	var names := ["", "k", "M", "B", "T", "Qa", "Qi"]
	var e := 0
	while v >= 1000.0 and e < names.size() - 1:
		v /= 1000.0
		e += 1
	return ("%.2f%s" if v < 10.0 else ("%.1f%s" if v < 100.0 else "%.0f%s")) % [v, names[e]]


static func fmt_time(s: float) -> String:
	s = maxf(s, 0.0)
	if s < 60.0:
		return "%ds" % int(s)
	if s < 3600.0:
		return "%dm %02ds" % [int(s / 60.0), int(s) % 60]
	return "%dh %02dm" % [int(s / 3600.0), int(s / 60.0) % 60]
