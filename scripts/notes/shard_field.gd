class_name ShardField
extends Node3D
## Feed sorted [time_ms, lane, Kind] rows once, then sample the absolute song clock.
## Lane endpoints are local to the field. In a race the endpoint is the moving core.

enum Kind { SMASH, SLICE, COMBO }
enum Impact { NONE, SHATTER, BOUNCE, ABSORB, ESCAPE }
enum Voice { OTHER, KICK, SNARE, HIHAT, CYMBAL, RIDE, TOM, BASS, GUITAR, VOCALS }

const MODELS := [
	preload("res://models/notes/smash.glb"),
	preload("res://models/notes/slice.glb"),
	preload("res://models/notes/combo.glb"),
]
const HUES := [0.015, 0.44, 0.74]
const FX_MS := 650.0
const SOLO_TRAVEL_MS := 1450.0
const PEARL_RADIUS := 0.22
const PEARL_SCALE := [1.0, 1.7, 2.1]
const VOICE_HUES := {
	Voice.OTHER: 0.59,
	Voice.KICK: 0.065,
	Voice.SNARE: 0.515,
	Voice.HIHAT: 0.25,
	Voice.CYMBAL: 0.138,
	Voice.RIDE: 0.438,
	Voice.TOM: 0.986,
	Voice.BASS: 0.67,
	Voice.GUITAR: 0.777,
	Voice.VOCALS: 0.90,
}
const CHARGE_MS := 360.0
const FEED_MS := 280.0
const HIGHLIGHT_FADE_MS := 90.0
const SOLO_LATE_MS := float(RaceFlight.WINDOW_MS)
const REBOUND := -1.0

@export_enum("Off", "Conjunction", "Eclipse") var charge_style: int = 2

var shard_material := ShaderMaterial.new()
var max_travel_ms := 0.0
var wisps := PackedVector3Array()
var infusion := Vector2.ZERO
var _solo := false
var _max_late_ms := 0.0
var _times := PackedFloat64Array()
var _notes: Array[Note] = []
var _targets := PackedVector3Array()
var _crystals: Array[Batch] = []
var _trails: Batch
var _bursts: Batch
var _charges: Batch


class Flight:
	var start: Vector3
	var travel_ms: float
	var hue: float

	func _init(from: Vector3, duration_ms: float, tint: float) -> void:
		assert(duration_ms > 0.0)
		start = from
		travel_ms = duration_ms
		hue = tint


class Chord:
	var voices: Array[Voice] = []
	var lead: ChartNote
	var _ms := -1
	var _lanes: Dictionary[int, bool] = {}

	func add(row: ChartNote, voice: Voice) -> void:
		if _ms != row.time_ms:
			_ms = row.time_ms
			lead = row
			_lanes.clear()
			voices.clear()
		if not _lanes.has(row.lane):
			_lanes[row.lane] = true
			voices.append(voice)


class Pearl:
	const UPPER_HARMONIC := 0.085
	const LOWER_HARMONIC := 0.075
	var mass := 0
	var charge_ms := CHARGE_MS
	var lead: ChartNote
	var voice: Voice
	var tones: Color

	func consider(chord: Array[Voice], first: ChartNote) -> void:
		if chord.size() <= mass:
			return
		mass = chord.size()
		lead = first
		voice = chord[0]
		var hue: float = VOICE_HUES[voice]
		var second: float = VOICE_HUES[chord[1]] if mass >= 2 else hue
		var third: float = VOICE_HUES[chord[2]] if mass >= 3 else hue
		tones = Color(
			hue,
			fposmod(hue + UPPER_HARMONIC, 1.0) if second == hue else second,
			fposmod(hue - LOWER_HARMONIC, 1.0) if third == hue else third,
			minf(1.0, (mass - 1) * 0.5)
		)


class Note:
	var pearl: Pearl
	var kind: Kind
	var flight: Flight
	var lane: int
	var phase: float
	var impact := Impact.NONE
	var effect_start_ms: float
	var captured_from: Vector3

	func _init(family: Kind, profile: Flight, corridor: int, target: Vector3) -> void:
		kind = family
		flight = profile
		lane = corridor
		var direction := flight.start.direction_to(target)
		phase = direction.x * 4.0 + direction.y * 7.0 + kind

	func incoming_at(ms: float) -> float:
		return ms if impact == Impact.NONE else minf(ms, effect_start_ms)

	func axis(target: Vector3) -> Basis:
		var direction := flight.start.direction_to(target)
		var up := Vector3.BACK if absf(direction.z) < 0.99 else Vector3.UP
		var across := direction.cross(up).normalized()
		return Basis(across, direction, across.cross(direction))


class Batch:
	extends MultiMeshInstance3D

	var used := 0
	var length: float

	func _init(mesh: Mesh, material: ShaderMaterial, capacity: int, colors := false) -> void:
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		material_override = material
		length = mesh.get_aabb().size.y
		multimesh = MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_custom_data = true
		multimesh.use_colors = colors
		multimesh.mesh = mesh
		multimesh.instance_count = capacity
		multimesh.visible_instance_count = 0

	func draw(pose: Transform3D, data: Color, tones := Color.WHITE) -> void:
		multimesh.set_instance_transform(used, pose)
		multimesh.set_instance_custom_data(used, data)
		if multimesh.use_colors:
			multimesh.set_instance_color(used, tones)
		used += 1

	func present() -> void:
		multimesh.visible_instance_count = used
		used = 0


func configure(
	rows: Array, starts: PackedVector3Array, targets: PackedVector3Array, travel_ms := 1800.0
) -> void:
	assert(travel_ms > 0.0 and starts.size() == targets.size())
	var flights: Array[Flight] = []
	for row: Array in rows:
		flights.append(Flight.new(starts[row[1]], travel_ms, HUES[row[2]]))
	configure_flights(rows, flights, targets)


func configure_flights(rows: Array, flights: Array[Flight], targets: PackedVector3Array) -> void:
	assert(rows.size() == flights.size())
	_times.clear()
	_notes.clear()
	_targets = targets.duplicate()
	for i in rows.size():
		var row: Array = rows[i]
		var time: float = row[0]
		var lane: int = row[1]
		assert(_times.is_empty() or time >= _times[-1], "notes must be sorted by time")
		assert(lane >= 0 and lane < targets.size() and flights[i].start != targets[lane])
		assert(row[2] in Kind.values())
		_times.append(time)
		var note := Note.new(row[2], flights[i], lane, targets[lane])
		_notes.append(note)
	_size_pool(false)


func _voice(chart: ChartMap, row: ChartNote) -> Voice:
	var part := row.part if not row.part.is_empty() else chart.part
	var piece := row.piece if not row.piece.is_empty() else chart.piece
	var instrument := piece if part in ["drums", "full", ""] and not piece.is_empty() else part
	return Voice.get(instrument.to_upper(), Voice.OTHER)


func configure_solo(chart: ChartMap, _hue: float, starts := PackedInt64Array()) -> void:
	_times.clear()
	_notes.clear()
	_targets = PackedVector3Array([Vector3.ZERO])
	var group := -1
	var pearl: Pearl
	var chord := Chord.new()
	for row in chart.notes:
		var onset := row.time_ms
		if not starts.is_empty():
			var slot := starts.bsearch(onset, false) - 1
			if slot < 0 or onset - starts[slot] >= ChartShards.GROUP_MS:
				continue
			onset = starts[slot]
		var first := _times.is_empty() or _times[-1] != onset
		if first:
			group += 1
			pearl = Pearl.new()
			if not _times.is_empty():
				pearl.charge_ms = minf(CHARGE_MS, onset - _times[-1])
		var voice := _voice(chart, row)
		chord.add(row, voice)
		pearl.consider(chord.voices, chord.lead)
		_append_source_row(chart, row, onset, group, voice, pearl if first else null)
	_size_pool(true)


func _append_source_row(
	chart: ChartMap, row: ChartNote, onset: int, group: int, voice: Voice, head: Pearl
) -> void:
	var turn := group * 2.4
	var ray := Vector2.from_angle(TAU * (row.lane + 0.5) / chart.lane_count + turn)
	var edge := ray / maxf(absf(ray.x), absf(ray.y))
	var start := Vector3(11.0 * edge.x, 6.5 * edge.y, -8.0)
	var flight := Flight.new(start, SOLO_TRAVEL_MS, VOICE_HUES[voice])
	var kind := Kind.SMASH if row.part == "drums" else Kind.SLICE
	var note := Note.new(kind, flight, 0, Vector3.ZERO)
	note.pearl = head
	_times.append(onset)
	_notes.append(note)


## Query by the playable onset, not the tap timestamp. Visual size caps at three, mass does not.
func solo_mass(time_ms: int) -> int:
	var first := _times.bsearch(time_ms)
	if not _solo or first == _times.size() or _times[first] != time_ms:
		return 1
	return _notes[first].pearl.mass


func judge_solo(time_ms: int, hit: bool, at_ms: float) -> Pearl:
	var first := _times.bsearch(time_ms)
	if first == _times.size() or _times[first] != time_ms:
		return null
	_max_late_ms = maxf(_max_late_ms, at_ms - time_ms)
	var note := _notes[first]
	note.impact = Impact.ABSORB if hit else Impact.ESCAPE
	note.captured_from = note.flight.start - _targets[0]
	note.effect_start_ms = at_ms
	return note.pearl


func advance_solo(ms: float, target: Vector3) -> void:
	aim(0, target)
	advance(ms)


## Schedule the response before sampling the frame that crosses this note.
## The chart timestamp anchors the effect even if that frame is late.
func shatter(index: int) -> void:
	_notes[index].impact = Impact.SHATTER
	_notes[index].effect_start_ms = _times[index]


func bounce(index: int) -> void:
	_notes[index].impact = Impact.BOUNCE
	_notes[index].effect_start_ms = _times[index]


func aim(lane: int, target: Vector3) -> void:
	_targets[lane] = target


func flight_at(index: int) -> Flight:
	return _notes[index].flight


func position_at(index: int, song_ms: float) -> Vector3:
	var note := _notes[index]
	var remaining := maxf(_times[index] - song_ms, 0.0)
	if remaining >= note.flight.travel_ms:
		return note.flight.start
	return _targets[note.lane].lerp(note.flight.start, remaining / note.flight.travel_ms)


func advance(song_ms: float) -> void:
	wisps.clear()
	infusion = Vector2.ZERO
	var first := _times.bsearch(song_ms - FX_MS - _max_late_ms, false)
	var end := _times.bsearch(song_ms + max_travel_ms, false)
	if end - first > pool_capacity():
		var batches := _crystals + [_trails, _bursts]
		if _solo:
			batches.append(_charges)
		for batch: Batch in batches:
			batch.multimesh.instance_count = end - first
	var highlights := 2.0
	for i in range(first, end):
		var note := _notes[i]
		var elapsed := song_ms - _times[i]
		if elapsed < -note.flight.travel_ms:
			continue
		var pending := note.impact == Impact.NONE
		if pending and elapsed > (SOLO_LATE_MS if _solo else 0.0):
			continue
		if _solo:
			if note.pearl:
				_pearl(i, song_ms, clampf(highlights, 0.0, 1.0) if pending else 0.0)
				highlights -= 1.0
				if not pending:
					highlights += smoothstep(0.0, HIGHLIGHT_FADE_MS, song_ms - note.effect_start_ms)
			continue
		if pending or song_ms < note.effect_start_ms:
			_fly(i, song_ms, minf(1.0, 1.0 + elapsed / note.flight.travel_ms))
			continue
		var age := (song_ms - note.effect_start_ms) / FX_MS
		if age >= 1.0:
			continue
		if note.impact == Impact.SHATTER:
			_bursts.draw(
				Transform3D(Basis.IDENTITY, _targets[note.lane]),
				Color(note.flight.hue, age, note.phase, 1.0 if note.kind == Kind.COMBO else 0.66)
			)
		elif note.impact == Impact.BOUNCE:
			_rebound(note, age)
	for batch in _crystals:
		batch.present()
	_trails.present()
	_bursts.present()
	if _solo:
		_charges.present()


func active_count() -> int:
	var count := 0
	for batch in _crystals:
		count += batch.multimesh.visible_instance_count
	return count


func burst_count() -> int:
	return _bursts.multimesh.visible_instance_count


func pool_capacity() -> int:
	return _trails.multimesh.instance_count


func _charge_at(index: int, ms: float) -> Color:
	var note := _notes[index]
	var elapsed := ms - _times[index]
	var lead := note.pearl.charge_ms
	if charge_style == 0 or elapsed <= -lead or elapsed >= SOLO_LATE_MS:
		return Color.TRANSPARENT
	var offset := note.incoming_at(ms) - _times[index]
	var phase := 1.0 + offset / (lead if offset < 0.0 else SOLO_LATE_MS)
	var fade := 1.0 - smoothstep(0.0, SOLO_LATE_MS, elapsed)
	var light := 0.0
	if maxf(absf(elapsed), absf(offset)) <= RaceFlight.PERFECT_MS:
		light = 1.0 - 0.5 * absf(offset) / RaceFlight.PERFECT_MS
	if note.impact != Impact.NONE and ms >= note.effect_start_ms:
		if note.impact == Impact.ESCAPE:
			return Color.TRANSPARENT
		fade *= (
			1.0 - smoothstep(0.0, SOLO_LATE_MS - RaceFlight.PERFECT_MS, ms - note.effect_start_ms)
		)
		if absf(offset) <= RaceFlight.PERFECT_MS:
			phase = 1.0
	return Color(phase, light, charge_style, smoothstep(0.0, 0.25, phase) * fade)


func _pearl(index: int, ms: float, highlight: float) -> void:
	var charge := _charge_at(index, ms)
	if charge.a > 0.0:
		_charges.draw(Transform3D(Basis.IDENTITY, _targets[0]), charge)
	var note := _notes[index]
	var since := ms - note.effect_start_ms if note.impact != Impact.NONE else -1.0
	if since >= FX_MS:
		return
	var sample_ms := note.incoming_at(ms)
	var progress := minf(1.0, 1.0 + (sample_ms - _times[index]) / note.flight.travel_ms)
	var target := _targets[0]
	var approach := note.captured_from if since >= 0.0 else note.flight.start - target
	var ray := Vector3(approach.x, approach.y, 0.0).normalized()
	var weight := note.pearl.tones.a
	var size: float = PEARL_SCALE[mini(note.pearl.mass, 3) - 1]
	var rim := ray * (Orb.RACE_RADIUS + PEARL_RADIUS * size + 0.18)
	var offset := approach.lerp(rim, progress)
	var batch := _crystals[0]
	var opacity := smoothstep(0.0, 0.1, progress)
	var phase := 0.0
	var shape := Basis.IDENTITY
	if since >= 0.0 and note.impact == Impact.ABSORB:
		batch = _bursts
		phase = minf(since / FEED_MS, 1.0)
		var land := 1.0 - pow(1.0 - minf(phase / 0.32, 1.0), 2.0)
		var tug := smoothstep(0.0, 0.19, phase) * (1.0 - smoothstep(0.19, 0.47, phase))
		var snap := smoothstep(0.43, 0.97, phase)
		offset = offset.lerp(rim, land) * (1.0 - 0.19 * tug - snap * snap)
		var reach := smoothstep(0.0, 0.16, phase) * (1.0 - smoothstep(0.59, 0.92, phase))
		if reach > 0.0:
			wisps.append(ray * reach)
			var stretch := reach * (0.38 + 0.62 * smoothstep(0.24, 0.69, phase))
			var axis := Basis(ray, Vector3.BACK.cross(ray), Vector3.BACK)
			shape = (
				axis.scaled_local(Vector3(1.0 + 0.66 * stretch, 1.0 - 0.33 * stretch, 1.0))
				* axis.transposed()
			)
		size *= 1.0 - 0.78 * snap
		opacity *= 1.0 - smoothstep(0.78, 0.99, phase)
		var dye := smoothstep(0.42, 0.9, phase) * (1.0 - smoothstep(FEED_MS, 450.0, since))
		dye *= 0.78 + 0.22 * weight
		if dye > infusion.y:
			infusion = Vector2(note.pearl.tones.r, dye)
	elif since >= 0.0 and note.impact == Impact.ESCAPE:
		var age := since / FX_MS
		phase = -maxf(age, 0.001)
		var tangent := Vector3.BACK.cross(ray)
		offset += tangent * (4.1 * age) + ray * (6.8 * age * age) + Vector3.BACK * (2.2 * age)
		ray = -(tangent * 4.1 + ray * (13.6 * age)).normalized()
		opacity *= 1.0 - smoothstep(0.46, 1.0, age)
	var data := Color(note.pearl.voice, progress, opacity, phase)
	var center := target + offset
	var surface := Color(note.pearl.tones.r, highlight, 0.0)
	batch.draw(Transform3D(shape * size, center), data, surface)
	if opacity > 0.0:
		var wake := Color(size, offset.length() if phase > 0.0 else progress, opacity, phase)
		var tail := Basis(ray, Vector3.BACK.cross(ray), Vector3.BACK)
		_trails.draw(Transform3D(tail, center), wake, note.pearl.tones)


func _fly(index: int, song_ms: float, progress: float) -> void:
	var note := _notes[index]
	var spin := 0.75 * sin(2.8 * progress + note.phase)
	var axis := note.axis(_targets[note.lane])
	var pose := Transform3D(axis * Basis(Vector3.UP, spin), position_at(index, song_ms))
	var batch := _crystals[note.kind]
	# INSTANCE_CUSTOM shares hue, approach intensity, opacity and length with the trail.
	var data := Color(note.flight.hue, progress ** 3, smoothstep(0.0, 0.1, progress), batch.length)
	batch.draw(pose, data)
	_trails.draw(Transform3D(axis, pose.origin), data)


func _rebound(note: Note, age: float) -> void:
	var batch := _crystals[note.kind]
	var target := _targets[note.lane]
	var incoming := note.axis(target)
	var axis := incoming * Basis(Vector3.FORWARD, 5.5 * age)
	var tip := target + incoming * Vector3(2.8 * age, -5.7 * age, 0.0)
	tip.y -= 2.8 * age * age
	var data := Color(note.flight.hue, REBOUND, 1.0 - smoothstep(0.34, 1.0, age), batch.length)
	batch.draw(Transform3D(axis, tip), data)


func _size_pool(solo: bool) -> void:
	_solo = solo
	_max_late_ms = SOLO_LATE_MS if solo else 0.0
	max_travel_ms = 0.0
	for note in _notes:
		max_travel_ms = maxf(max_travel_ms, note.flight.travel_ms)
	var capacity := 0
	var first := 0
	for i in _times.size():
		while _times[first] <= _times[i] - max_travel_ms - FX_MS - _max_late_ms:
			first += 1
		capacity = maxi(capacity, i + 1 - first)
	_build_pool(capacity)


func _build_pool(capacity: int) -> void:
	for batch in _crystals:
		batch.free()
	_crystals.clear()
	if _trails != null:
		_trails.free()
		_bursts.free()
	if _charges != null:
		_charges.free()
		_charges = null
	if _solo:
		_build_pearls(capacity)
		return
	shard_material.shader = preload("res://scripts/notes/shard.gdshader")
	shard_material.render_priority = 0
	for model: PackedScene in MODELS:
		var source := model.instantiate()
		var mesh := (source.get_child(0) as MeshInstance3D).mesh
		var batch := Batch.new(mesh, shard_material, capacity)
		source.free()
		_crystals.append(batch)
		add_child(batch)
	var trail_material := ShaderMaterial.new()
	trail_material.shader = preload("res://scripts/notes/trail.gdshader")
	_trails = Batch.new(QuadMesh.new(), trail_material, capacity)
	_trails.extra_cull_margin = 5.0
	add_child(_trails)
	var shock := QuadMesh.new()
	shock.size = Vector2(5.8, 5.8)
	var impact_material := ShaderMaterial.new()
	impact_material.shader = preload("res://scripts/notes/impact.gdshader")
	_bursts = Batch.new(shock, impact_material, capacity)
	add_child(_bursts)


func _build_pearls(capacity: int) -> void:
	var pearl := SphereMesh.new()
	pearl.radius = PEARL_RADIUS
	pearl.height = PEARL_RADIUS * 2.0
	pearl.radial_segments = 16 if WebDetail.fast else (40 if OS.has_feature("web") else 48)
	pearl.rings = pearl.radial_segments / 2
	shard_material.shader = preload("res://scripts/notes/pearl.gdshader")
	for voice: String in Voice:
		if Voice[voice] not in [Voice.OTHER, Voice.KICK]:
			shard_material.set_shader_parameter(voice, Voice[voice])
	shard_material.render_priority = 2
	_crystals.append(Batch.new(pearl, shard_material, capacity, true))
	_bursts = Batch.new(pearl, shard_material, capacity, true)
	var silk := ShaderMaterial.new()
	silk.shader = preload("res://scripts/notes/pearl_wake.gdshader")
	_trails = Batch.new(QuadMesh.new(), silk, capacity, true)
	_trails.extra_cull_margin = 4.0
	var corona := QuadMesh.new()
	corona.size = Vector2(3.2, 3.2)
	var charge := ShaderMaterial.new()
	charge.shader = preload("res://scripts/notes/charge.gdshader")
	charge.render_priority = 1
	_charges = Batch.new(corona, charge, capacity)
	add_child(_charges)
	add_child(_crystals[0])
	add_child(_bursts)
	add_child(_trails)
