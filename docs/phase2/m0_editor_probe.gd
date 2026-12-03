@tool
extends EditorPlugin

func _enter_tree() -> void:
	_run.call_deferred()

func _run() -> void:
	var tree := get_tree()
	for i in 30: await tree.process_frame
	EditorInterface.open_scene_from_path("res://room.tscn")
	for i in 30: await tree.process_frame
	var root: Node3D = EditorInterface.get_edited_scene_root()
	var out := {"root": str(root)}
	var space := root.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(0, 5, 0), Vector3(0, -5, 0))
	var hit := space.intersect_ray(q)
	out["physics_ray_hit"] = hit.has("collider")
	if hit: out["physics_ray_pos"] = str(hit.position)
	var tm := (root.get_node("Floor/Mesh") as MeshInstance3D).mesh.generate_triangle_mesh()
	out["trimesh_ray"] = str(tm.intersect_ray(Vector3(0, 5, 0), Vector3.DOWN))
	var vp := SubViewport.new(); vp.size = Vector2i(64, 64); vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.world_3d = root.get_world_3d()
	var cam := Camera3D.new(); vp.add_child(cam); EditorInterface.get_base_control().add_child(vp)
	cam.look_at_from_position(Vector3(0, 3, 5), Vector3.ZERO); cam.current = true
	for i in 5: await tree.process_frame
	var img := vp.get_texture().get_image()
	out["editor_render"] = "null" if img == null else "%dx%d" % [img.get_width(), img.get_height()]
	out["driver"] = DisplayServer.get_name() + " / " + RenderingServer.get_video_adapter_name()
	print("EDPROBE ", JSON.stringify(out))
	get_tree().quit()
