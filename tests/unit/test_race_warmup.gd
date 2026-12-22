extends TestCase

var _tree := Engine.get_main_loop() as SceneTree
var _host := SubViewport.new()


func before_each() -> void:
	_host.own_world_3d = true
	_tree.root.add_child(_host)
	_host.find_world_3d().environment = Environment.new()
	_host.find_world_3d().environment.glow_enabled = true


func after_each() -> void:
	_host.free()


func test_native_prepare_adds_nothing() -> void:
	if not OS.has_feature("web"):
		RaceWarmup.prepare(_host)
		assert_eq(_host.get_child_count(), 0)


func test_draw_is_isolated_from_the_stage_and_released_after_one_frame() -> void:
	var camera := Camera3D.new()
	_host.add_child(camera)
	var warmup := RaceWarmup.new()
	_host.add_child(warmup)
	assert_true(warmup.gui_disable_input)
	assert_true(warmup.size.x > 1 and warmup.size.y > 1)
	assert_eq(warmup.render_target_update_mode, SubViewport.UPDATE_ONCE)
	assert_true(warmup.find_world_2d() != _host.find_world_2d())
	assert_true(warmup.find_world_3d() != _host.find_world_3d())
	assert_eq(_host.get_camera_3d(), camera)
	assert_eq(warmup.get_camera_3d().environment, _host.find_world_3d().environment)
	assert_false(warmup.is_queued_for_deletion())
	RenderingServer.force_draw(false)
	await _tree.process_frame
	assert_false(is_instance_valid(warmup))
	assert_eq(_host.get_children(), [camera])


func test_race_shaders_have_visible_samples_in_their_draw_modes() -> void:
	var warmup := RaceWarmup.new()
	_host.add_child(warmup)
	var samples: Dictionary[Shader, Node] = {}
	for node in warmup.get_children():
		var material: ShaderMaterial
		if node is GeometryInstance3D:
			assert_true(node.is_visible_in_tree())
			assert_true(warmup.get_camera_3d().is_position_in_frustum(node.global_position))
			material = node.material_override
			if node is MultiMeshInstance3D:
				assert_eq(node.multimesh.visible_instance_count, 1)
				assert_true(node.multimesh.use_custom_data)
				assert_true(node.multimesh.mesh != null)
			else:
				assert_true(node.mesh != null)
		elif node is ColorRect:
			assert_true(node.is_visible_in_tree())
			assert_eq(node.size, Vector2(warmup.size))
			material = node.material
		while material:
			samples[material.shader] = node
			material = material.next_pass

	for folder: String in [
		"race", "race/course", "race/gates", "race/pack", "race/updraft", "notes", "orb", "stage"
	]:
		var path := "res://scripts/" + folder
		for file in DirAccess.get_files_at(path):
			if not file.ends_with(".gdshader"):
				continue
			var shader: Shader = load(path.path_join(file))
			if shader == preload("res://scripts/orb/cloud.gdshader"):
				shader = Orb.cloud_shader
			elif shader == preload("res://scripts/stage/lens.gdshader"):
				shader = OrbStage.lens_shader
			var sample: Node = samples.get(shader)
			if folder == "stage":
				assert_true(sample is ColorRect, shader.resource_path)
			elif folder == "notes" or shader == Orb.DUST:
				assert_true(sample is MultiMeshInstance3D, shader.resource_path)
			else:
				assert_true(sample is MeshInstance3D, shader.resource_path)
				if folder == "race/updraft" and sample is MeshInstance3D:
					assert_true(sample.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] != null)
	assert_true(samples.has(preload("res://scripts/ui/phase_type.gdshader")))
