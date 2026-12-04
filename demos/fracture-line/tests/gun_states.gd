## Renders each forged gun (scripts/looks: Relay Six, Breacher, Swift, Longwatch, Javelin, Bastion)
## through its states, using the same scripts the game uses and a stand-in for the audio. Writes
## OUT_DIR/<gun>/<n>_<state>.png and a contact sheet OUT_DIR/<gun>/sheet.png per gun.
##   godot --resolution 640x400 --path demos/fracture-line -s tests/gun_states.gd -- OUT_DIR [gun ...]
extends SceneTree

const GUNS := {
	"relay_six": ["res://scripts/looks/relay_six.gd", 6, 2.6],
	"breacher": ["res://scripts/looks/breacher.gd", 6, 1.3],
	"swift": ["res://scripts/looks/swift.gd", 36, 13.0],
	"longwatch": ["res://scripts/looks/longwatch.gd", 30, 8.5],
	"javelin": ["res://scripts/looks/javelin.gd", 60, 10.0],
	"bastion": ["res://scripts/looks/bastion.gd", 300, 24.0],
}

class FakeAudio:
	var played: Array = []
	func play(n: String, _p := 1.0, _d := 0.0) -> void:
		played.append(n)

var gun: Node3D
var st := {}
var label: Label
var shots: Array = []
var dir := ""
var _r := -1.0
var beam_mesh: MeshInstance3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	var which: Array = args.slice(1) if args.size() > 1 else GUNS.keys()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("17161c")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.45, 0.47, 0.55)
	env.environment.glow_enabled = true
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 50, 0)
	root.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 28
	root.add_child(cam)
	var ui := CanvasLayer.new()
	root.add_child(ui)
	label = Label.new()
	label.position = Vector2(14, 10)
	label.add_theme_font_size_override("font_size", 18)
	ui.add_child(label)
	for name: String in which:
		var g: Array = GUNS[name]
		var audio := FakeAudio.new()
		gun = (load(g[0]) as GDScript).new()
		root.add_child(gun)
		var muzzle: Vector3 = gun.build(audio)
		# frame the gun from the left, the side the player sees in hand, a little in front
		var box := AABB()
		var first := true
		for mi in gun.find_children("*", "MeshInstance3D", true, false):
			var b: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			box = b if first else box.merge(b)
			first = false
		var d := box.get_longest_axis_size() * 1.75
		cam.position = box.get_center() + Vector3(-d * 0.85, d * 0.2, -d * 0.5)
		cam.look_at(box.get_center())
		# a stand-in for the beam weapons.gd draws
		beam_mesh = MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.02
		cm.bottom_radius = 0.02
		cm.height = 1.2
		beam_mesh.mesh = cm
		var bm := StandardMaterial3D.new()
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.albedo_color = Color(0.5, 0.95, 1.0)
		beam_mesh.material_override = bm
		beam_mesh.rotation.x = PI / 2.0
		beam_mesh.position = muzzle + Vector3(0, 0, -0.6)
		beam_mesh.visible = false
		root.add_child(beam_mesh)
		dir = out.path_join(name)
		DirAccess.make_dir_recursive_absolute(dir)
		shots = []
		st = {"ammo": g[1], "mag": g[1], "rate": g[2], "reload": -1.0, "kick": 0.0, "trigger": false, "spin": 0.0,
			"beam": false, "charging": 0.0}
		_r = -1.0
		match name:
			"relay_six": await relay_six()
			"breacher": await breacher()
			"swift": await swift()
			"longwatch": await longwatch()
			"javelin": await javelin()
			"bastion": await bastion()
		print(name, " sounds: ", audio.played)
		_sheet()
		gun.queue_free()
		beam_mesh.queue_free()
		await process_frame
	quit()


## Advances the gun by t seconds with these state changes.
func wait(t: float, changes := {}) -> void:
	st.merge(changes, true)
	beam_mesh.visible = bool(st.beam)
	for i in int(ceil(t / 0.016)):
		st.kick = move_toward(float(st.kick), 0.0, 0.016 * 9.0)
		gun.update(0.016, st)


func fire(n := 1, gap := 0.0) -> void:
	for i in n:
		gun.on_fire()
		st.ammo = maxi(int(st.ammo) - 1, 0)
		st.kick = 1.0
		if gap > 0.0:
			wait(gap)


## Runs the reload forward to progress r (0..1); r >= 1 finishes it with a full mag.
func reload_to(r: float) -> void:
	if _r < 0.0:
		_r = 0.0
		gun.on_reload_start()
	while _r < minf(r, 1.0):
		_r += 0.016 / 2.0
		st.reload = _r
		gun.update(0.016, st)
	if r >= 1.0:
		_r = -1.0
		st.reload = -1.0
		st.ammo = st.mag


func shot(file: String, caption: String) -> void:
	label.text = caption
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(dir.path_join(file + ".png"))
	shots.append(file)


func _sheet() -> void:
	var imgs: Array[Image] = []
	for s in shots:
		imgs.append(Image.load_from_file(dir.path_join(s + ".png")))
	var w := imgs[0].get_width()
	var h := imgs[0].get_height()
	var rows := int(ceil(imgs.size() / 4.0))
	var sheet := Image.create(w * 4, h * rows, false, imgs[0].get_format())
	for i in imgs.size():
		sheet.blit_rect(imgs[i], Rect2i(0, 0, w, h), Vector2i((i % 4) * w, (i / 4) * h))
	sheet.save_png(dir.path_join("sheet.png"))


# ------------------------------------------------------------------ one script per gun

func relay_six() -> void:
	wait(0.6)
	await shot("1_ready", "READY: the active cell feeds the crystal")
	fire()
	wait(0.03)
	await shot("2_fire", "FIRE: hard-light ring between the prongs")
	wait(0.06)
	await shot("3_cycle", "CYCLE: spent cell dark, drum turning")
	wait(0.4)
	await shot("4_next", "CYCLE: next cell lined up (click)")
	fire(4, 0.4)
	reload_to(0.25)
	await shot("5_drum_out", "RELOAD: sealed drum swings out")
	reload_to(0.62)
	await shot("6_charging", "RELOAD: windows light up one by one")
	reload_to(0.84)
	await shot("7_pulse", "RELOAD: pulse through the crystal")
	reload_to(1.0)
	wait(0.8)
	await shot("8_ready_again", "READY again: six cells charged")


func breacher() -> void:
	wait(0.5)
	await shot("1_ready", "READY: six cassette indicators lit")
	fire()
	wait(0.035)
	await shot("2_fire", "FIRE: the lens flashes from the centre...")
	wait(0.07)
	await shot("3_flash_out", "...outward; one indicator goes dark")
	fire(3, 0.3)
	wait(0.3)
	await shot("4_two_left", "Two charges left")
	reload_to(0.22)
	await shot("5_drop", "RELOAD: the cassette drops clear")
	reload_to(0.68)
	await shot("6_rising", "RELOAD: the replacement goes in")
	reload_to(0.84)
	await shot("7_seat", "RELOAD: it seats with a single cyan flash")
	reload_to(1.0)
	wait(0.6)
	await shot("8_ready_again", "READY again")


func swift() -> void:
	wait(0.5)
	await shot("1_ready", "READY: the side strip is full")
	fire()
	wait(0.016)
	await shot("2_fire", "FIRE: a short, discrete lens flash")
	wait(0.06)
	await shot("3_between", "...and straight off between pulses")
	fire(20, 0.077)
	wait(0.2)
	await shot("4_draining", "The strip tracks the charge left (16 of 36)")
	reload_to(0.18)
	await shot("5_out", "RELOAD: strip dark, battery slides out to the side")
	reload_to(0.6)
	await shot("6_in", "RELOAD: the new pack goes in")
	reload_to(0.84)
	await shot("7_lighting", "RELOAD: the strip lights rear to front")
	reload_to(1.0)
	wait(0.5)
	await shot("8_ready_again", "READY again")


func longwatch() -> void:
	wait(0.7)
	await shot("1_ready", "READY: charge travels down the glass spine")
	fire()
	wait(0.03)
	await shot("2_fire", "FIRE: the spine dims from front to rear")
	wait(0.05)
	await shot("3_refill", "...then refills from the rear")
	fire(15, 0.118)
	wait(0.4)
	await shot("4_bars", "Each bar is a third of the charge (15 of 30)")
	reload_to(0.2)
	await shot("5_out", "RELOAD: the charge tile comes out sideways")
	reload_to(0.77)
	await shot("6_bars", "RELOAD: the new tile's bars light one by one")
	reload_to(0.93)
	await shot("7_fill", "RELOAD: the spine fills toward the optic")
	reload_to(1.0)
	wait(0.6)
	await shot("8_ready_again", "READY again")


func javelin() -> void:
	wait(0.5)
	await shot("1_ready", "READY")
	wait(0.1, {"trigger": true, "charging": 0.35})
	await shot("2_crystal", "CHARGE: the crystal brightens first")
	wait(0.08, {"charging": 0.8})
	await shot("3_collar", "CHARGE: a collar forms ahead of the prongs")
	for i in 20:
		fire()
		wait(0.1, {"charging": 1.0, "beam": true})
	await shot("4_beam", "BEAM: collar closed, beam on, the pod strip draining")
	wait(0.016, {"trigger": false, "charging": 0.0, "beam": false})
	await shot("5_cut", "RELEASE: the beam cuts out first...")
	wait(0.11)
	await shot("6_collapse", "...then the collar collapses back to the emitter")
	reload_to(0.2)
	await shot("7_pod_out", "RELOAD: the pod drops out")
	reload_to(0.88)
	await shot("8_refill", "RELOAD: a fresh pod; its strip fills")


func bastion() -> void:
	wait(0.5)
	await shot("1_ready", "READY: rotor still, cage cool")
	wait(0.3, {"trigger": true, "spin": 0.5})
	await shot("2_spin", "SPIN-UP: the rotor turns before the first burst")
	st.spin = 1.0
	fire(90, 0.042)
	await shot("3_fire", "FIRE: each lens flashes in turn; the cage heats up")
	wait(0.35, {"trigger": false, "spin": 0.0})
	await shot("4_release", "RELEASE: flashes stop, the rotor coasts; heat and charge read apart")
	wait(3.0)
	await shot("5_cooled", "Cooled down; the pack still shows the charge spent")
	reload_to(0.16)
	await shot("6_pack_out", "RELOAD: the power pack comes out sideways")
	reload_to(0.85)
	await shot("7_fill", "RELOAD: a fresh pack seats and its strip fills")
	reload_to(1.0)
	wait(0.5)
	await shot("8_ready_again", "READY again")
