## The Cinder Forge furnace's heat cycle: it idles, builds for a few seconds (the telegraph: the
## mouth, the slag and the warning arc on the floor brighten), surges, then falls back. Purely
## visual; the zone's lights and hot materials are registered with it.
extends Node

const PERIOD := 9.0
const BUILD := 3.0      # seconds of build-up before the surge
const SURGE := 1.0
const FALL := 2.0

var lights: Array[Light3D] = []
var _light_base: Array[float] = []
var shaders: Array[ShaderMaterial] = []    # take the `heat` parameter
var glows: Array[StandardMaterial3D] = []
var _glow_base: Array[float] = []
var t := 0.0


func add_light(l: Light3D) -> void:
	lights.append(l)
	_light_base.append(l.light_energy)


func add_glow(m: StandardMaterial3D) -> void:
	if glows.has(m):
		return
	glows.append(m)
	_glow_base.append(m.emission_energy_multiplier)


## 1 at idle, rising to 1.7 through the build, 2.6 at the surge.
static func heat(at: float) -> float:
	var surge_at := PERIOD - SURGE - FALL
	if at < surge_at - BUILD:
		return 1.0
	if at < surge_at:
		var k := (at - (surge_at - BUILD)) / BUILD
		return 1.0 + 0.7 * k * k + 0.15 * sin(at * 18.0) * k
	if at < surge_at + SURGE:
		return 2.6
	return lerpf(2.6, 1.0, smoothstep(0.0, 1.0, (at - surge_at - SURGE) / FALL))


func _process(dt: float) -> void:
	t = fmod(t + dt, PERIOD)
	var h := heat(t)
	for i in lights.size():
		lights[i].light_energy = _light_base[i] * h
	for m in shaders:
		m.set_shader_parameter("heat", h)
	for i in glows.size():
		glows[i].emission_energy_multiplier = _glow_base[i] * h
