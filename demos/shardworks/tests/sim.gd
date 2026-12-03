# Plays Shardworks headless with a simple bot and reports the pacing:
#   godot --headless --path demos/shardworks --script res://tests/sim.gd -- [--minutes=60] [--cps=5] [--seed=1]
# The bot clicks the shard `cps` times a second, smashes broodlings when they're
# out, repairs cracked machines, takes contracts and flares, and buys whatever
# gives the most glass per second per glass spent. Exits 1 if a check fails.
extends SceneTree

const Economy := preload("res://scripts/economy.gd")


func _initialize() -> void:
	var minutes := 60.0
	var cps := 5.0
	var seed_value := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--minutes="):
			minutes = float(a.substr(10))
		elif a.begins_with("--cps="):
			cps = float(a.substr(6))
		elif a.begins_with("--seed="):
			seed_value = int(a.substr(7))
	var e := Economy.new(seed_value)
	var log := {"first": {}, "lines": []}
	e.toast.connect(func(t, k): if k in ["big", "bad"] and log.lines.size() < 400: log.lines.append("%7s  %s" % [Economy.fmt_time(e.time), t]))
	var dt := 0.05
	var click_every := 1.0 / cps if cps > 0.0 else INF
	var next_click := 0.0
	var fails := []
	var sealed_at := -1.0
	var report_at := 60.0
	print("  time     base g/s   click   machines  turrets  upgrades  cracked  surges kills  contracts")
	while e.time < minutes * 60.0:
		e.step(dt)
		if e.time >= next_click:
			next_click += click_every
			# the bot's attention: broodlings first, then repairs, then the shard
			if not e.crawlers.is_empty():
				e.hit_crawler(e.crawlers[0].id)
			else:
				var mended := false
				for m in Economy.MACHINES:
					if e.cracked[m.id] > 0:
						e.click_repair(m.id)
						mended = true
						break
				if not mended:
					e.click_shard()
			if not e.flare.is_empty():
				e.click_flare()
			if e.contract.get("state", "") == "offered":
				e.accept_contract()
		_shop(e)
		for m in Economy.MACHINES:
			if e.counts[m.id] > 0 and not log.first.has(m.id):
				log.first[m.id] = e.time
		if e.can_seal() and sealed_at < 0.0:
			sealed_at = e.time
		if e.time >= report_at:
			report_at += 300.0 if e.time > 600.0 else 60.0
			var cr := 0
			for m in Economy.MACHINES:
				cr += e.cracked[m.id]
			print("%7s  %10s  %7s  %8d  %7d  %8d  %7d  %6d %5d  %9d" % [Economy.fmt_time(e.time), Economy.fmt(e.base_gps()),
				Economy.fmt(e.click_value()), e.owned_total(), e.turrets, e.upgrades.size(), cr, e.stats.surges, e.stats.kills, e.stats.contracts])
	print("\nFirst of each machine:")
	for m in Economy.MACHINES:
		print("  %-18s %s" % [m.name, Economy.fmt_time(log.first[m.id]) if log.first.has(m.id) else "never"])
	print("Can seal the fracture at: %s" % (Economy.fmt_time(sealed_at) if sealed_at >= 0.0 else "not reached"))
	print("Lifetime %s glass; %d clicks, %d clean cuts, best combo %d, %d flares" % [Economy.fmt(e.lifetime),
		e.stats.clicks, e.stats.crits, e.stats.best_combo, e.stats.flares])
	print("\nEvents:")
	for l in log.lines.slice(0, 40):
		print(l)
	# Pacing checks: something new to buy early, and the run keeps moving.
	if not log.first.has("drone") or log.first.drone > 180.0:
		fails.append("first cutter drone after 3 minutes")
	if not log.first.has("kiln") or log.first.kiln > 900.0:
		fails.append("first resonance kiln after 15 minutes")
	if cps >= 4.0 and minutes >= 60.0 and sealed_at < 0.0:
		fails.append("could not seal the fracture within an hour of active play")
	# the save round-trips
	var e2 := Economy.new(2)
	e2.from_save(JSON.parse_string(JSON.stringify(e.to_save())))
	if absf(e2.base_gps() - e.base_gps()) > 1e-6 * maxf(e.base_gps(), 1.0):
		fails.append("save round trip changed glass/s: %f vs %f" % [e2.base_gps(), e.base_gps()])
	print("\n" + ("PASS" if fails.is_empty() else "FAIL: " + "; ".join(fails)))
	quit(0 if fails.is_empty() else 1)


## Greedy shopper: best glass/s per glass among machines; upgrades and turrets by simple rules.
func _shop(e) -> void:
	for guard in 20:
		for u in Economy.UPGRADES:
			if e.upgrade_visible(u) and e.glass >= float(u.cost) * 1.0:
				e.buy_upgrade(u.id)
		if e.turrets < e.stats.surges and e.turrets < 4 and e.glass >= e.turret_cost() and e.turret_cost() < e.base_gps() * 120.0 + 500.0:
			e.buy_turret()
		var best := ""
		var best_v := 0.0
		for m in Economy.MACHINES:
			if not e.unlocked(m.id):
				continue
			var gain: float = float(m.rate) * e.machine_mult(m.id)
			var v: float = gain / e.cost(m.id)
			if v > best_v:
				best_v = v
				best = m.id
		if best == "" or not e.buy(best):
			return
