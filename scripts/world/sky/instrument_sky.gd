class_name InstrumentSky
extends RefCounted
## The stage samples this score at the audio playhead, including on seeks.

const OCTAVE_WINDOW_MS := 30
const REST_MS := 950
const KICK_ATTACK_S := 0.035
const KICK_DECAY_S := 0.51
const KICK_AREA_S := KICK_ATTACK_S / 2.0 + KICK_DECAY_S / 3.0
const THRUST := 4.5

var kick := 0.0
var breath := 1.0
var travel := 0.0

var _kicks := PackedFloat64Array()
var _phrase_starts := PackedFloat64Array()
var _phrase_ends := PackedFloat64Array()
var _parts: Dictionary[String, Part] = {
	"bass": Part.new(&"sky_well", 1, 480, 550),
	"cymbal": Part.new(&"sky_eclipse", 1, 1250, 740),
	"snare": Part.new(&"sky_copies", 2, 85, 860),
	"hihat": Part.new(&"sky_silk", 4, 185, 1050),
	"ride": Part.new(&"sky_orbits", 10, 105, 4000),
	"guitar": Part.new(&"sky_strings", 6, 65, 720),
	"vocals": Part.new(&"sky_veils", 4, 365, 940),
	"octave": Part.new(&"sky_braids", 2, 225, 1680),
}


class Part:
	var uniform_name: StringName
	var attack: float
	var release: float
	var starts := PackedFloat64Array()
	var notes: Array[ChartNote] = []
	var voices := PackedVector4Array()
	var sweep_beats := PackedFloat32Array()

	func _init(param: StringName, count: int, attack_ms: float, release_ms: float) -> void:
		uniform_name = param
		voices.resize(count)
		attack = attack_ms
		release = release_ms

	func add(note: ChartNote) -> void:
		starts.append(note.time_ms)
		notes.append(note)

	func add_bass_hold(note: ChartNote, timing: SongTiming) -> void:
		if note.kind != ChartNote.Kind.HOLD or note.end_time_ms <= note.time_ms:
			return
		add(note)
		var beats := timing.beat_at_ms(note.end_time_ms) - timing.beat_at_ms(note.time_ms)
		sweep_beats.append(snappedf(beats, 0.25))

	func sample(material: ShaderMaterial, ms: float) -> void:
		voices.fill(Vector4.ZERO)
		var past := starts.bsearch(ms, false)
		for slot in mini(voices.size(), past):
			voices[slot] = _encode_voice(past - slot - 1, ms)
		material.set_shader_parameter(uniform_name, voices)

	func _encode_voice(onset: int, ms: float) -> Vector4:
		var note := notes[onset]
		var age := ms - note.time_ms
		var hold := InstrumentSky._end_ms(note) - note.time_ms
		var level := smoothstep(0.0, attack, age) * (1.0 - smoothstep(hold, hold + release, age))
		if level <= 0.0:
			return Vector4.ZERO
		if is_finite(note.strength):
			level *= lerpf(0.58, 1.0, clampf(note.strength, 0.0, 1.0))
		if not sweep_beats.is_empty():
			return Vector4(minf(age / hold, 1.0), level, sweep_beats[onset], onset)
		var midi := note.pitch if is_finite(note.pitch) else 60.0
		return Vector4(age * 0.001, level, midi, onset)


static func build(tracks: Dictionary[String, ChartMap], timing: SongTiming) -> InstrumentSky:
	var sky := InstrumentSky.new()
	var events: Array[ChartNote] = []
	for part in tracks:
		for note in tracks[part].notes:
			events.append(note)
			if part == "kick" or part == "full":
				sky._kicks.append(note.time_ms)
			elif part == "bass":
				sky._parts[part].add_bass_hold(note, timing)
			elif part == "cymbal" and _end_ms(note) - note.time_ms < 2500:
				continue
			else:
				sky._parts[part].add(note)
	if tracks.has("bass"):
		sky._link_octaves(tracks["bass"])
	events.sort_custom(_earlier)
	for note in events:
		if sky._phrase_ends.is_empty() or note.time_ms - sky._phrase_ends[-1] >= REST_MS:
			sky._phrase_starts.append(note.time_ms)
			sky._phrase_ends.append(_end_ms(note))
		else:
			sky._phrase_ends[-1] = maxi(sky._phrase_ends[-1], _end_ms(note))
	return sky


func apply_to(material: ShaderMaterial, song_ms: float, cruise_s := NAN) -> void:
	var thrust_s := _sample_kicks(song_ms)
	travel = (song_ms * 0.001 if is_nan(cruise_s) else cruise_s) + thrust_s
	breath = 1.0
	var phrase := _phrase_starts.bsearch(song_ms, false) - 1
	if phrase >= 0:
		breath = 1.0 - smoothstep(0.0, 560.0, song_ms - _phrase_ends[phrase])
		if phrase > 0:
			breath *= smoothstep(0.0, 380.0, song_ms - _phrase_starts[phrase])
	material.set_shader_parameter(&"sky_time", song_ms * 0.001)
	material.set_shader_parameter(&"sky_travel_s", travel)
	material.set_shader_parameter(&"sky_breath", breath)
	material.set_shader_parameter(&"sky_pinch", kick)
	for part in _parts.values():
		part.sample(material, song_ms)


func _sample_kicks(ms: float) -> float:
	var complete := _kicks.bsearch(ms - (KICK_ATTACK_S + KICK_DECAY_S) * 1000.0, false)
	var extra := complete * KICK_AREA_S
	kick = 0.0
	for i in range(complete, _kicks.bsearch(ms, false)):
		extra += _integrate_kick((ms - _kicks[i]) * 0.001)
	kick = minf(1.0, kick)
	return THRUST * extra


func _integrate_kick(age_s: float) -> float:
	if age_s < KICK_ATTACK_S:
		kick += age_s / KICK_ATTACK_S
		return age_s * age_s / (2.0 * KICK_ATTACK_S)
	var left := 1.0 - (age_s - KICK_ATTACK_S) / KICK_DECAY_S
	kick += left * left
	return KICK_AREA_S - KICK_DECAY_S * left * left * left / 3.0


func _link_octaves(bass: ChartMap) -> void:
	var guitar := _parts["guitar"]
	var links: Array[ChartNote] = []
	for low in bass.notes:
		var first := guitar.starts.bsearch(low.time_ms - OCTAVE_WINDOW_MS)
		var past := guitar.starts.bsearch(low.time_ms + OCTAVE_WINDOW_MS, false)
		for i in range(first, past):
			var high := guitar.notes[i]
			if absf(high.pitch - low.pitch) == 12.0:
				var link := ChartNote.new()
				link.time_ms = maxi(low.time_ms, high.time_ms)
				link.pitch = high.pitch
				link.strength = high.strength
				links.append(link)
	links.sort_custom(_earlier)
	for note in links:
		_parts["octave"].add(note)


static func _earlier(a: ChartNote, b: ChartNote) -> bool:
	return a.time_ms < b.time_ms


static func _end_ms(note: ChartNote) -> int:
	return note.end_time_ms if note.kind == ChartNote.Kind.HOLD else note.time_ms
