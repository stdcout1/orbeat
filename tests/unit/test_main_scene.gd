extends TestCase

const MAIN := preload("res://scenes/main.tscn")


func test_main_scene_starts_with_distinct_twins() -> void:
	var scene := MAIN.instantiate()
	var orb_count := 0
	for node in scene.find_children("*", "", true, false):
		if node is Orb:
			orb_count += 1
			# These nodes normally get parents in _ready(), which does not run here.
			node._geometry.free()
			node._cloud.free()
			node._dust.free()
	assert_eq(orb_count, 2, "number of Orb nodes")

	var a := scene.get_node_or_null("World/OrbA") as Orb
	var b := scene.get_node_or_null("World/OrbB") as Orb
	assert_true(a != null and b != null, "World/OrbA and World/OrbB must both be orbs")
	if a != null and b != null:
		var gap := absf(a.hue0 - b.hue0)
		assert_true(minf(gap, 1.0 - gap) >= 0.15, "hues must start at least 0.15 apart")
		assert_true(a.model != null and b.model != null and a.model != b.model, "distinct models")
		assert_true(a.params != null and b.params != null, "both orbs need params")
		if a.params != null and b.params != null:
			assert_eq(a.params.radius, b.params.radius, "shared radius")
	scene.free()


func test_opening_chord_spawns_in_stages_and_shatters_together() -> void:
	var scene := MAIN.instantiate()
	var tree := Engine.get_main_loop() as SceneTree
	scene.preview = true
	tree.root.add_child(scene)
	var field := scene.get_node_or_null("World/Shards") as ShardField
	if not field:
		fail("the song must load its shard field")
		scene.free()
		return
	var clock := scene.get_node("Song/SongClock") as SongClock
	assert_true(clock.playing, "autoplay")
	assert_eq(clock.lead_in_ms, field.max_travel_ms)
	var first_spawn := 125.0 - field.flight_at(0).travel_ms
	assert_true(clock.song_ms <= first_spawn, "the first chord gets a full approach")
	clock.seek(first_spawn)
	scene._process(0.0)
	assert_eq(field.active_count(), 1, "one tip starts before its partner")
	clock.seek(-1500.0)
	scene._process(0.0)
	assert_eq(field.active_count(), 4, "both orbs see the opening chord during the lead-in")
	var opening := field.position_at(0, clock.song_ms)
	field.advance(125.0)
	assert_eq(field.burst_count(), 4, "both notes of the opening chord shatter on each orb")
	clock.seek(-1500.0)
	scene._process(0.0)
	assert_eq(field.active_count(), 4)
	assert_eq(field.burst_count(), 0)
	assert_eq(field.position_at(0, clock.song_ms), opening)
	scene.free()


func test_every_hit_follows_both_moving_targets_and_the_sky_seeks_with_them() -> void:
	var scene := MAIN.instantiate()
	var tree := Engine.get_main_loop() as SceneTree
	scene.preview = true
	tree.root.add_child(scene)
	var clock := scene.get_node("Song/SongClock") as SongClock
	var field := scene.get_node("World/Shards") as ShardField
	var lens := scene.get_node("Post").material as ShaderMaterial
	var orbs: Array[Orb] = [scene.get_node("World/OrbA"), scene.get_node("World/OrbB")]
	var home := [orbs[0].position, orbs[1].position]
	var package := M2mPackage.load(scene.SONG) as M2mPackage
	var chart := package.load_map("full.normal") as ChartMap
	var banked := [false, false]
	for i in chart.notes.size():
		var ms := chart.notes[i].time_ms
		clock.song_ms = ms
		scene._process(0.0)
		for side in 2:
			var target := orbs[side].position
			if target.distance_to(home[side]) > 1.0:
				banked[side] = true
			assert_eq(field.position_at(2 * i + side, ms), target, "moving tip at %d" % i)
	assert_eq(banked, [true, true])
	clock.song_ms = 16125
	scene._process(0.0)
	var crossing: Vector2 = lens.get_shader_parameter("flyby_center_uv")
	assert_true(lens.get_shader_parameter("flyby_radius_heights") > 0.05)
	assert_eq(lens.get_shader_parameter("flyby_visibility"), 1.0)
	var left := orbs[0].position
	var radius: float = lens.get_shader_parameter("flyby_radius_heights")
	for elapsed in [100, 250, 400, 475]:
		clock.song_ms = 16125 + elapsed
		scene._process(0.0)
		var size: float = lens.get_shader_parameter("flyby_radius_heights")
		assert_true(size > radius, "planet must grow until it passes the camera")
		assert_eq(lens.get_shader_parameter("flyby_visibility"), 1.0)
		radius = size
	var exit: Vector2 = lens.get_shader_parameter("flyby_center_uv")
	assert_true(absf(exit.x - 0.5) > 0.5 and absf(exit.y - 0.5) > 0.5)
	assert_true(radius > 0.25)
	clock.song_ms = 7600
	scene._process(0.0)
	assert_eq(lens.get_shader_parameter("sky_breath"), 0.0)
	assert_true(field.active_count() > 0, "rest only darkens the background")
	clock.song_ms = 16125
	scene._process(0.0)
	assert_eq(lens.get_shader_parameter("flyby_center_uv"), crossing)
	assert_eq(orbs[0].position, left)
	scene.free()


func test_whole_song_uses_separate_visible_corridors_and_paired_hits() -> void:
	var scene := MAIN.instantiate()
	var tree := Engine.get_main_loop() as SceneTree
	scene.preview = true
	tree.root.add_child(scene)
	var field := scene.get_node("World/Shards") as ShardField
	var camera := scene.get_node("World/Camera3D") as Camera3D
	var frame := camera.get_viewport().get_visible_rect()
	var orbs: Array[Orb] = [scene.get_node("World/OrbA"), scene.get_node("World/OrbB")]
	var package := M2mPackage.load(scene.SONG) as M2mPackage
	var chart := package.load_map("full.normal") as ChartMap
	var corridors: Dictionary[int, Vector2] = {}
	var first_burst := 0
	for i in chart.notes.size():
		var hit := chart.notes[i].time_ms
		var left := Vector2.ZERO
		for side in 2:
			var index := 2 * i + side
			var flight := field.flight_at(index)
			var target := orbs[side].position
			assert_eq(field.position_at(index, hit - flight.travel_ms), flight.start)
			assert_eq(field.position_at(index, hit), target)
			var spawn := camera.unproject_position(flight.start)
			assert_true(frame.has_point(spawn), "spawn on camera at %d" % index)
			var offset := spawn - camera.unproject_position(target)
			var direction := offset.normalized()
			var lane := chart.notes[i].lane + 4 * side
			if not corridors.has(lane):
				corridors[lane] = direction
			assert_true(direction.dot(corridors[lane]) > 0.98, "stable lane")
			for other in range(4 * side, 4 * side + 4):
				if other != lane and corridors.has(other):
					assert_true(direction.dot(corridors[other]) < 0.9, "separate lanes")
			if side == 0:
				left = offset
			else:
				var mirror := left.normalized() * Vector2(-1, 1)
				assert_true(direction.dot(mirror) < 0.95, "different screen angles")
				assert_true(absf(left.length() - offset.length()) > 0.04 * frame.size.y)
		if i + 1 < chart.notes.size() and chart.notes[i + 1].time_ms == hit:
			continue
		while chart.notes[first_burst].time_ms <= hit - ShardField.FX_MS:
			first_burst += 1
		field.advance(hit)
		assert_eq(field.burst_count(), 2 * (i + 1 - first_burst), "bursts at %d" % hit)
	scene.free()
