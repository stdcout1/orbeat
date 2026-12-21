extends TestCase

var course: RaceCourse


func before_each() -> void:
	var package := M2mPackage.load("res://songs/dawnline/package") as M2mPackage
	course = RaceCourse.new()
	course.configure(package, SongWorld.build(package, "", []), null)


func after_each() -> void:
	course.free()


func test_gap_fill_leaves_every_phrase_and_breathing_space_intact() -> void:
	var previous := 0
	var marks := 0
	var open := 0
	var groups := {}
	for well in course._wells:
		assert_true(well.time_ms - previous >= RaceCourse.MIN_GAP_MS)
		previous = well.time_ms
		if well.family.is_empty():
			open += 1
		else:
			marks += 1
			groups[well.start_ms] = groups.get(well.start_ms, []) + [well.kind]
	assert_eq(groups[12125], ["glass", "tide", "exit", "moons"])
	assert_eq(groups[26625], ["stone", "stone", "stone", "moons", "slit"])
	assert_eq(groups[60125], ["glass", "slit", "eye"])
	assert_eq(marks, 31)
	assert_eq(open, 2)


func test_surf_carries_then_releases_at_the_bass_tail_before_the_saddle() -> void:
	for ms in [16125, 17000, 18000, 19000, 19624]:
		assert_eq(course.sample(ms, Vector2.ZERO).pull, Vector2.RIGHT)
	var exit := course._well_at(20125)
	assert_eq(course.sample(19625, exit.center).pull, Vector2.ZERO)
	assert_eq(course.sample(20125, exit.center).contact_id, -1)
	assert_eq(course.sample(20125, exit.center + Vector2.RIGHT).contact_id, 20125)
	assert_eq(course.sample(20125, exit.center + Vector2.LEFT).contact_id, 20125)
	var flight := RaceFlight.new()
	flight.configure([], 20125, course.sample)
	flight.advance(18275, Vector2.ZERO, false)
	var x := flight.xy.x
	flight.advance(19625, Vector2.ZERO, false)
	assert_true(flight.xy.x - x > 0.88)
	assert_eq(course.sample(23125, Vector2.ZERO).pull, Vector2.ZERO)


func test_weave_forces_the_three_turns_even_at_the_corners() -> void:
	var side := 1.0
	for ms in [26625, 29625, 32625]:
		for y in [-2.0, 0.0, 2.0]:
			assert_eq(course.sample(ms, Vector2(4.5 * side, y)).contact_id, ms)
			assert_eq(course.sample(ms, Vector2(-2.25 * side, y)).contact_id, -1)
		side = -side


func test_settle_shape_edges_account_for_core_and_dont_charge_twice() -> void:
	var glass := course._well_at(60125)
	assert_eq(course.sample(60125, glass.center).contact_id, -1)
	assert_eq(course.sample(60125, glass.center + Vector2(0, -0.819)).contact_id, -1)
	assert_eq(course.sample(60125, glass.center + Vector2(0, -0.821)).contact_id, 60125)
	assert_eq(course.sample(60125, glass.center + Vector2(0, 1.639)).contact_id, -1)
	assert_eq(course.sample(60125, glass.center + Vector2(0, 1.641)).contact_id, 60125)
	var slit := course._well_at(63625)
	for x in [-4.5, 0.0, 4.5]:
		assert_eq(course.sample(63625, slit.center + Vector2(x, .799)).contact_id, -1)
		assert_eq(course.sample(63625, slit.center + Vector2(x, .801)).contact_id, 63625)
	var eye := course._well_at(67012)
	assert_true(eye.center.y > .9)
	for axis in [Vector2.LEFT, Vector2.RIGHT, Vector2.ONE.normalized()]:
		assert_eq(course.sample(67012, eye.center + axis * .919).contact_id, -1)
		assert_eq(course.sample(67012, eye.center + axis * .921).contact_id, 67012)
	var flight := RaceFlight.new()
	var only_eye := func(ms: float, xy: Vector2) -> Dictionary:
		return course.sample(ms, xy) if ms >= 66500 else {"pull": Vector2.ZERO, "contact_id": -1}
	flight.configure([], 67200, only_eye)
	flight.advance(67200, Vector2.ZERO, false)
	assert_eq(flight.collisions, 1)
