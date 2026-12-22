class_name RaceCourse
extends Control

const MIN_GAP_MS := FlightPhrases.GAP_MS
const WARNING_MS := float(FlightPhrases.WARNING_MS)
const CROSSING_MS := 90.0
const PROXIMITY_MS := 200.0
const SKIM_CLEARANCE := 0.20
const EXIT_MS := 600.0
const PREVIEW_MS := 7000.0
const STATION_COUNT := 1 + floori((PREVIEW_MS + EXIT_MS) / MIN_GAP_MS)

var moon_fork := false
var updraft := false
var path: FlightPath
var planet_center: Vector3
var planet_radius: float
var companion := Vector3.INF

var _times := PackedFloat64Array()
var _wells: Array[Crossing] = []
var _camera: Camera3D
var _gate: FlightGate
var _stations: Array[Station] = []
var _passage: Updraft
var _glassway: Glassway


class Station:
	extends Node3D

	var gate: FlightGate
	var planets: Array[CoursePlanet] = []

	func present(
		well: Crossing, frame: Transform3D, pilot: Transform3D, player: Vector3, ms: float
	) -> void:
		var delta := ms - well.time_ms
		var tint := fmod(well.time_ms * 0.000137, 1.0)
		if not well.radius:
			for planet in planets:
				planet.hide()
			if not gate:
				gate = FlightGate.new()
				add_child(gate)
			var scale_xy := Crossing.GLASS_SCALE if well.kind == "glass" else 1.0
			gate.transform = (
				frame
				* Transform3D(
					Basis.from_scale(Vector3(scale_xy, scale_xy, 1.0)),
					Vector3(well.center.x, well.center.y, 0.0)
				)
			)
			gate.show()
			gate.present(well.kind, delta, tint)
			return
		if gate:
			gate.hide()
		var count := 2 if well.paired() else 1
		for i in count:
			if planets.size() <= i:
				var sphere := CoursePlanet.new()
				add_child(sphere)
				planets.append(sphere)
			var center := well.center
			if well.paired():
				center.x += well.moon_offset * (2 * i - 1)
			planets[i].place(
				frame,
				pilot,
				player,
				center,
				well.radius,
				well.front,
				delta * 0.001,
				tint if i == 0 else 1.0 - tint,
				well.paired()
			)
		for i in range(count, planets.size()):
			planets[i].hide()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	visibility_changed.connect(clear_planet)
	tree_exiting.connect(_release)


func _release() -> void:
	clear_planet()
	if is_instance_valid(_glassway):
		_glassway.queue_free()
	_glassway = null
	for station in _stations:
		if is_instance_valid(station):
			station.queue_free()
	_stations.clear()


func clear_planet() -> void:
	_clear_focus()
	if is_instance_valid(_glassway):
		_glassway.hide()
	for station in _stations:
		if is_instance_valid(station):
			station.hide()


func _clear_focus() -> void:
	planet_radius = 0.0
	planet_center = Vector3.ZERO
	companion = Vector3.INF
	_gate = null


func configure(package: M2mPackage, world: SongWorld, camera: Camera3D, phrases := true) -> void:
	assert(WARNING_MS + EXIT_MS < MIN_GAP_MS)
	_release()
	_camera = camera
	path = FlightPath.new(world.fingerprint)
	_times.clear()
	_wells.clear()
	var timing: SongTiming = package.timing
	var marks: Array[FlightPhrases.Mark] = []
	if phrases:
		marks = FlightPhrases.build(world, timing, package.duration_ms)
	var i := 0
	for planet in _ordinary_planets(timing, world, package.duration_ms):
		while i < marks.size() and marks[i].time_ms < planet.time_ms:
			_wells.append(Crossing.from_mark(marks[i], moon_fork))
			i += 1
		if i > 0 and planet.time_ms - marks[i - 1].time_ms < MIN_GAP_MS:
			continue
		if (
			i < marks.size()
			and (
				marks[i].time_ms - planet.time_ms < MIN_GAP_MS or marks[i].start_ms < planet.time_ms
			)
		):
			continue
		_wells.append(planet)
	while i < marks.size():
		_wells.append(Crossing.from_mark(marks[i], moon_fork))
		i += 1
	_passage = null
	if updraft and phrases and not world.tracks.is_empty():
		_passage = Updraft.install(timing, package.duration_ms, _wells)
	for well in _wells:
		_times.append(well.time_ms)


func _ordinary_planets(timing: SongTiming, world: SongWorld, duration_ms: int) -> Array[Crossing]:
	var ordinary: Array[Crossing] = []
	var activity: Dictionary[int, int] = {}
	for track in world.tracks.values():
		for note in track.notes:
			var beat := roundi(timing.beat_at_ms(note.time_ms))
			activity[beat] = activity.get(beat, 0) + 1

	var beats := activity.keys()
	beats.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = world.fingerprint.seed_value
	var side := 1 if rng.randf() < 0.5 else -1
	var next_ms := MIN_GAP_MS
	for beat in beats:
		var ms := roundi(timing.ms_at_beat(beat))
		if ms < next_ms or ms + EXIT_MS > duration_ms:
			continue
		if activity[beat] < activity.get(beat + 1, 0):
			continue
		var intensity := world.fingerprint.intensity_at(ms)
		var well := Crossing.new()
		well.time_ms = ms
		well.radius = lerpf(0.87, 1.23, intensity)
		var step := ordinary.size() % 3
		if step == 0:
			side *= -1
			if not ordinary.is_empty():
				well.center = Vector2(rng.randf_range(-0.7, 0.7), rng.randf_range(-0.9, 0.9))
		else:
			well.center = Vector2(
				side * rng.randf_range(1.75, 2.0) * step, rng.randf_range(-1.6, 1.6)
			)
		if step == 2:
			well.front = side
		ordinary.append(well)
		next_ms = ms + MIN_GAP_MS + roundi(1600.0 * (1.0 - intensity))
	return ordinary


func sample(ms: float, xy: Vector2) -> Dictionary:
	var tide := _tide_at(ms)
	var well := _well_at(ms)
	var reading := {"pull": Vector2.ZERO, "contact_id": -1}
	if well:
		var delta := ms - well.time_ms
		if absf(delta) <= PROXIMITY_MS:
			_read_clearance(well, ms, xy, reading)
		var strength := smoothstep(-WARNING_MS, -CROSSING_MS, delta)
		strength *= 1.0 - smoothstep(CROSSING_MS, EXIT_MS, delta)
		reading.pull = well.gravity(xy) * strength
	if tide:
		reading.pull = Vector2.RIGHT * tide.side
	if _passage:
		_passage.sample(ms, xy, reading)
	return reading


func _read_clearance(well: Crossing, ms: float, xy: Vector2, reading: Dictionary) -> void:
	var point := Vector3(xy.x, xy.y, 0.0)
	if ms != well.time_ms:
		var frame := path.station(well.time_ms)
		var pilot := path.station(ms)
		point = frame.basis.transposed() * (pilot.origin - frame.origin + pilot.basis * point)
	var gap := well.surface_gap(point)
	if gap <= 0.000001:
		reading.contact_id = well.time_ms
	elif gap <= SKIM_CLEARANCE and absf(ms - well.time_ms) <= CROSSING_MS:
		if not well.forked or well.surface_gap(point, true) <= SKIM_CLEARANCE:
			reading.skim_id = well.time_ms


func _tide_at(ms: float) -> Crossing:
	var i := _times.bsearch(ms, false) - 1
	if i >= 0 and _wells[i].release_ms > ms:
		return _wells[i]
	return null


func approaching(ms: float) -> Crossing:
	var i := _times.bsearch(ms)
	var next := _wells[i] if i < _wells.size() else null
	if _passage:
		var gate := _passage.approaching(ms)
		if gate and (not next or gate.time_ms < next.time_ms):
			return gate
	return next


func _well_at(ms: float) -> Crossing:
	var i := _times.bsearch(ms - EXIT_MS)
	if i == _wells.size() or _wells[i].time_ms > ms + WARNING_MS:
		return null
	return _wells[i]


func _station_for_crossing(index: int) -> Station:
	return _stations[index % STATION_COUNT]


func present(ms: float, xy: Vector2) -> void:
	if not is_visible_in_tree() or not is_instance_valid(_camera) or not _camera.is_inside_tree():
		clear_planet()
		return
	if _passage:
		if not is_instance_valid(_glassway):
			_glassway = Glassway.new()
			_camera.get_viewport().add_child(_glassway)
			_glassway.build(path, _passage)
		_glassway.present(ms)
	while _stations.size() < STATION_COUNT:
		var station := Station.new()
		_camera.get_viewport().add_child(station)
		_stations.append(station)
	_clear_focus()
	var active := _well_at(ms)
	var pilot := path.station(ms)
	var player := pilot * Vector3(xy.x, xy.y, 0.0)
	var first := _times.bsearch(ms - EXIT_MS)
	var end := _times.bsearch(ms + PREVIEW_MS, false)
	for i in range(first, first + STATION_COUNT):
		var station := _station_for_crossing(i)
		station.visible = i < end
		if not station.visible:
			continue
		var well := _wells[i]
		station.present(well, path.station(well.time_ms), pilot, player, ms)
		if well != active:
			continue
		if not well.radius:
			_gate = station.gate
			continue
		var closest := 1 if well.paired() and xy.x > well.center.x else 0
		planet_center = station.planets[closest].position
		planet_radius = well.radius
		if well.paired():
			companion = station.planets[1 - closest].position
