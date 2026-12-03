# Mia, the Sentinel whose howl sends people running for the gates. The night moves
# her; this only draws her: a hard-light diamond, her health, and whether the howl
# is ready.
extends Node2D

@onready var night: Node2D = get_parent()


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var ready: bool = night.howl_cd <= 0.0
	var pulse := 0.5 + 0.5 * sin(night.t * 6.0)
	draw_circle(Vector2.ZERO, 16.0, Color(night.C_SENTINEL, 0.10 + (0.12 * pulse if ready else 0.0)))
	var d := PackedVector2Array([Vector2(0, -10), Vector2(7, 0), Vector2(0, 10), Vector2(-7, 0)])
	draw_colored_polygon(d, night.C_GLOW)
	draw_polyline(d + PackedVector2Array([d[0]]), night.C_SENTINEL, 2.0)
	var hp: float = clampf(night.mia_hp / night.MIA_HP, 0.0, 1.0)
	draw_arc(Vector2.ZERO, 14.0, -PI / 2, -PI / 2 + TAU * hp, 24, Color("#7dffb2") if hp > 0.35 else Color("#ff6b6b"), 2.0)
