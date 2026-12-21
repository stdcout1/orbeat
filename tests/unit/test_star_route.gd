extends TestCase

const SONG := "res://songs/dawnline/package"
const HOME := Vector2(1.75, -0.045)


func test_flybys_warn_then_graze_on_dawnline_instrument_onsets() -> void:
	var package := M2mPackage.load(SONG) as M2mPackage
	var route := StarRoute.build(_tracks(package), package.timing, 31)
	for hit in [125, 16125, 68125, 112125, 142125]:
		var warning := route.sample(hit - 1400.0)
		var pass_by := route.sample(hit)
		var exit := route.sample(hit + 400.0)
		assert_true(warning.visibility > 0.5 and warning.approach < 0.5)
		assert_true(absf(warning.obstacle.x) < 0.5)
		assert_almost_eq(pass_by.approach, 0.75)
		assert_eq(pass_by.visibility, 1.0)
		var home := HOME if pass_by.obstacle.x > 0 else -HOME
		var pilot := pass_by.right if home.x > 0 else pass_by.left
		var entry := warning.right if home.x > 0 else warning.left
		assert_true(home.distance_to(pass_by.obstacle) < 0.25)
		assert_true(entry.distance_to(pilot) > 1.0)
		var clearance := (home + pilot).distance_to(pass_by.obstacle)
		assert_true(clearance > 1.4 and clearance < 1.6)
		assert_true(exit.approach > 0.75 and exit.visibility == 1.0)
		assert_true(absf(exit.obstacle.x) > 5.9)
		assert_true(exit.radius > pass_by.radius * 3.0)
		assert_eq(exit.seed_fraction, pass_by.seed_fraction)
		assert_eq(route.sample(hit + 800.0).visibility, 0.0)


func test_dawnline_paths_and_visible_lens_stay_clear_and_continuous_at_60_hz() -> void:
	var package := M2mPackage.load(SONG) as M2mPackage
	var route := StarRoute.build(_tracks(package), package.timing, 31)
	var previous := route.sample(-2000.0)
	var left_passes := 0
	var right_passes := 0
	var left_path := Rect2()
	var right_path := Rect2()
	var frame_ms := 1000.0 / 60.0
	for frame in range(-120, ceili(package.duration_ms / frame_ms) + 1):
		var pose := route.sample(frame * frame_ms)
		var left := pose.left - HOME
		var right := pose.right + HOME
		left_path = left_path.expand(pose.left)
		right_path = right_path.expand(pose.right)
		var reach := pose.left.abs().max(pose.right.abs())
		assert_true(reach.x <= 0.85 and reach.y <= 1.35, "orb out of bounds")
		assert_true(left.distance_to(right) >= 3.35, "clouds too close")
		assert_true(previous.left.distance_to(pose.left) < 0.06, "left orb jumped")
		assert_true(previous.right.distance_to(pose.right) < 0.06, "right orb jumped")
		assert_true(0.0 <= pose.approach and pose.approach <= 1.0, "invalid lens phase")
		assert_true(0.0 <= pose.visibility and pose.visibility <= 1.0, "invalid lens fade")
		assert_true(absf(pose.visibility - previous.visibility) < 0.1, "lens flickered")
		if pose.visibility > 0.0:
			var gap := minf(left.distance_to(pose.obstacle), right.distance_to(pose.obstacle))
			assert_true(gap > 1.25, "lens hit an orb")
			if previous.visibility > 0.0:
				assert_true(pose.approach >= previous.approach, "visible lens reset")
				var step := previous.obstacle.distance_to(pose.obstacle)
				if pose.approach <= 0.75:
					assert_true(step < 0.17, "lens jumped on approach")
				else:
					assert_true(pose.radius >= previous.radius, "planet shrank on exit")
					assert_true(step < pose.radius * 0.7, "lens jumped on exit")
					if pose.visibility < 1.0:
						var edge := pose.obstacle.abs() - Vector2(6.0, 3.37)
						assert_true(
							edge.max(Vector2.ZERO).length() > pose.radius, "faded on screen"
						)
			if previous.approach < 0.75 and pose.approach >= 0.75:
				assert_true(gap > 1.4 and gap < 1.6, "expected a near miss")
				if pose.obstacle.x < 0.0:
					left_passes += 1
				else:
					right_passes += 1
		if not failures.is_empty():
			fail("at %.2f ms" % (frame * frame_ms))
			return
		previous = pose
	assert_true(left_passes > 10 and right_passes > 10, "both orbs should dodge repeatedly")
	for path in [left_path, right_path]:
		assert_true(path.size.x > 0.9 and path.size.y > 2.0, "expected a sweeping arc")


func test_one_unpitched_track_replays_after_seeks_and_changes_with_seed() -> void:
	var package := M2mPackage.load(SONG) as M2mPackage
	var kick := package.load_map(package.find_map("drums", "normal", "kick", 1).id) as ChartMap
	for note in kick.notes:
		note.strength = NAN
	var tracks: Dictionary[String, ChartMap] = {"kick": kick}
	var route := StarRoute.build(tracks, package.timing, 31)
	var alternate := StarRoute.build(tracks, package.timing, 42)
	var first := kick.notes[0].time_ms
	assert_almost_eq(route.sample(first).approach, 0.75)
	assert_true(route.sample(first).left != alternate.sample(first).left)
	for ms in [first, 130125.5, -400.0, 16125.25, first]:
		var pose := route.sample(ms)
		var expected := StarRoute.build(tracks, package.timing, 31).sample(ms)
		assert_eq(pose.left, expected.left)
		assert_eq(pose.right, expected.right)
		assert_eq(pose.obstacle, expected.obstacle)
		assert_eq(pose.visibility, expected.visibility)
		assert_eq(pose.approach, expected.approach)


func test_tightly_spaced_passes_spread_dodges_without_locking_to_one_pattern() -> void:
	var package := M2mPackage.load(SONG) as M2mPackage
	var track := ChartMap.new()
	for i in 48:
		var note := ChartNote.new()
		note.time_ms = i * 2800
		track.notes.append(note)
	var tracks: Dictionary[String, ChartMap] = {"kick": track}
	var patterns := {}
	for seed_value in 16:
		var route := StarRoute.build(tracks, package.timing, seed_value)
		var balance := 0
		var streak := 0
		var previous := 0
		var pattern := ""
		for note in track.notes:
			var pose := route.sample(note.time_ms)
			assert_eq(pose.approach, 0.75)
			var side := int(signf(pose.obstacle.x))
			balance += side
			streak = streak + 1 if previous == side else 1
			assert_true(absi(balance) <= 4, "unbalanced flybys")
			assert_true(streak <= 3, "repeated flybys on one side")
			pattern += "S" if previous == side else "X"
			previous = side
			if not failures.is_empty():
				return
		patterns[pattern] = true
	assert_true(patterns.size() >= 12, "timing must not dictate the same route for every seed")


func test_no_tracks_leaves_orbs_at_home() -> void:
	var package := M2mPackage.load(SONG) as M2mPackage
	var route := StarRoute.build({}, package.timing, 0)
	for ms in [-2000.0, 0.0, 16125.0, package.duration_ms]:
		var pose := route.sample(ms)
		assert_eq(pose.left, Vector2.ZERO)
		assert_eq(pose.right, Vector2.ZERO)
		assert_eq(pose.visibility, 0.0)


func _tracks(package: M2mPackage) -> Dictionary[String, ChartMap]:
	var tracks: Dictionary[String, ChartMap] = {}
	for piece in ["kick", "snare", "hihat", "ride", "cymbal"]:
		tracks[piece] = package.load_map(package.find_map("drums", "normal", piece, 1).id)
	for part in ["bass", "guitar", "vocals"]:
		tracks[part] = package.load_map(package.find_map(part, "normal").id)
	return tracks
