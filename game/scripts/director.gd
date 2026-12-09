# Runs the waves: sends the dead in through the four gates in turn, hands out attack tokens so only a
# few strike at once, rests between waves and restores a flask after each.
class_name Director
extends Node

signal wave_started(number: int, total: int)
signal wave_cleared(number: int)
signal all_cleared
signal enemy_killed(enemy: Enemy, score: int)

var courtyard: Courtyard
var hero: Hero
var wave := 0
var alive := 0
var score := 0
var kills := 0
var running := false

var _queue: Array = []              # kinds still to enter this wave
var _spawn_timer := 0.0
var _rest := 0.0
var _gate := 0
var _tokens: Array = []


func start(c: Courtyard, h: Hero) -> void:
	courtyard = c
	hero = h
	running = true
	_rest = 2.0
	wave = 0


func _physics_process(delta: float) -> void:
	if not running:
		return
	_tokens = _tokens.filter(func(e): return is_instance_valid(e) and e.alive())
	if _rest > 0.0:
		_rest -= delta
		if _rest <= 0.0:
			_next_wave()
		return
	if not _queue.is_empty():
		_spawn_timer -= delta
		if _spawn_timer <= 0.0:
			_spawn_timer = Moves.SPAWN_GAP
			_spawn(_queue.pop_front())
	elif alive == 0:
		wave_cleared.emit(wave)
		hero.restore_flask()
		if wave >= Moves.WAVES.size():
			running = false
			all_cleared.emit()
		else:
			_rest = Moves.WAVE_REST


func _next_wave() -> void:
	wave += 1
	_queue.clear()
	for group: Array in Moves.WAVES[wave - 1]:
		for i in group[1]:
			_queue.append(group[0])
	_queue.shuffle()
	if Courtyard.wide_gates:
		# Through the wide gates the brutes walk in with the rest; they come last, after the press
		# of their wave, as rising once gave the hero a moment before each one.
		var brutes := _queue.filter(func(k): return k == "brute")
		_queue = _queue.filter(func(k): return k != "brute") + brutes
	_spawn_timer = 0.0
	wave_started.emit(wave, Moves.WAVES.size())


func _spawn(kind: String) -> void:
	var e := Enemy.new()
	e.setup(kind, hero, self)
	var p: Vector3
	var rise: bool = Moves.ENEMIES[kind].radius > Courtyard.gate_radius
	if rise:
		# Too broad for the gates: rises from the rise point farthest from the hero.
		var best := -1.0
		for q in courtyard.rise_points:
			var d := q.distance_to(hero.global_position)
			if d > best:
				best = d
				p = q
		p += Vector3(randf_range(-1.2, 1.2), 0.1, randf_range(-1.2, 1.2))   # two never share a spot
	else:
		p = courtyard.spawn_points[_gate % courtyard.spawn_points.size()]
		_gate += 1
		p += Vector3(randf_range(-0.8, 0.8), 0.1, randf_range(-0.8, 0.8))
	e.rising = rise
	courtyard.add_child(e)
	e.global_position = p
	e.killed.connect(_on_killed)
	alive += 1


func _on_killed(e: Enemy) -> void:
	alive -= 1
	kills += 1
	score += int(e.spec.score)
	enemy_killed.emit(e, int(e.spec.score))


func request_token(e: Node) -> bool:
	if e in _tokens:
		return true
	if _tokens.size() >= Moves.MAX_ATTACKERS:
		return false
	_tokens.append(e)
	return true


func release_token(e: Node) -> void:
	_tokens.erase(e)


func stop() -> void:
	running = false
