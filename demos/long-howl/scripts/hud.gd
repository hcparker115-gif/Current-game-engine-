# The HUD: time to dawn, the night's count, cooldowns, and the dawn report.
extends CanvasLayer

@onready var night: Node2D = get_parent()
@onready var stats: Label = $Stats
@onready var hint: Label = $Hint
@onready var banner: Label = $Banner
@onready var shade: ColorRect = $Shade


func _process(_delta: float) -> void:
	var left := maxf(0.0, night.NIGHT_SECONDS - night.t)
	stats.text = "Dawn in %d:%02d    Saved %d    Lost %d    Hiding %d    Hive %d    Gates %d/%d    Night #%d" % [
		int(left) / 60, int(left) % 60, night.saved, night.lost, night.hiding(), night.crowd.count(),
		night.gates.size(), night.MAX_GATES, night.night_seed]
	var howl := "HOWL ready" if night.howl_cd <= 0.0 else "howl %.1fs" % night.howl_cd
	if night.gates.is_empty():
		hint.text = "Click a street to raise a hard-light gate. People will only run if there is somewhere to run to."
	elif night.released == 0:
		hint.text = "Walk (WASD) to the lit houses and howl (Space) to call the hidden out. Right-click or F: Beacon lance."
	else:
		hint.text = "%s    WASD move · Space howl · click gate · right-click/F lance · R new night" % howl
	if night.apex.alive:
		hint.text = "THE APEX IS LOOSE. It smashes the fullest houses; wound it and it comes for you.    " + hint.text
	banner.visible = night.over
	shade.visible = night.over
	if night.over:
		var r: Dictionary = night.result
		banner.text = "%s\n\n%d saved through the gates\n%d lost to the Hive    %d still hiding when the district fell\n%d Hive destroyed%s\n\n%s\nR for another night" % [
			"DAWN" if r.why == "Dawn" else "MIA FELL", r.saved, r.lost, r.hiding, r.kills,
			"    The Apex is down" if r.apex_down else "",
			"A new best night!" if r.best else "Best night: %d saved (night #%d)" % [night.record.best_saved, night.record.best_seed]]
