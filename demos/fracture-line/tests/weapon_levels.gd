## Weapon levels: XP thresholds, the stat bonus, the cap, and the save round trip.
## Run: godot --headless --path . --script res://tests/weapon_levels.gd
extends SceneTree

const Campaign := preload("res://scripts/campaign.gd")


func _initialize() -> void:
	var c := Campaign.new()
	var bad := 0
	var base: Dictionary = c.stats("revolver")
	bad += _check("starts at Lv 1", c.level_of("revolver") == 1 and int(base.level) == 1)
	bad += _check("179 XP is still Lv 1", c.add_xp("revolver", 179) == 0 and c.level_of("revolver") == 1)
	bad += _check("180 XP levels up to 2", c.add_xp("revolver", 1) == 2)
	var s2: Dictionary = c.stats("revolver")
	bad += _check("Lv 2 adds 5% damage", is_equal_approx(float(s2.dmg), float(base.dmg) * 1.05))
	bad += _check("Lv 2 fires 3% faster", is_equal_approx(float(s2.rate), float(base.rate) * 1.03))
	bad += _check("unowned guns get no XP", c.add_xp("storm", 500) == 0 and not c.xp.has("storm"))
	c.add_xp("revolver", 100000)
	bad += _check("capped at Lv 10", c.level_of("revolver") == Campaign.MAX_LEVEL and c.level_progress("revolver") == 1.0)
	var d := Campaign.new()
	d.from_save(c.to_save())
	bad += _check("levels survive a save", d.level_of("revolver") == Campaign.MAX_LEVEL)
	var old := Campaign.new()
	old.from_save({"glass": 5, "owned": {"revolver": 1}})
	bad += _check("old saves load at Lv 1", old.level_of("revolver") == 1)
	print("weapon levels: %d failed; Lv 10 at %d XP" % [bad, Campaign.xp_for(Campaign.MAX_LEVEL)])
	quit(1 if bad > 0 else 0)


func _check(what: String, ok: bool) -> int:
	print("  [%s] %s" % ["PASS" if ok else "FAIL", what])
	return 0 if ok else 1
