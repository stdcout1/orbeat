class_name RaceRun
extends Node

signal completed

enum Mode { SOLO, PRACTICE, ONLINE }

const LEAD_MS := 3000

var mode: Mode

var song := SongStage.new()
var flight := RaceFlight.new()
var hud := RaceHud.new()
var shards := ShardField.new()
var sound := OrbitSound.new()
var pack := RacePack.new()

var _course := RaceCourse.new()
var _wave := Strike.new()
var _current := StarCurrent.new()
var _view: FlightView
var _selection: SongLibrary.Course
var _stage: OrbStage
var _orb: Orb
var _rest: Basis
var _world: SongWorld
var _hue: float
var _started := false
var _response_motion := 1.0 if "--soft-kick" in OS.get_cmdline_user_args() else 2.0
var _ms := -INF
var _frames := FlightFrames.new()
var _timeline: JavaScriptObject


func _ready() -> void:
	if OS.has_feature("web"):
		_timeline = JavaScriptBridge.get_interface("document").timeline
	add_child(song)
	add_child(sound)
	add_child(pack)
	add_child(_course)
	add_child(hud)
	_course.hide()
	song.clock.finished.connect(_finish)


func prepare(
	selection: SongLibrary.Course,
	stage: OrbStage,
	camera: Camera3D,
	orb: Orb,
	hue: float,
	kind: Mode
) -> void:
	mode = kind
	var solo := mode != Mode.ONLINE
	_selection = selection
	_stage = stage
	_orb = orb
	_rest = orb.basis.orthonormalized()
	_hue = hue
	var package := selection.package
	var directory := (
		SongLibrary.BUILTIN.get_base_dir() if selection.package_dir == SongLibrary.BUILTIN else ""
	)
	_world = SongWorld.build(package, directory, [], selection.chart)
	_course.moon_fork = solo
	_course.updraft = solo
	flight.skim_boost = RaceFlight.SKIM_MPS if solo else 0.0
	_course.configure(package, _world, stage.course_eye)
	var rhythm := RaceRhythm.new(selection.chart, package.timing, _course, mode == Mode.PRACTICE)
	flight.configure(rhythm.times, package.duration_ms, _course.sample, rhythm.accents)
	_view = FlightView.new(camera, _course)
	stage.course_eye.get_viewport().add_child(_current)
	_current.build(_course.path, _world.fingerprint.tone)
	_current.hide()
	camera.get_viewport().add_child(_wave)
	camera.get_viewport().add_child(shards)
	shards.configure_solo(selection.chart, hue, rhythm.times)
	flight.weight = shards.solo_mass
	sound.configure(selection.chart, _world, package.timing)
	hud.configure(selection, flight, rhythm.times, mode == Mode.PRACTICE)


func join_pack(camera: Camera3D, id: int, seats: Array) -> void:
	for seat: Dictionary in seats:
		if seat.id == id:
			_hue = seat.hue / 360.0
	hud.pilots = seats.size()
	pack.configure(camera, hud, id, seats, _selection.package.duration_ms)


func start(lead_ms: int) -> void:
	sound.enter(_world.fingerprint.trip)
	song.clock.player.volume_linear = 0.61
	song.clock.lead_in_ms = lead_ms
	song.start_stream(_selection.stream, [_orb], _selection.package.timing)
	_orb.scale = Vector3.ONE
	_course.show()
	_current.show()
	if WebDetail.fast and _course.moon_fork:
		RaceWarmup.prime_moons(
			_stage.course_eye.get_viewport(), _course.path.station(song.clock.song_ms)
		)
	_started = true
	_step(song.clock.song_ms, false)
	print("Race started: %s, %s" % [_selection.title, _selection.map_id])


func stop() -> void:
	_started = false
	song.clock.stop()
	sound.stop()
	pack.stop()
	song.music_energy.targets.clear()
	_course.hide()
	hud.hide()
	shards.hide()
	_wave.hide()
	_current.hide()
	_orb.absorb([], Basis.IDENTITY, 0.0)
	_stage._lens.set_shader_parameter(&"surge", 0.0)
	_stage._lens.set_shader_parameter(&"response", Vector3.ONE)
	_orb.basis = _rest
	_view.reset()


func _exit_tree() -> void:
	for visual in [shards, _wave, _current]:
		if is_instance_valid(visual):
			visual.queue_free()


func _input(event: InputEvent) -> void:
	if not _started or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_V:
		_view.momentum = not _view.momentum
	if event.keycode == KEY_X:
		_view.soft_lens = not _view.soft_lens
	if event.keycode == KEY_H:
		_stage.cities = not _stage.cities
	if event.keycode == KEY_G:
		_stage.coarse = not _stage.coarse
	if event.keycode == KEY_K or event.keycode == KEY_L:
		get_viewport().set_input_as_handled()
		_step(song.clock.input_ms(), true)


func _steer() -> Vector2:
	var left := Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
	var right := Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
	var up := Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
	var down := Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	return Vector2(int(right) - int(left), int(up) - int(down))


func _process(_delta: float) -> void:
	if _started:
		_step(song.clock.song_ms, false)


func _finish() -> void:
	if _started:
		_step(_selection.package.duration_ms, false)


func _step(ms: float, press: bool) -> void:
	_ms = maxf(_ms, ms)
	for event in flight.advance(_ms, _steer(), press):
		var pearl: ShardField.Pearl
		if event.time_ms >= 0:
			pearl = shards.judge_solo(event.time_ms, event.kind != "miss", event.at_ms)
		if _ms - event.at_ms < 80.0:
			sound.judge(
				event.kind, event.time_ms, pearl.mass if pearl else 1, pearl.lead if pearl else null
			)
		if event.kind != "skim":
			_wave.judge(event)
		hud.meter.judge(event)
	sound.travel(_ms, flight, _course.approaching(_ms))
	_present(_frame_time())
	if flight.finished:
		_started = false
		completed.emit()


func _frame_time() -> float:
	if _timeline == null or song.clock.time_provider.is_valid():
		return _ms
	var stamp: Variant = _timeline.currentTime
	if not stamp is float and not stamp is int:
		return _ms
	var next := _course.approaching(_ms - FlightFrames.APPROACH_MS)
	return _frames.sample(_ms, stamp, next.time_ms if next else INF)


func _present(view_ms: float) -> void:
	var station := _course.path.station(view_ms)
	var local := Vector3(flight.xy.x, flight.xy.y, 0.0)
	_view.follow(view_ms, flight, station)
	_current.present(view_ms, flight.speed01)
	_orb.transform = station * Transform3D(_rest, local)
	_course.present(view_ms, flight.xy)
	var pull := flight.pull + pack.present(_ms, station, flight)
	_orb.set_race(_hue, pull, _course.planet_center, _course.planet_radius, station.basis)
	shards.transform = station
	shards.advance_solo(_ms, local)
	var charge := _wave.present(_ms, _orb.position, _hue)
	var bloom := flight.bloom(_ms)
	_orb.absorb(shards.wisps, station.basis, charge * (1.0 + 0.43 * bloom), shards.infusion)
	_wave.scale *= 1.0 + 0.74 * bloom
	_stage._lens.set_shader_parameter(&"surge", bloom * 0.42 if _view.soft_lens else 0.0)
	_stage.heading = -station.basis.z
	var distance := flight.distance_m + (view_ms - _ms) * flight.speed_mps * 0.001
	_stage.show_race(_world, view_ms, flight.speed01, maxf(distance, 0.0))
	_stage.bend_stars(_course.planet_center, _course.planet_radius, _course.companion)
	hud.present(_ms)
	_stage._lens.set_shader_parameter(&"response", hud.meter.response)
	_stage._lens.set_shader_parameter(
		&"response_motion", _response_motion if _view.soft_lens else 0.0
	)
