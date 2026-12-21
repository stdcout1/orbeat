extends TestCase

const HOLD_MS := [-300.0, 0.0, 90.0]

var gate: FlightGate


func before_each() -> void:
	gate = FlightGate.new()
	gate.position = Vector3(2.5, -0.5, -37.0)


func after_each() -> void:
	gate.free()


func test_glass_keeps_the_triangular_route_clear() -> void:
	var corners := [Vector2(0, 1.6), Vector2(-1.38564, -0.8), Vector2(1.38564, -0.8)]
	for ms in HOLD_MS:
		var bank := _shape("glass", ms)
		assert_false(_blocked(bank, Vector2.ZERO))
		for edge in 3:
			for step in 24:
				var p: Vector2 = corners[edge].lerp(corners[(edge + 1) % 3], step / 24.0)
				assert_false(_blocked(bank, p * 0.998), "glass cuts into opening at %s" % p)
				assert_true(_blocked(bank, p * 1.002), "missing glass at %s" % p)


func test_slit_closes_to_two_full_width_banks() -> void:
	var open := _shape("slit", -1550)
	var closing := _shape("slit", -770)
	for sign_y in [-1, 1]:
		assert_false(_blocked(open, Vector2(0, sign_y * 2.4)))
		assert_true(_blocked(closing, Vector2(0, sign_y * 2.4)))
		assert_false(_blocked(closing, Vector2(0, sign_y * 1.4)))
	for ms in HOLD_MS:
		var bank := _shape("slit", ms)
		for x in range(-10, 11):
			assert_false(_blocked(bank, Vector2(x, 0)))
			for sign_y in [-1, 1]:
				assert_false(_blocked(bank, Vector2(x, sign_y * 1.179)))
				assert_true(_blocked(bank, Vector2(x, sign_y * 1.181)))
				assert_true(_blocked(bank, Vector2(x, sign_y * 6.68)))


func test_eye_has_a_fixed_pose_and_opening_from_reveal_through_contact() -> void:
	gate.present("eye", -6950.0, 0.67)
	var pose := gate._eye.transform
	for ms in [-5300.0, -3100.0, -1550.0, -770.0] + HOLD_MS:
		var bank := _shape("eye", ms)
		assert_eq(pose, gate._eye.transform)
		assert_false(_blocked(bank, Vector2.ZERO))
		for i in 180:
			var direction := Vector2.from_angle(i * TAU / 180)
			assert_false(_blocked(bank, direction * 1.2999))
			assert_true(_blocked(bank, direction * 1.301))


func test_gate_can_be_reused_without_moving_or_showing_the_parent() -> void:
	gate.hide()
	for kind in ["glass", "slit", "eye", "glass"]:
		gate.present(kind, 0.0, 0.18)
		assert_false(gate.visible)
		assert_eq(gate.position, Vector3(2.5, -0.5, -37.0))
		gate.present(kind, 600.0, 0.18)
		for bank in gate.get_children():
			assert_false(bank.visible)
	gate.show()
	assert_true(_blocked(_shape("glass", -300.0), Vector2(0, -0.83)))


func _shape(kind: String, ms: float) -> TriangleMesh:
	gate.present(kind, ms, 0.67)
	var faces := PackedVector3Array()
	for bank: MeshInstance3D in gate.get_children():
		if bank.visible:
			var bounds := bank.transform * bank.mesh.get_aabb()
			assert_true(bounds.position.z <= -0.7 and bounds.end.z >= 0.7)
			faces.append_array(bank.transform * bank.mesh.get_faces())
	var shape := TriangleMesh.new()
	assert_true(shape.create_from_faces(faces))
	return shape


func _blocked(shape: TriangleMesh, xy: Vector2) -> bool:
	return not shape.intersect_ray(Vector3(xy.x, xy.y, 3), Vector3.FORWARD).is_empty()
