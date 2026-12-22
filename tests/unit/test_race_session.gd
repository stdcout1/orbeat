extends TestCase

const MAIN := preload("res://scenes/main.tscn")

var scene: Node
var game: RaceSession
var now := -1000.0


func before_each() -> void:
	scene = MAIN.instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	game = scene.get_node("Race")
	game.pilot_file = "user://pilot-test-" + Crypto.new().generate_random_bytes(16).hex_encode()
	game.menu.configure_pilot("Juno")


func after_each() -> void:
	if FileAccess.file_exists(game.pilot_file):
		DirAccess.remove_absolute(game.pilot_file)
	scene.free()


func test_title_to_play_to_results_and_replay() -> void:
	assert_true(game.menu.visible)
	assert_false(scene.get_node("World/OrbB").is_visible_in_tree())
	assert_eq(game.selection.map_id, "full.normal")
	game.menu.select_map.emit("expert")
	game.menu.enter.emit("solo", "Juno", "")
	var run := game.race
	assert_false(game.menu.visible)
	assert_true(run.hud.visible)
	assert_true(run.song.clock.song_ms <= -1450.0)
	assert_eq(run.song.clock.player.pitch_scale, 1.0)
	assert_eq(FileAccess.get_file_as_string(game.pilot_file), "Juno")
	assert_eq(game.selection.map_id, "full.expert")
	run.song.clock.time_provider = func() -> float: return now
	now = 125
	_key(KEY_K)
	assert_eq(run.flight.hits, 1)
	assert_true(run.flight.speed_mps > RaceFlight.CRUISE)
	_key(KEY_K, false)
	assert_eq(run.flight.errors, 0)
	now = game.selection.package.duration_ms
	run.song.clock._process(0)
	run._process(0)
	assert_eq(run.flight.hits + run.flight.misses, 714)
	assert_true(run.flight.finished)
	assert_true(run.flight.distance_m > 0)
	assert_true(game.race == null)
	assert_false(run.song.clock.playing)
	assert_true(game.menu.visible)
	assert_false(run.shards.visible)
	assert_eq(scene.get_node("Post").material.get_shader_parameter("race_speed"), -1.0)

	game.menu.back.emit()
	game.menu.enter.emit("solo", "Juno", "")
	assert_eq(game.race.flight.distance_m, 0.0)
	assert_eq(game.race.flight.hits, 0)
	game.menu.back.emit()
	assert_true(game.race == null)
	assert_true(game.menu.visible)


func test_practice_plays_the_main_beats_only_and_never_changes_the_next_run() -> void:
	var chart := game.selection.chart
	for mode: String in ["practice", "solo"]:
		game.menu.show_setup()
		game.menu.enter.emit(mode, "Juno", "")
		var run := game.race
		assert_false(game.menu.visible)
		assert_false(game._online)
		assert_true(run._course.moon_fork)
		assert_true(run._course.updraft)
		assert_eq(run.song.clock.player.pitch_scale, 1.0)
		assert_eq(run.hud._times.size(), 255 if mode == "practice" else 384)
		run._step(125.0, true)
		assert_eq(run.flight.pace, 32.5)
		run._step(game.selection.package.duration_ms, false)
		assert_eq(run.flight.hits, 1)
		assert_eq(run.flight.misses, run.hud._times.size() - 1)
		var heading := "Practice complete" if mode == "practice" else "Solo finish"
		assert_eq(game.menu._status_title.text, heading)
		assert_true(game.selection.chart == chart)
		assert_eq(ChartShards.race_times(chart).size(), 508)
		game.menu.back.emit()


func _key(code: Key, pressed := true, echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	event.echo = echo
	scene.get_viewport().push_input(event)


func test_k_and_l_score_independently_while_held_but_not_on_echo_or_release() -> void:
	game.menu.enter.emit("solo", "Juno", "")
	var run := game.race
	var cities := run._stage.cities
	var times := run.hud._times
	run.song.clock.time_provider = func() -> float: return now
	now = times[0]
	_key(KEY_K)
	assert_eq(run.flight.hits, 1)
	assert_eq(run._stage.cities, cities)
	now = times[1]
	_key(KEY_K, true, true)
	assert_eq(run.flight.hits, 1)
	_key(KEY_L)
	assert_eq(run.flight.hits, 2)
	assert_eq(run._stage.cities, cities)
	now = times[2]
	_key(KEY_L, true, true)
	_key(KEY_K, false)
	_key(KEY_L, false)
	assert_eq(run.flight.hits, 2)
	_key(KEY_L)
	assert_eq(run.flight.hits, 3)
	now = times[3]
	_key(KEY_K)
	assert_eq(run.flight.hits, 4)
	_key(KEY_L, false)
	_key(KEY_K, false)
	assert_eq(run.flight.errors, 0)
	assert_eq(run.flight.misses, 0)


func test_h_only_toggles_horizon_lights_and_space_no_longer_taps() -> void:
	game.menu.enter.emit("solo", "Juno", "")
	var run := game.race
	var cities := run._stage.cities
	run.song.clock.time_provider = func() -> float: return now
	now = ChartShards.race_times(game.selection.chart)[0]
	_key(KEY_SPACE)
	_key(KEY_SPACE, false)
	assert_eq(run._stage.cities, cities)
	_key(KEY_H)
	assert_eq(run._stage.cities, not cities)
	_key(KEY_H, true, true)
	assert_eq(run._stage.cities, not cities)
	_key(KEY_H, false)
	assert_eq(run._stage.cities, not cities)
	_key(KEY_H)
	_key(KEY_H, false)
	assert_eq(run._stage.cities, cities)
	assert_eq(run.flight.hits, 0)
	assert_eq(run.flight.errors, 0)


func test_tap_sends_a_wave_around_the_orb_but_not_after_an_error_or_exit() -> void:
	game.menu.enter.emit("solo", "Juno", "")
	var run := game.race
	var wave := run._wave
	assert_false(wave.is_visible_in_tree())
	var first := ChartShards.race_times(game.selection.chart)[0]
	run._step(first, true)
	assert_eq(run.hud.meter.judgement, "PERFECT")
	var start := wave.scale.x
	run._step(first + 80, false)
	assert_true(wave.is_visible_in_tree())
	assert_true(wave.scale.x > start)
	assert_eq(wave.global_position, scene.get_node("World/OrbA").global_position)
	run._step(first + 81, true)
	assert_eq(run.hud.meter.judgement, "OFF BEAT")
	assert_false(wave.is_visible_in_tree())
	game.menu.back.emit()
	assert_false(wave.is_visible_in_tree())


func test_camera_banks_into_motion_and_resets_for_the_title() -> void:
	var eye: Camera3D = scene.get_node("World/Camera3D")
	var home := eye.transform
	var angle := eye.fov
	var rest: Vector3 = scene.get_node("World/OrbA").rotation
	game.menu.enter.emit("solo", "Juno", "")
	var run := game.race
	run.flight.xy = Vector2(2.5, 1.0)
	run.flight.pace = RaceFlight.MAX_SPEED
	run._step(-2500.0, false)
	var orb: Orb = scene.get_node("World/OrbA")
	var frame := run._course.path.station(-2500.0)
	var chase := frame.affine_inverse() * eye.transform
	assert_true(chase.origin.x > 0 and chase.origin.x < run.flight.xy.x)
	assert_true(chase.origin.y > 0 and chase.origin.y < run.flight.xy.y)
	assert_true(absf(chase.basis.get_euler().z) > 0.01)
	assert_true(eye.fov > angle)
	var bounds := eye.get_viewport().get_visible_rect()
	assert_true(bounds.has_point(eye.unproject_position(orb.position)))
	assert_true(bounds.has_point(eye.unproject_position(frame * Vector3(-4.5, -2.0, 0.0))))
	var start := orb.position
	run._step(0, false)
	assert_true(orb.position.distance_to(start) > 50.0)
	assert_true(eye.position.distance_to(home.origin) > 0.5)
	game.menu.back.emit()
	assert_true(orb.rotation.is_equal_approx(rest))
	assert_eq(eye.transform, home)
	assert_almost_eq(eye.fov, angle)


func test_star_lens_and_stream_follow_the_same_planet_until_it_passes_the_eye() -> void:
	game.menu.enter.emit("solo", "Juno", "")
	var run := game.race
	var lens: ShaderMaterial = scene.get_node("Post").material
	var orb: Orb = scene.get_node("World/OrbA")
	var contact := run._course._wells[1].time_ms
	run._step(contact - 400, false)
	var center := run._course.planet_center
	assert_true(center.z < 0.0)
	assert_true(lens.get_shader_parameter("flyby_visibility") > 0.9)
	assert_true(orb.to_global(orb._flares.sink).distance_to(center) < run._course.planet_radius)
	run._step(contact + 550, false)
	assert_eq(lens.get_shader_parameter("flyby_visibility"), 0.0)
	game.menu.back.emit()
	assert_eq(orb._flares.sink, Vector3.ZERO)


func test_the_camera_keeps_a_skim_clear_after_the_orb_leaves_the_station() -> void:
	game.menu.enter.emit("solo", "Juno", "")
	var run := game.race
	var eye := run._stage.course_eye
	for ms in [8125, 20125, 23125]:
		var well := run._course._well_at(ms)
		var xy := well.center
		if not well.paired():
			xy.x += well.radius + Orb.RACE_RADIUS + 0.135
		assert_true(well.clearance(xy) > 0.0)
		for elapsed: int in [-800, -90, 0, 95, 200, 293, 350]:
			var now: int = ms + elapsed
			run.flight.advance(now, Vector2.ZERO, false)
			var turn := Vector2.LEFT * 0.004 * maxf(0.0, elapsed - 95.0)
			run.flight.xy = xy + turn
			run._step(now, false)
			if elapsed < 0:
				continue
			var pilot := game._orb.position - eye.position
			var core := asin(Orb.RACE_RADIUS / pilot.length())
			var centers := [run._course.planet_center]
			if well.paired():
				centers.append(run._course.companion)
			for center: Vector3 in centers:
				var ray := center - eye.position
				var rim := asin(well.radius / ray.length())
				assert_true(pilot.angle_to(ray) > core + rim, "overlap at %d" % now)


func test_only_solo_offers_the_high_moon_route_and_thread_boost() -> void:
	game.menu.enter.emit("solo", "Juno", "")
	var top := Vector2(-1.58, RaceFlight.BOUNDS.y)
	assert_true(game.race._course.approaching(97000) is Updraft.LightGate)
	var solo := game.race._course._well_at(20125)
	assert_true(solo.clearance(top) > 0.2)
	assert_almost_eq(game.race.flight.skim_boost, RaceFlight.SKIM_MPS)
	game.menu.back.emit()
	game._online = true
	game._prepare(game.selection)
	var shared := game.race._course._well_at(20125)
	assert_false(game.race._course.approaching(97000) is Updraft.LightGate)
	assert_true(shared.clearance(Vector2(-shared.moon_offset, top.y)) < 0.0)
	assert_eq(game.race.flight.skim_boost, 0.0)
	assert_true(game.race.hud._times.size() < 508)
	assert_true(game.race.hud._times.size() > 255)


func test_passing_between_the_moons_bends_both_sides_and_clears_them_at_once() -> void:
	game.menu.enter.emit("solo", "Juno", "")
	var run := game.race
	var lens: ShaderMaterial = scene.get_node("Post").material
	for ms in [20125, 23125, 35875]:
		run._step(ms, false)
		var moon: Vector3 = lens.get_shader_parameter("companion")
		var first: Vector2 = lens.get_shader_parameter("flyby_center_uv")
		assert_true(moon.z > 0)
		assert_true(absf(first.x - moon.x) > 0.35)
		assert_true(run._stage.heading.is_equal_approx(-run._course.path.station(ms).basis.z))
		run._step(ms + 610, false)
		assert_eq(lens.get_shader_parameter("companion"), Vector3.ZERO)
		assert_eq(lens.get_shader_parameter("flyby_proximity"), 0.0)


func test_gates_stay_at_the_crossing_while_the_camera_approaches() -> void:
	game.menu.enter.emit("solo", "Juno", "")
	var run := game.race
	var course := run._course
	for crossing: int in [12125, 39125, 67012]:
		run._step(crossing - 1000, false)
		var gate := course._gate
		assert_true(gate.is_visible_in_tree())
		var world := gate.transform
		var local := course.path.station(crossing).affine_inverse() * world
		var center := course._well_at(crossing).center
		assert_true(local.origin.distance_to(Vector3(center.x, center.y, 0)) < 0.001)
		run._step(crossing, false)
		assert_eq(world, gate.transform)
		assert_eq(course.planet_radius, 0.0)
		assert_eq(course.sample(crossing, center).contact_id, -1)
		run._step(crossing + 650, false)
		assert_false(gate.is_visible_in_tree())


func test_fusion_and_passage_leave_the_music_attack_and_lifetime_intact() -> void:
	var bus := AudioServer.get_bus_index(MusicEnergy.BUS_NAME)
	var before := AudioServer.get_bus_effect_count(bus) if bus >= 0 else 1
	game.menu.enter.emit("solo", "Juno", "")
	var run := game.race
	var first := ChartShards.race_times(game.selection.chart)[0]
	assert_eq(run.sound._water.wet, 0.0)
	run._step(first, true)
	assert_true(run.sound._strikes[0].playing)
	assert_true(run.sound._fusions[0].playing)
	assert_eq(run.sound._water.dry, 1.0)
	var pass_ms := run._course.approaching(0).time_ms
	run._step(pass_ms - 360, false)
	assert_false(run.sound._left.playing)
	run._step(pass_ms - 320, false)
	assert_true(run.sound._left.playing)
	assert_eq(run.sound._crossed, pass_ms)
	run.flight.pace = 60.0
	run._step(pass_ms - 319, false)
	assert_true(run.sound._water.wet > 0.04)
	assert_eq(run.song.clock.player.pitch_scale, 1.0)
	game.menu.back.emit()
	assert_false(run.sound._left.playing)
	assert_eq(
		AudioServer.get_bus_effect_count(AudioServer.get_bus_index(MusicEnergy.BUS_NAME)), before
	)


func test_preview_stops_on_difficulty_change_and_before_the_countdown() -> void:
	game.menu.show_setup()
	game.menu.preview_requested.emit()
	assert_true(game.preview.playing)
	assert_eq(game.preview.stream, game.selection.stream)
	game.menu.select_map.emit("hard")
	assert_false(game.preview.playing)
	assert_true(game.preview.stream == null)
	game.menu.preview_requested.emit()
	assert_true(game.preview.playing)
	game.menu.enter.emit("solo", "Juno", "")
	assert_false(game.preview.playing)
	assert_eq(game.race.song.clock.player.stream, game.selection.stream)
	assert_true(game.race.song.clock.song_ms < 0.0)


func test_escape_cannot_leave_the_import_screen_while_the_browser_reads_the_zip() -> void:
	game.menu.show_setup()
	game.library.reading = true
	game.library.reading_zip.emit()
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	game._unhandled_key_input(escape)
	assert_true(game.menu._status.is_visible_in_tree())
	assert_eq(game.menu._status_value.text, "Reading ZIP")
	assert_false(game.menu._form.is_visible_in_tree())

	game.library.reading = false
	game._unhandled_key_input(escape)
	assert_true(game.menu._form.is_visible_in_tree())
	assert_false(game.menu._status.is_visible_in_tree())


func test_import_requires_a_fresh_permission_decision_without_starting_a_race() -> void:
	game.menu.show_setup()
	for i in 2:
		game.library.imported.emit(game.library.list_songs()[0])
		assert_false(game.menu.visible)
		assert_true(game.community.shelf.visible)
		assert_eq(game.menu.get_viewport().gui_get_focus_owner().text, "Keep private")
		game.menu.enter.emit("solo", "Juno", "")
		assert_true(game.race == null)
		game.community.shelf.back.emit()
		assert_true(game.menu.visible)
		assert_false(game.community.shelf.visible)
		assert_eq(game.menu.get_viewport().gui_get_focus_owner().text, "START")


func test_library_hit_selects_the_offered_tier_without_sharing_the_builtin() -> void:
	var info := game.library.offer(game.selection, PackedByteArray())
	game.menu.select_map.emit("expert")
	game.menu.hide()
	game.community.shelf.show_page([info], 0, 1)
	game.community.shelf.download_requested.emit(info)
	assert_eq(game.selection.map_id, "full.normal")
	assert_eq(game.menu.get_viewport().gui_get_focus_owner().text, "START")
	assert_true(game.menu.visible)
	assert_false(game.community.shelf.visible)
	assert_false(game.menu._share.visible)
	game.community.shelf.publish_requested.emit()
	assert_false(game.community.shelf.visible)
	assert_false(game.community.is_processing())


func test_bad_invite_returns_to_the_title_without_starting_audio() -> void:
	game.menu.enter.emit("join", "Juno", "IIIIII")
	assert_true(game.menu.visible)
	assert_true(game.race == null)
