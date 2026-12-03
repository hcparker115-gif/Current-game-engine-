## Every sound in Shardworks, synthesised at start-up: no audio files.
extends Node

const RATE := 22050

var _sounds := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var muted := false


func _ready() -> void:
	for i in 12:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)
	# glassy tink: two bright partials and a click of noise
	_sounds.click = _make(0.11, func(t): return _tone(t, 2100.0, 30.0) * 0.5 + _tone(t, 3150.0, 45.0) * 0.3 + _noise(t, 120.0) * 0.25)
	_sounds.crit = _make(0.45, func(t): return (_tone(t, 1046.5, 7.0) + _tone(t, 1318.5, 7.0) + _tone(t, 1568.0, 7.0) + _tone(t, 2093.0, 9.0)) * 0.22 + _noise(t, 60.0) * 0.2)
	_sounds.buy = _make(0.32, func(t): return _arp(t, [523.25, 659.25, 783.99], 0.07, 14.0) * 0.45)
	_sounds.upgrade = _make(0.5, func(t): return _arp(t, [659.25, 783.99, 987.77, 1318.5], 0.07, 8.0) * 0.4)
	_sounds.deny = _make(0.12, func(t): return _square(t, 160.0) * exp(-t * 25.0) * 0.25)
	_sounds.hit = _make(0.12, func(t): return (sin(TAU * 140.0 * t * (1.0 - t * 3.0)) * 0.6 + _noise(t, 40.0) * 0.4) * exp(-t * 30.0))
	_sounds.kill = _make(0.35, func(t): return (_noise(t, 9.0) * 0.5 + _tone(t, 900.0 - t * 1800.0, 10.0) * 0.3 + _tone(t, 2600.0, 25.0) * 0.2))
	_sounds.crack = _make(0.5, func(t): return (_square(t, 220.0 - t * 300.0) * 0.25 + _noise(t, 6.0) * 0.35) * exp(-t * 4.0))
	_sounds.repair = _make(0.08, func(t): return _tone(t, 700.0, 40.0) * 0.4 + _noise(t, 80.0) * 0.2)
	_sounds.fixed = _make(0.3, func(t): return _arp(t, [440.0, 659.25], 0.08, 10.0) * 0.45)
	_sounds.alarm = _make(1.0, func(t): return _square(t, 440.0 if fmod(t, 0.5) < 0.25 else 330.0) * 0.16 * (1.0 - t))
	_sounds.spawn = _make(0.25, func(t): return _noise(t, 12.0) * 0.25 * (1.0 - exp(-t * 40.0)))
	_sounds.zap = _make(0.15, func(t): return _tone(t, 1800.0 - t * 6000.0, 18.0) * 0.35 + _noise(t, 50.0) * 0.1)
	_sounds.flare_up = _make(0.8, func(t): return (_tone(t, 1200.0 + t * 900.0, 3.0) + _tone(t, 1800.0 + t * 1350.0, 3.0)) * 0.15 * minf(t * 10.0, 1.0))
	_sounds.flare = _make(0.7, func(t): return _arp(t, [1046.5, 1318.5, 1568.0, 2093.0, 2637.0], 0.05, 6.0) * 0.35)
	_sounds.contract = _make(0.9, func(t): return _arp(t, [523.25, 659.25, 783.99, 1046.5], 0.12, 4.0) * 0.35)
	_sounds.fail = _make(0.6, func(t): return _arp(t, [392.0, 311.13], 0.18, 5.0) * 0.35)
	_sounds.seal = _make(2.2, func(t): return (_tone(t, 130.81, 1.2) + _tone(t, 196.0, 1.2) + _tone(t, 261.63, 1.4) + _tone(t, 392.0, 1.6) + _tone(t, 523.25, 2.0)) * 0.18)


func play(name: String, pitch := 1.0, volume_db := 0.0) -> void:
	if muted or not _sounds.has(name):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _sounds[name]
	p.pitch_scale = pitch * randf_range(0.97, 1.03)
	p.volume_db = volume_db
	p.play()


func _make(length: float, f: Callable) -> AudioStreamWAV:
	var n := int(length * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / RATE
		var v: float = f.call(t)
		v *= minf(1.0, (length - t) * 40.0)   # no click at the end
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	return s


static func _tone(t: float, f: float, decay: float) -> float:
	return sin(TAU * f * t) * exp(-t * decay)


static func _square(t: float, f: float) -> float:
	return 1.0 if fmod(t * f, 1.0) < 0.5 else -1.0


static func _noise(t: float, decay: float) -> float:
	return randf_range(-1.0, 1.0) * exp(-t * decay)


static func _arp(t: float, notes: Array, gap: float, decay: float) -> float:
	var v := 0.0
	for i in notes.size():
		var s := t - i * gap
		if s >= 0.0:
			v += sin(TAU * float(notes[i]) * s) * exp(-s * decay)
	return v
