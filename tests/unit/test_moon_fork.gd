extends TestCase

var package: M2mPackage
var world: SongWorld
var course := RaceCourse.new()


func before_each() -> void:
	package = M2mPackage.load("res://songs/dawnline/package")
	world = SongWorld.build(package, "res://songs/dawnline", [])
	course.moon_fork = true
	course.configure(package, world, null)


func after_each() -> void:
	course.free()


func test_network_keeps_the_original_saddles_and_only_solo_pairs_change() -> void:
	var standard := RaceCourse.new()
	standard.configure(package, world, null)
	assert_false(standard.moon_fork)
	assert_eq(standard._times, course._times)
	for well in standard._wells:
		var ms := well.time_ms
		var solo := course.approaching(ms)
		assert_eq(solo.kind, well.kind)
		assert_eq(solo.radius, well.radius)
		if well.paired():
			var x := 1.08 * well.side if well.kind == "exit" else 0.0
			assert_eq(well.center, Vector2(x, 0))
			assert_almost_eq(well.clearance(well.center), 0.94)
			assert_eq(standard.sample(ms, well.center), {"contact_id": -1, "pull": Vector2.ZERO})
			assert_eq(standard.sample(ms, well.center + Vector2.RIGHT).contact_id, ms)
			assert_eq(course.sample(ms, Vector2.ZERO).contact_id, ms)
		else:
			assert_eq(well.center, solo.center)
			for xy in [Vector2.ZERO, Vector2(-1, 1), Vector2(2, -2)]:
				assert_eq(course.sample(ms, xy), standard.sample(ms, xy))
	standard.free()


func test_both_rendered_moons_share_their_rims_with_gravity_and_contact() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var camera := Camera3D.new()
	tree.root.add_child(camera)
	tree.root.add_child(course)
	course.configure(package, world, camera)
	for well in course._wells:
		if not well.paired():
			continue
		var ms := well.time_ms
		var frame := course.path.station(ms)
		assert_eq(course.sample(ms, well.center).skim_id, ms)
		assert_eq(course.sample(ms, well.center).pull, Vector2.ZERO)
		for side: int in [-1, 1]:
			var moon := well.center + Vector2(2.66 * side, 0)
			var rim := moon + Vector2(0, 2.18 + Orb.RACE_RADIUS)
			course.present(ms, rim)
			var other := 2 * well.center - moon
			assert_true(
				course.planet_center.distance_to(frame * Vector3(moon.x, moon.y, 0)) < 0.001
			)
			assert_true(course.companion.distance_to(frame * Vector3(other.x, other.y, 0)) < 0.001)
			assert_eq(course.planet_radius, 2.18)
			assert_eq(course.sample(ms, rim).contact_id, ms)
			assert_true(course.sample(ms, rim).pull.is_equal_approx(Vector2(0, -1)))
			assert_true(
				well.clearance(Vector2(moon.x, RaceFlight.BOUNDS.y)) > RaceCourse.SKIM_CLEARANCE
			)
			var single := rim + Vector2(0, 0.1)
			assert_eq(course.sample(ms, single).contact_id, -1)
			assert_false(course.sample(ms, single).has("skim_id"))
	camera.free()


func test_coasting_with_gravity_does_not_thread_any_dawnline_pair() -> void:
	var flight := RaceFlight.new()
	flight.skim_boost = RaceFlight.SKIM_MPS
	flight.configure([], package.duration_ms, course.sample)
	for well in course._wells:
		if well.paired():
			flight.advance(well.time_ms - 95, Vector2.ZERO, false)
			var before := flight.skims
			flight.advance(well.time_ms + 100, Vector2.ZERO, false)
			assert_eq(flight.skims, before, str(well.time_ms))


func _approach(release_ms := 17400) -> RaceFlight:
	var flight := RaceFlight.new()
	flight.skim_boost = RaceFlight.SKIM_MPS
	flight.configure([], 24000, course.sample)
	flight.advance(3000, Vector2.ZERO, false)
	flight.advance(3600, Vector2.RIGHT, false)
	flight.advance(10000, Vector2.ZERO, false)
	flight.advance(10400, Vector2.LEFT, false)
	flight.advance(15000, Vector2.ZERO, false)
	flight.advance(15300, Vector2.LEFT, false)
	flight.advance(17200, Vector2.ZERO, false)
	flight.advance(release_ms, Vector2.LEFT, false)
	return flight


func _dive(release_ms := 17400) -> RaceFlight:
	var flight := _approach(release_ms)
	flight.advance(18900, Vector2.ZERO, false)
	flight.advance(19100, Vector2(0, -1), false)
	return flight


func test_overflight_or_thread_the_tide_exit_then_the_opposite_saddle() -> void:
	var over := _approach()
	over.advance(18500, Vector2.ZERO, false)
	over.advance(19000, Vector2.RIGHT, false)
	over.advance(19100, Vector2.ZERO, false)
	over.advance(20125, Vector2(0, 1), false)
	assert_true(over.xy.distance_to(Vector2(3.74, 2)) < 0.2)
	over.advance(21500, Vector2(0, 1), false)
	over.advance(22100, Vector2(-1, 1), false)
	over.advance(23125, Vector2(0, 1), false)
	assert_true(over.xy.distance_to(Vector2(1.58, 2)) < 0.2)
	over.advance(24000, Vector2.ZERO, false)
	assert_eq(over.collisions, 0)
	assert_eq(over.skims, 0)
	assert_almost_eq(over.distance_m, RaceFlight.CRUISE * 24)

	var thread := _dive()
	for ms: int in [20125, 23125]:
		assert_eq(thread.advance(ms + 90, Vector2.ZERO, false), [])
		assert_eq(
			thread.advance(ms + 95, Vector2.ZERO, false),
			[{"kind": "skim", "time_ms": -1, "at_ms": ms + 95.0}]
		)
		if ms == 20125:
			assert_eq(thread.surge, RaceFlight.SKIM_MPS)
			thread.advance(21500, Vector2.ZERO, false)
			thread.advance(21930, Vector2.LEFT, false)
	thread.advance(24000, Vector2.ZERO, false)
	assert_eq(thread.collisions, 0)
	assert_eq(thread.skims, 2)
	assert_true(thread.distance_m > over.distance_m + 6.0)


func test_clipping_on_entry_or_exit_cancels_the_whole_thread() -> void:
	var early := _dive(17425)
	assert_eq(early.advance(20105, Vector2.ZERO, false), [])
	assert_eq(early.advance(20110, Vector2.ZERO, false)[0].kind, "crash")
	early.advance(20215, Vector2.RIGHT, false)
	assert_eq(course.sample(20215, early.xy).contact_id, -1)
	var late := _dive()
	late.advance(20065, Vector2.ZERO, false)
	assert_eq(late.advance(20125, Vector2.RIGHT, false), [])
	assert_eq(course.sample(20125, late.xy).skim_id, 20125)
	assert_eq(late.advance(20130, Vector2.RIGHT, false)[0].kind, "crash")
	for flight in [early, late]:
		flight.advance(21000, Vector2.ZERO, false)
		assert_eq(flight.collisions, 1)
		assert_eq(flight.skims, 0)
