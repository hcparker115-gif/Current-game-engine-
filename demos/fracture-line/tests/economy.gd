## Glass a full clear of each arena pays (no headshot bonus, no drops), against
## what the gear ladder costs. Run: godot --headless --path . --script res://tests/economy.gd
extends SceneTree

const Campaign := preload("res://scripts/campaign.gd")


func _initialize() -> void:
	var total := 0
	for diff in ["recruit", "sentinel", "veteran"]:
		total = 0
		var line := ""
		for li in Campaign.LEVELS.size():
			var L: Dictionary = Campaign.LEVELS[li]
			var g := 0
			var n := 0
			for w in range(1, int(L.waves) + 1):
				var plan := Campaign.wave_plan(li, w, diff, 7)
				n += plan.size()
				for k in plan:
					g += int(float(Campaign.ENEMIES[k].glass) * (1.0 + li * 0.25))
				g += int(40 * w * (1.0 + li * 0.5))
			total += g
			line += "  %s: %d Hive, %d glass (cum %d)\n" % [L.id, n, g, total]
		print("%s\n%s" % [diff, line])
	var ladder := 0
	for w in Campaign.WEAPONS:
		ladder += int(w.cost)
	print("all six guns: %d glass" % ladder)
	quit()
