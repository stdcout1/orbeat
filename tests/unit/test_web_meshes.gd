extends TestCase


func _triangle_counts(mesh: Mesh) -> Array[int]:
	var surface := RenderingServer.mesh_get_surface(mesh.get_rid(), 0)
	var counts: Array[int] = [surface.index_count / 3]
	var bytes_per_triangle: int = surface.index_data.size() / counts[0]
	for lod: Dictionary in surface.get("lods", []):
		counts.append(lod.index_data.size() / bytes_per_triangle)
	return counts


func _place(body: CoursePlanet, seconds: float, center: Vector2, paired := true) -> Mesh:
	var frame := Transform3D.IDENTITY
	body.place(frame, frame, Vector3.ZERO, center, 2.18, 0.0, seconds, 0.3, paired)
	return body.mesh


func test_twins_share_all_levels_and_keep_the_same_rim_through_the_pass() -> void:
	var left := CoursePlanet.new()
	var right := CoursePlanet.new()
	var moon := _place(left, -5.0, Vector2(-2.66, -1.2))
	assert_eq(_place(right, 0.0, Vector2(2.66, -1.2)), moon)
	assert_eq(_place(left, 0.3, Vector2(-2.66, -1.2)), moon)
	assert_eq(moon.get_aabb().size, Vector3.ONE * 2.0)
	assert_almost_eq(left.scale.x, 2.18)
	assert_true(left.material_override.next_pass != null)
	if WebDetail.fast:
		assert_eq(_triangle_counts(moon), [9216, 2304, 576])
	elif OS.has_feature("web"):
		assert_eq(_triangle_counts(moon), [20736, 5184, 1296])
	else:
		assert_eq(_triangle_counts(moon), [20736])
	left.free()
	right.free()


func test_gas_proxy_keeps_its_full_diameter() -> void:
	var body := CoursePlanet.new()
	var gas := _place(body, 0.0, Vector2.ZERO, false)
	assert_almost_eq(gas.get_aabb().size.x, 7.2)
	assert_eq(_triangle_counts(gas), [256] if WebDetail.fast or OS.has_feature("web") else [4096])
	body.free()


func test_incoming_and_absorbed_pearls_share_one_sphere() -> void:
	var field := ShardField.new()
	field.configure_solo(ChartMap.new(), 0.0)
	var pearls: Array[SphereMesh] = []
	for child in field.get_children():
		if child is MultiMeshInstance3D and child.multimesh.mesh is SphereMesh:
			pearls.append(child.multimesh.mesh)
	assert_eq(pearls.size(), 2)
	assert_eq(pearls[0], pearls[1])
	assert_almost_eq(pearls[0].radius, 0.22)
	assert_almost_eq(pearls[0].height, 0.44)
	if WebDetail.fast:
		assert_eq(_triangle_counts(pearls[0]), [288])
	elif OS.has_feature("web"):
		assert_eq(_triangle_counts(pearls[0]), [1680])
	else:
		assert_eq(_triangle_counts(pearls[0]), [2400])
	field.free()
