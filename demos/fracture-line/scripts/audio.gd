## All of Fracture Line's sound, synthesised at start-up: weapons, the Hive,
## the interface, and two music loops (menu and combat). Three buses: Music, SFX, UI.
extends Node

const RATE := 22050
const MUSIC_RATE := 16000

var _sfx := {}
var _players: Array[AudioStreamPlayer] = []
var _ui_player: AudioStreamPlayer
var _players3d: Array[AudioStreamPlayer3D] = []
var _next := 0
var _next3d := 0
var music: AudioStreamPlayer
var _tracks := {}
var _want := ""
var _music_task := -1
var _built_tracks := {}
var _mutex := Mutex.new()


func _ready() -> void:
	for i in 16:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	_ui_player = AudioStreamPlayer.new()
	_ui_player.bus = "UI"
	add_child(_ui_player)
	for i in 24:
		var p := AudioStreamPlayer3D.new()
		p.bus = "SFX"
		p.unit_size = 6.0
		p.max_distance = 60.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p)
		_players3d.append(p)
	music = AudioStreamPlayer.new()
	music.bus = "Music"
	add_child(music)
	_build_sfx()
	# the music takes a moment to synthesise: do it off the main thread
	_music_task = WorkerThreadPool.add_task(_build_music)


func _process(_dt: float) -> void:
	if _music_task >= 0 and WorkerThreadPool.is_task_completed(_music_task):
		WorkerThreadPool.wait_for_task_completion(_music_task)
		_music_task = -1
		_mutex.lock()
		_tracks = _built_tracks
		_mutex.unlock()
		if _want != "":
			var w := _want
			_want = ""
			play_music(w)


func play_music(name: String) -> void:
	if not _tracks.has(name):
		_want = name
		return
	if music.stream == _tracks[name] and music.playing:
		return
	music.stream = _tracks[name]
	music.play()


func stop_music() -> void:
	_want = ""
	music.stop()


func play(name: String, pitch := 1.0, db := 0.0) -> void:
	if not _sfx.has(name):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _sfx[name]
	p.pitch_scale = pitch * randf_range(0.96, 1.04)
	p.volume_db = db
	p.play()


func ui(name: String) -> void:
	if _sfx.has(name):
		_ui_player.stream = _sfx[name]
		_ui_player.play()


func play_at(name: String, pos: Vector3, pitch := 1.0, db := 0.0) -> void:
	if not _sfx.has(name):
		return
	var p := _players3d[_next3d]
	_next3d = (_next3d + 1) % _players3d.size()
	p.stream = _sfx[name]
	p.global_position = pos
	p.pitch_scale = pitch * randf_range(0.93, 1.07)
	p.volume_db = db
	p.play()


# ------------------------------------------------------------------ synthesis

func _build_sfx() -> void:
	_sfx.revolver = _make(0.45, func(t): return _noise(t, 14.0) * 0.8 + sin(TAU * 90.0 * t) * exp(-t * 16.0) * 0.9 + _tone(t, 1800.0, 60.0) * 0.2)
	_sfx.breacher = _make(0.6, func(t): return _noise(t, 7.0) * 0.95 + sin(TAU * 60.0 * t) * exp(-t * 10.0) * 0.9)
	_sfx.storm = _make(0.14, func(t): return _noise(t, 40.0) * 0.6 + sin(TAU * 150.0 * t) * exp(-t * 45.0) * 0.6)
	_sfx.rifle = _make(0.22, func(t): return _noise(t, 24.0) * 0.7 + sin(TAU * 110.0 * t) * exp(-t * 28.0) * 0.8 + _tone(t, 2400.0, 80.0) * 0.15)
	_sfx.lance = _make(0.7, func(t): return (_tone(t, 1600.0 - t * 1800.0, 4.0) * 0.5 + _tone(t, 2400.0 - t * 2400.0, 5.0) * 0.3 + _noise(t, 20.0) * 0.3))
	_sfx.minigun = _make(0.08, func(t): return _noise(t, 60.0) * 0.55 + sin(TAU * 170.0 * t) * exp(-t * 60.0) * 0.5)
	_sfx.spin = _make(0.7, func(t): return _tone(t, 300.0 + t * 700.0, 0.5) * 0.25 + _saw(t, 150.0 + t * 350.0) * 0.06)
	_sfx.empty = _make(0.08, func(t): return _noise(t, 120.0) * 0.4 + _tone(t, 2600.0, 90.0) * 0.3)
	_sfx.reload = _make(0.25, func(t): return (_noise(maxf(t - 0.0, 0.0), 70.0) + _noise(maxf(t - 0.14, 0.0), 70.0) * float(t > 0.14)) * 0.45 + _tone(t, 900.0, 30.0) * 0.2)
	_sfx.shell = _make(0.15, func(t): return _noise(t, 50.0) * 0.4 + _tone(t, 520.0, 30.0) * 0.3)
	_sfx.swap = _make(0.18, func(t): return _noise(t, 30.0) * 0.25 + _tone(t, 700.0 + t * 900.0, 20.0) * 0.2)
	_sfx.hit = _make(0.07, func(t): return _tone(t, 2200.0, 60.0) * 0.5)
	_sfx.headshot = _make(0.25, func(t): return _tone(t, 2637.0, 14.0) * 0.45 + _tone(t, 3520.0, 18.0) * 0.3)
	_sfx.kill = _make(0.4, func(t): return (_noise(t, 9.0) * 0.5 + _tone(t, 2800.0 - t * 3000.0, 9.0) * 0.25 + _tone(t, 4200.0, 25.0) * 0.15))
	_sfx.hurt = _make(0.3, func(t): return sin(TAU * (120.0 - t * 150.0) * t) * exp(-t * 9.0) * 0.8 + _noise(t, 25.0) * 0.3)
	_sfx.growl = _make(0.6, func(t): return (_saw(t, 70.0 + sin(t * 30.0) * 12.0) * 0.3 + _noise(t, 4.0) * 0.2) * minf(t * 12.0, 1.0) * exp(-t * 2.5))
	_sfx.screech = _make(0.5, func(t): return _saw(t, 600.0 + sin(t * 40.0) * 200.0) * 0.12 * exp(-t * 4.0) + _noise(t, 8.0) * 0.2)
	_sfx.spit = _make(0.3, func(t): return _noise(t, 18.0) * 0.4 + _tone(t, 400.0 - t * 600.0, 12.0) * 0.4)
	_sfx.splash = _make(0.25, func(t): return _noise(t, 16.0) * 0.5)
	_sfx.roar = _make(1.6, func(t): return (_saw(t, 55.0 + sin(t * 9.0) * 8.0) * 0.35 + _saw(t, 82.0) * 0.2 + _noise(t, 1.5) * 0.25) * minf(t * 5.0, 1.0) * exp(-t * 1.2))
	_sfx.pulse = _make(0.9, func(t): return _tone(t, 220.0 + t * 80.0, 3.0) * 0.6 + _tone(t, 440.0, 4.0) * 0.3 + _noise(t, 10.0) * 0.3)
	_sfx.pickup = _make(0.18, func(t): return _arp(t, [1318.5, 1760.0], 0.05, 22.0) * 0.4)
	_sfx.heal = _make(0.4, func(t): return _arp(t, [523.25, 659.25, 783.99], 0.06, 10.0) * 0.35)
	_sfx.wave_start = _make(1.4, func(t): return (_saw(t, 110.0) * 0.18 + _saw(t, 164.8) * 0.14 + _tone(t, 220.0, 1.0) * 0.3) * minf(t * 6.0, 1.0) * minf((1.4 - t) * 3.0, 1.0))
	_sfx.wave_clear = _make(1.2, func(t): return _arp(t, [523.25, 659.25, 783.99, 1046.5], 0.11, 3.5) * 0.35)
	# Relay Six: a hard-light bolt, the drum's click, the cells charging, the crystal pulse
	_sfx.relay = _make(0.32, func(t): return _tone(t, 1900.0 - t * 2600.0, 11.0) * 0.45 + _tone(t, 950.0 - t * 900.0, 14.0) * 0.35 + _noise(t, 45.0) * 0.35 + sin(TAU * 110.0 * t) * exp(-t * 30.0) * 0.5)
	_sfx.drum = _make(0.06, func(t): return _noise(t, 160.0) * 0.5 + _tone(t, 3200.0, 120.0) * 0.35 + _tone(t, 1100.0, 90.0) * 0.25)
	_sfx.charge = _make(0.5, func(t): return _tone(t, 500.0 + t * 1500.0, 2.5) * 0.3 * minf(t * 10.0, 1.0) + _arp(t, [1318.5, 1567.98, 1760.0, 2093.0, 2349.3, 2637.0], 0.06, 30.0) * 0.18)
	# the forged family: a pack or cassette seating, the Javelin's collar forming and its beam hum
	_sfx.seat = _make(0.3, func(t): return _noise(t, 120.0) * 0.45 + _tone(t, 2200.0, 60.0) * 0.3 + _tone(maxf(t - 0.04, 0.0), 1760.0, 9.0) * 0.25 * float(t > 0.04))
	_sfx.collar = _make(0.35, func(t): return _tone(t, 400.0 + t * 2600.0, 1.0) * 0.3 * minf(t * 20.0, 1.0) + _tone(t, 800.0 + t * 5200.0, 2.0) * 0.12)
	_sfx.beam = _make(0.26, func(t): return (_saw(t, 110.0) * 0.12 + _tone(t, 1320.0 + sin(t * 90.0) * 40.0, 0.0) * 0.12 + _noise(t, 0.0) * 0.12) * minf(t * 60.0, 1.0))
	_sfx.crystal = _make(0.6, func(t): return _tone(t, 880.0, 5.0) * 0.35 + _tone(t, 1320.0, 6.0) * 0.25 + _tone(t, 1760.0 + sin(t * 40.0) * 30.0, 7.0) * 0.15)
	# the Riftward: the blade forming and folding away, swings, a blade biting, a plate turning it,
	# and the dodge roll with its perfect-dodge chime
	_sfx.deploy = _make(0.45, func(t): return _tone(t, 300.0 + t * 2200.0, 3.0) * 0.3 * minf(t * 14.0, 1.0) + _tone(t, 600.0 + t * 4400.0, 5.0) * 0.12 + _noise(t, 14.0) * 0.12)
	_sfx.stow = _make(0.25, func(t): return _tone(t, 1400.0 - t * 3600.0, 9.0) * 0.25 + _noise(t, 30.0) * 0.1)
	_sfx.swing = _make(0.22, func(t): return _noise(t, 0.0) * sin(PI * t / 0.22) * 0.32 + _tone(t, 900.0 - t * 1800.0, 10.0) * 0.18)
	_sfx.cleave = _make(0.4, func(t): return _noise(t, 0.0) * sin(PI * t / 0.4) * 0.4 + _tone(t, 520.0 - t * 700.0, 5.0) * 0.25 + _tone(t, 1300.0, 12.0) * 0.1)
	_sfx.windup = _make(0.5, func(t): return _tone(t, 200.0 + t * 700.0, 1.5) * 0.25 * minf(t * 10.0, 1.0) + _tone(t, 400.0 + t * 1400.0, 2.0) * 0.1)
	_sfx.phase = _make(0.3, func(t): return _tone(t, 2400.0 - t * 5000.0, 6.0) * 0.3 + _noise(t, 12.0) * 0.25 + _tone(t, 1200.0, 14.0) * 0.15)
	_sfx.slash = _make(0.28, func(t): return _noise(t, 22.0) * 0.55 + sin(TAU * 140.0 * t) * exp(-t * 26.0) * 0.6 + _tone(t, 2000.0, 30.0) * 0.2)
	_sfx.clang = _make(0.6, func(t): return (_tone(t, 1180.0, 7.0) + _tone(t, 1735.0, 9.0) * 0.7 + _tone(t, 2610.0, 12.0) * 0.5) * 0.25 + _noise(t, 60.0) * 0.4)
	_sfx.roll = _make(0.4, func(t): return _noise(t, 0.0) * sin(PI * t / 0.4) * 0.22 + sin(TAU * 70.0 * t) * exp(-t * 18.0) * 0.25)
	_sfx.whiff = _make(0.2, func(t): return _noise(t, 0.0) * sin(PI * t / 0.2) * 0.25)
	_sfx.perfect = _make(0.6, func(t): return _arp(t, [1567.98, 2093.0, 3135.96], 0.04, 6.0) * 0.3 + _tone(t, 4186.0, 9.0) * 0.08)
	_sfx.click = _make(0.05, func(t): return _tone(t, 1500.0, 90.0) * 0.4)
	_sfx.hover = _make(0.03, func(t): return _tone(t, 2400.0, 150.0) * 0.15)
	_sfx.buy = _make(0.35, func(t): return _arp(t, [659.25, 987.77, 1318.5], 0.06, 12.0) * 0.4)
	_sfx.deny = _make(0.15, func(t): return _square(t, 140.0) * exp(-t * 22.0) * 0.25)
	_sfx.step = _make(0.09, func(t): return _noise(t, 55.0) * 0.25 + sin(TAU * 80.0 * t) * exp(-t * 40.0) * 0.3)
	_sfx.land = _make(0.15, func(t): return _noise(t, 30.0) * 0.35 + sin(TAU * 60.0 * t) * exp(-t * 25.0) * 0.5)
	_sfx.victory = _make(2.4, func(t): return (_tone(t, 261.63, 1.0) + _tone(t, 329.63, 1.0) + _tone(t, 392.0, 1.1) + _tone(t, 523.25, 1.3) + _tone(maxf(t - 0.4, 0.0), 783.99, 1.5) * float(t > 0.4)) * 0.17)
	_sfx.defeat = _make(2.0, func(t): return _arp(t, [392.0, 349.23, 311.13, 261.63], 0.3, 1.6) * 0.3)


func _make(length: float, f: Callable) -> AudioStreamWAV:
	var n := int(length * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / RATE
		var v: float = f.call(t)
		v *= minf(1.0, (length - t) * 40.0)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	return s


## Two loops: a slow, uneasy drone for the menu, and a driving 128 bpm track for combat.
func _build_music() -> void:
	var out := {}
	out.menu = _loop(16.0, func(t: float) -> float:
		var bar := fmod(t, 16.0)
		var root := 55.0 if bar < 8.0 else 49.0
		var pad := (sin(TAU * root * t) + 0.6 * sin(TAU * root * 1.5 * t) + 0.4 * sin(TAU * root * 2.0 * t + sin(t * 0.7))) * 0.12
		var shimmer := sin(TAU * 880.0 * t + sin(t * 3.0) * 2.0) * 0.015 * (0.5 + 0.5 * sin(t * 0.8))
		return pad * (0.7 + 0.3 * sin(t * 0.4)) + shimmer)
	var beat := 60.0 / 128.0
	out.combat = _loop(beat * 32.0, func(t: float) -> float:
		var b := fmod(t, beat)                     # time into this beat
		var n := int(t / beat)                     # beat number
		var kick := sin(TAU * (50.0 + 90.0 * exp(-b * 30.0)) * b) * exp(-b * 9.0) * 0.55
		var hb := fmod(t + beat * 0.5, beat)
		var hat := (_hash(t * 9973.0) * 2.0 - 1.0) * exp(-hb * 60.0) * 0.07
		var snare := 0.0
		if n % 2 == 1:
			snare = ((_hash(t * 7919.0) * 2.0 - 1.0) * 0.25 + sin(TAU * 190.0 * b) * 0.15) * exp(-b * 18.0)
		var notes := [55.0, 55.0, 65.41, 49.0]
		var root: float = notes[(n / 8) % 4]
		var sb := fmod(t, beat * 0.5)
		var bass := _saw_s(t, root) * 0.16 * exp(-sb * 6.0)
		var lead := sin(TAU * root * 4.0 * t + sin(TAU * root * 2.0 * t) * 1.5) * 0.04 * (0.5 + 0.5 * sin(t * 0.9))
		return kick + hat + snare + bass + lead)
	_mutex.lock()
	_built_tracks = out
	_mutex.unlock()


func _loop(length: float, f: Callable) -> AudioStreamWAV:
	var n := int(length * MUSIC_RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var v: float = f.call(float(i) / MUSIC_RATE)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = MUSIC_RATE
	s.data = data
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_begin = 0
	s.loop_end = n
	return s


static func _hash(x: float) -> float:
	return fposmod(sin(x) * 43758.5453, 1.0)


static func _tone(t: float, f: float, decay: float) -> float:
	return sin(TAU * f * t) * exp(-t * decay)


static func _square(t: float, f: float) -> float:
	return 1.0 if fmod(t * f, 1.0) < 0.5 else -1.0


static func _saw(t: float, f: float) -> float:
	return fmod(t * f, 1.0) * 2.0 - 1.0


static func _saw_s(t: float, f: float) -> float:
	# a softer saw: a few harmonics
	return sin(TAU * f * t) + sin(TAU * f * 2.0 * t) * 0.5 + sin(TAU * f * 3.0 * t) * 0.33


static func _noise(t: float, decay: float) -> float:
	return randf_range(-1.0, 1.0) * exp(-t * decay)


static func _arp(t: float, notes: Array, gap: float, decay: float) -> float:
	var v := 0.0
	for i in notes.size():
		var s := t - i * gap
		if s >= 0.0:
			v += sin(TAU * float(notes[i]) * s) * exp(-s * decay)
	return v
