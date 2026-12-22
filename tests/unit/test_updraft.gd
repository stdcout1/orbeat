extends TestCase

const BORE := Glassway.BORE
const SONG := "res://songs/dawnline"

var package: M2mPackage
var world: SongWorld
var course := RaceCourse.new()


func before_each() -> void:
	package = M2mPackage.load(SONG + "/package")
	world = SongWorld.build(package, SONG, [])
	course.updraft = true


func after_each() -> void:
	course.free()


func test_opt_in_replaces_only_the_entrance_and_preserves_the_outlet_pull() -> void:
	var original := RaceCourse.new()
	assert_false(original.updraft)
	original.configure(package, world, null)
	course.configure(package, world, null)
	var times := original._times.duplicate()
	times.remove_at(times.find(96125))
	assert_eq(course._times, times)
	assert_eq(course.sample(96125, RaceFlight.BOUNDS).contact_id, -1)
	for ms in times:
		assert_eq(course.approaching(ms).kind, original.approaching(ms).kind)
		assert_eq(course.sample(ms, Vector2.ONE), original.sample(ms, Vector2.ONE))
	var taps := ChartShards.race_times(package.load_map("full.normal"))
	for ms in [98125, 100125, 102125]:
		var gate := course.approaching(ms - 710)
		assert_true(gate is Updraft.LightGate)
		assert_eq(gate.time_ms, ms)
		assert_true(ms in taps)
	assert_eq(course.approaching(102126).kind, "tide")
	for ms in [102035, 102125, 102215, 104035, 104125, 107625]:
		assert_eq(course.sample(ms, Vector2.RIGHT).pull, original.sample(ms, Vector2.RIGHT).pull)
	original.free()


func test_intensity_and_authored_bars_choose_the_climb_without_consuming_end_glass() -> void:
	var timing: SongTiming = package.timing
	var climb := SongTiming.Section.new()
	climb.start_ms = 4125
	climb.end_ms = 16125
	climb.intensity = 0.5
	var peak := SongTiming.Section.new()
	peak.start_ms = climb.end_ms
	peak.end_ms = 24125
	peak.intensity = 0.9
	timing.sections = [climb, peak]
	var glass := Crossing.new()
	glass.kind = "glass"
	glass.time_ms = climb.end_ms
	var wells: Array[Crossing] = [glass]
	var passage := Updraft.install(timing, package.duration_ms, wells)
	assert_eq(wells, [glass])
	assert_eq(passage.gates.size(), 3)
	assert_eq(passage.gates[0].time_ms, 8125)
	assert_eq(passage.gates[1].time_ms, 10125)
	assert_eq(passage.gates[2].time_ms, 14125)
	assert_almost_eq(passage.gates[0].half_width, 1.35)
	assert_almost_eq(passage.gates[1].half_width, 1.35 * 0.79)


func test_conflicts_leave_the_entire_course_in_place() -> void:
	var entry := Crossing.new()
	entry.time_ms = 96125
	entry.kind = "glass"
	var other := Crossing.new()
	var wells: Array[Crossing] = [entry, other]
	for ms in [98125, 102126, 104124]:
		other.time_ms = ms
		assert_eq(Updraft.install(package.timing, package.duration_ms, wells), null)
		assert_eq(wells, [entry, other])
	other.time_ms = 92125
	other.release_ms = 98125
	wells.reverse()
	assert_eq(Updraft.install(package.timing, package.duration_ms, wells), null)
	assert_eq(wells, [other, entry])
	var timing: SongTiming = package.timing
	timing.sections[7].end_ms = 112125
	timing.sections[8].start_ms = 112125
	_assert_fallback()


func test_missing_or_ambiguous_grid_after_reconfigure_has_no_ghost_contacts() -> void:
	course.configure(package, world, null)
	var timing: SongTiming = package.timing
	var bar := timing.downbeats[49]
	var ms := bar.time_ms
	for offset in [-2000, -120, 0]:
		bar.time_ms = ms + offset
		if offset == 0:
			timing.downbeats.erase(bar)
		_assert_fallback()
	timing.sections.clear()
	_assert_fallback()


func _assert_fallback() -> void:
	var original := RaceCourse.new()
	original.configure(package, world, null)
	course.configure(package, world, null)
	assert_eq(course._passage, null)
	assert_eq(course._times, original._times)
	for ms in [96125, 98125, 100125, 102125, 104125]:
		assert_eq(course.approaching(ms).time_ms, original.approaching(ms).time_ms)
		assert_eq(course.sample(ms, Vector2.ZERO), original.sample(ms, Vector2.ZERO))
	original.free()


func test_light_gate_clearance_accounts_for_core_and_full_crossing_window() -> void:
	course.configure(package, world, null)
	for gate in course._passage.gates:
		var ms := gate.time_ms
		assert_eq(course.sample(ms, gate.center).contact_id, -1)
		assert_eq(course.sample(ms, Vector2.ZERO).contact_id, ms)
		for side: float in [-1.0, 1.0]:
			var normal := gate.axis * side
			var edge := gate.center + normal * (gate.half_width - Orb.RACE_RADIUS)
			for offset in [-90, 0, 90]:
				assert_eq(course.sample(ms + offset, edge).contact_id, ms)
				assert_eq(course.sample(ms + offset, edge - 0.1 * normal).skim_id, ms)
				assert_false(course.sample(ms + offset, edge - 0.21 * normal).has("skim_id"))
			for offset in [-91, 91]:
				assert_eq(course.sample(ms + offset, edge).contact_id, -1)


func test_bore_clears_steering_bounds_and_laser_mesh_matches_contact_lips() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var camera := Camera3D.new()
	tree.root.add_child(camera)
	tree.root.add_child(course)
	course.configure(package, world, camera)
	course.present(98125, Vector2.ZERO)
	var gallery := course._glassway
	var shell := gallery.get_child(0) as MeshInstance3D
	var vertices: PackedVector3Array = shell.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var columns := BORE.size() + 1
	var rows := vertices.size() / columns
	assert_true(rows > 100)
	for row in rows:
		var ms := lerpf(
			course._passage.section.start_ms,
			course._passage.section.end_ms,
			float(row) / (rows - 1)
		)
		var frame := course.path.station(ms)
		for i in BORE.size():
			var a: Vector2 = BORE[i]
			var expected := frame * Vector3(a.x, a.y, 0)
			assert_true(vertices[row * columns + i].distance_to(expected) < 0.001)
	for corner in [Vector2.ONE, Vector2(-1, 1), Vector2(1, -1), -Vector2.ONE]:
		var xy: Vector2 = corner * RaceFlight.BOUNDS
		for i in BORE.size():
			var a: Vector2 = BORE[i - 1]
			var b: Vector2 = BORE[i]
			assert_true((b - a).normalized().cross(xy - a) > Orb.RACE_RADIUS)
	for i in course._passage.gates.size():
		var gate := course._passage.gates[i]
		var screen := gallery.get_child(i + 1) as MeshInstance3D
		var arrays := screen.mesh.surface_get_arrays(0)
		var lips := 0
		for j in arrays[Mesh.ARRAY_VERTEX].size():
			var uv: Vector2 = arrays[Mesh.ARRAY_TEX_UV2][j]
			if uv.x == 0.0:
				continue
			var ms := gate.time_ms + lerpf(-90, 90, uv.y)
			var point: Vector3 = course.path.station(ms).inverse() * arrays[Mesh.ARRAY_VERTEX][j]
			assert_almost_eq(point.z, 0, 0.001)
			assert_almost_eq(gate.clearance(Vector2(point.x, point.y)), -Orb.RACE_RADIUS, 0.001)
			lips += 1
		assert_eq(lips, 12)
	camera.free()


func test_seek_hide_and_reconfigure_release_the_tunnel_in_the_course_viewport() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var camera := Camera3D.new()
	tree.root.add_child(camera)
	tree.root.add_child(course)
	course.configure(package, world, camera)
	course.present(96125 - RaceCourse.PREVIEW_MS, Vector2.ZERO)
	var gallery := course._glassway
	assert_true(gallery.visible)
	course.present(104125 + RaceCourse.EXIT_MS + 1, Vector2.ZERO)
	assert_false(gallery.visible)
	course.present(98125, Vector2.ZERO)
	assert_true(gallery.visible)
	course.hide()
	assert_false(gallery.visible)
	course.show()
	course.present(100125, Vector2.ZERO)
	assert_true(gallery.visible)
	course.updraft = false
	course.configure(package, world, camera)
	assert_true(gallery.is_queued_for_deletion())
	assert_false(gallery.visible)
	assert_eq(course.approaching(96125).time_ms, 96125)
	assert_eq(course.sample(98125, Vector2.ZERO).contact_id, -1)
	course.updraft = true
	course.configure(package, world, camera)
	course.present(98125, Vector2.ZERO)
	gallery = course._glassway
	tree.root.remove_child(course)
	await tree.process_frame
	assert_false(is_instance_valid(gallery))
	camera.free()


func test_steering_three_downbeats_clears_the_tunnel_and_coasting_crashes_once_per_gate() -> void:
	course.configure(package, world, null)
	var clean := _fly(true)
	var coast := _fly(false)
	assert_true(clean.crashes.is_empty())
	assert_eq(coast.crashes, PackedInt64Array([98035, 100035, 102035]))
	assert_true(clean.distance > coast.distance)


func _fly(steer: bool) -> Dictionary:
	var flight := RaceFlight.new()
	var taps := PackedInt64Array()
	for gate in course._passage.gates:
		taps.append(gate.time_ms)
	flight.configure(taps, package.duration_ms, course.sample)
	flight.skim_boost = RaceFlight.SKIM_MPS
	flight.advance(course._passage.section.start_ms, Vector2.ZERO, false)
	var crashes := PackedInt64Array()
	for ms in range(course._passage.section.start_ms, course._passage.section.end_ms + 200, 10):
		var target := Vector2.ZERO
		if ms > taps[-1] + 215:
			target = Vector2(-0.71, -0.52)
		elif steer:
			for gate in course._passage.gates:
				if ms >= gate.time_ms - 1320 and ms <= gate.time_ms + 200:
					target = gate.center
		var delta := target - flight.xy
		var keys := Vector2(
			signf(delta.x) if absf(delta.x) > 0.26 else 0,
			signf(delta.y) if absf(delta.y) > 0.26 else 0
		)
		if not steer and ms >= taps[0] - 500 and ms <= taps[-1] + 215:
			keys = Vector2.ZERO
		for event in flight.advance(ms, keys, ms in taps):
			if event.kind == "crash":
				crashes.append(event.at_ms)
	assert_eq(flight.hits, 3)
	assert_eq(flight.misses, 0)
	return {"crashes": crashes, "distance": flight.distance_m}
