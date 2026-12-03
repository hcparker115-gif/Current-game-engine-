extends SceneTree
# M0 probes: CSG bake, TriangleMesh ray, offscreen multi-view render.
func _initialize() -> void:
	var out := {}
	var root3 := Node3D.new()
	get_root().add_child(root3)
	# CSG: a 4x3x0.3 wall with a 1x2 doorway cut out
	var comb := CSGCombiner3D.new()
	var wall := CSGBox3D.new(); wall.size = Vector3(4, 3, 0.3); wall.position.y = 1.5
	var door := CSGBox3D.new(); door.size = Vector3(1, 2, 1); door.position = Vector3(0, 1, 0); door.operation = CSGShape3D.OPERATION_SUBTRACTION
	comb.add_child(wall); comb.add_child(door); root3.add_child(comb)
	await process_frame; await process_frame
	out["csg_has_bake"] = comb.has_method("bake_static_mesh")
	var m: ArrayMesh = comb.bake_static_mesh() if out.csg_has_bake else null
	if m:
		out["csg_aabb"] = str(m.get_aabb())
		out["csg_tris"] = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() / 3
		out["csg_collision"] = comb.bake_collision_shape() != null if comb.has_method("bake_collision_shape") else "n/a"
		out["has_tm_ray"] = ClassDB.class_has_method("TriangleMesh", "intersect_ray")
		var tm = m.generate_triangle_mesh()
		if out.has_tm_ray:
			out["ray_through_door"] = tm.intersect_ray(Vector3(0, 1, -2), Vector3(0, 0, 1))
			out["ray_into_wall"] = tm.intersect_ray(Vector3(1.5, 1, -2), Vector3(0, 0, 1))
		out["has_lightmap_unwrap"] = m.has_method("lightmap_unwrap")
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, m.surface_get_arrays(0))
		im.generate_lods(25, 60, [])
		out["lods"] = im.get_surface_lod_count(0)
	# offscreen multi-view render
	var mi := MeshInstance3D.new(); mi.mesh = m; root3.add_child(mi)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, 30, 0); root3.add_child(sun)
	var views := {"front": [Vector3(0, 1.5, 7), Vector3(0, 1.5, 0)], "three_quarter": [Vector3(5, 4, 5), Vector3(0, 1.2, 0)], "top": [Vector3(0, 9, 0.01), Vector3.ZERO]}
	var t0 := Time.get_ticks_msec()
	for v in views:
		var vp := SubViewport.new(); vp.size = Vector2i(512, 384); vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		vp.own_world_3d = false
		var cam := Camera3D.new(); vp.add_child(cam); get_root().add_child(vp)
		vp.world_3d = get_root().world_3d
		cam.look_at_from_position(views[v][0], views[v][1])
		cam.current = true
		await process_frame; await process_frame; await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.save_png("view_%s.png" % v)
		var lum := 0.0; var n := 0
		for y in range(0, img.get_height(), 8):
			for x in range(0, img.get_width(), 8):
				lum += img.get_pixel(x, y).get_luminance(); n += 1
		out["lum_" + v] = snappedf(lum / n, 0.001)
		vp.queue_free()
	out["render_ms_3_views"] = Time.get_ticks_msec() - t0
	out["renderer"] = RenderingServer.get_current_rendering_method() + " / " + RenderingServer.get_video_adapter_name()
	print("PROBE ", JSON.stringify(out))
	quit()
