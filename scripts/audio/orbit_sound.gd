class_name OrbitSound
extends Node
## Add to the tree before playing. These one-shots never route through the song bus.

const POLYPHONY := 3
const ROOT_SAMPLES := 192

var crash_style := OrbitVoices.TIME_SHEAR
var skim_style := OrbitVoices.PRISM_WAKE

var _chart: ChartMap
var _harmony: Array[ChartMap] = []
var _root: int
var _voices: OrbitVoices
var _strikes: Array[AudioStreamPlayer] = []
var _fusions: Array[AudioStreamPlayer] = []
var _next := 0
var _glance: AudioStreamPlayer
var _crash: AudioStreamPlayer
var _left: AudioStreamPlayer
var _right: AudioStreamPlayer
var _water: AudioEffectChorus
var _crossed := -1
var _beat_s := 0.5


func _init() -> void:
	for i in POLYPHONY:
		_strikes.append(_player())
		_fusions.append(_player())
	_glance = _player()
	_crash = _player()
	_left = _player()
	_right = _player()


func configure(chart: ChartMap, world: SongWorld, timing: SongTiming) -> void:
	stop()
	_chart = chart
	_harmony.clear()
	var seed_value := 0
	if world:
		if world.fingerprint:
			seed_value = world.fingerprint.seed_value
		for part in SongWorld.MELODIC:
			if world.tracks.has(part):
				_harmony.append(world.tracks[part])
	_root = _modal_pitch(seed_value)
	_beat_s = 0.5
	if timing and timing.anchors.size() >= 2:
		_beat_s = clampf((timing.ms_at_beat(1.0) - timing.ms_at_beat(0.0)) * 0.001, 0.3, 0.8)
	_voices = OrbitVoices.new(_root, _beat_s, seed_value, crash_style, skim_style)


func enter(trip: float) -> void:
	var bus := AudioServer.get_bus_index(MusicEnergy.BUS_NAME)
	_water = AudioEffectChorus.new()
	_water.voice_count = 2
	_water.dry = 1.0
	_water.wet = 0.0
	for i in 2:
		_water.set_voice_delay_ms(i, _beat_s * 57.0 + i * 2.2)
		_water.set_voice_pan(i, -0.82 if i == 0 else 0.82)
		_water.set_voice_depth_ms(i, 0.75 + trip * 0.73)
		_water.set_voice_rate_hz(i, (0.25 + 0.015 * i) / _beat_s)
		_water.set_voice_cutoff_hz(i, 4800.0)
	AudioServer.add_bus_effect(bus, _water)


func travel(ms: float, flight: RaceFlight, crossing: Crossing) -> void:
	if _water:
		_water.wet = 0.06 * smoothstep(29.0, 57.0, flight.speed_mps)
	if not crossing or crossing.time_ms == _crossed:
		return
	var early := (crossing.time_ms - ms) * 0.001
	if early > OrbitVoices.CROSSING_S:
		return
	_crossed = crossing.time_ms
	var body := crossing.kind
	if body == "planet":
		body = "stone"
	elif body == "eye":
		body = "iris"
	var pan := (crossing.center.x - flight.xy.x) / 3.0
	sweep(body, pan, flight.speed01, OrbitVoices.CROSSING_S - early)


func judge(kind: String, time_ms: int, mass: int, lead: ChartNote = null) -> void:
	if not _voices:
		return
	match kind:
		"crash":
			_play(_crash, _voices.crash)
		"skim":
			if _voices.skim:
				_play(_crash, _voices.skim)
		"miss", "stray":
			_play(_glance, _voices.fall, 0.78 if kind == "miss" else 1.24)
		"perfect", "hit":
			var note := lead if lead else _at(_chart, time_ms)
			var step := _pitch(note, time_ms)
			var strike: AudioStreamWAV = _voices.strikes.get(_piece(note), _voices.strikes.drums)
			var gain := 1.0 if kind == "perfect" else 0.72
			var pitch := pow(2.0, (step - OrbitVoices.STRIKE_STEP) / 12.0)
			_play(_strikes[_next], strike, pitch, gain)
			var register := floori(step / 3.0)
			var index := OrbitVoices.FUSION_STEPS.size() * (clampi(mass, 1, 3) - 1) + register
			var tuning := pow(2.0, (step - OrbitVoices.FUSION_STEPS[register]) / 12.0)
			_play(_fusions[_next], _voices.fusions[index], tuning, gain * gain)
			_next = (_next + 1) % POLYPHONY


func sweep(body: String, pan: float, speed: float, from_s := 0.0) -> void:
	if not _voices or not _voices.passes.has(body):
		return
	var pair := _voices.passes[body]
	var side := clampf(pan, -1.0, 1.0) * 0.5 + 0.5
	var gain := lerpf(0.68, 1.0, clampf(speed, 0.0, 1.0))
	_play(_left, pair[0], 1.0, gain * (1.0 - side), from_s)
	_play(_right, pair[1], 1.0, gain * side, from_s)


func _exit_tree() -> void:
	stop()


func stop() -> void:
	if _water:
		var bus := AudioServer.get_bus_index(MusicEnergy.BUS_NAME)
		if bus >= 0:
			for i in AudioServer.get_bus_effect_count(bus):
				if AudioServer.get_bus_effect(bus, i) == _water:
					AudioServer.remove_bus_effect(bus, i)
					break
		_water = null
	_crossed = -1
	for player: AudioStreamPlayer in get_children():
		player.stop()
		player.stream = null
	_next = 0


func _player() -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(player)
	return player


func _play(
	player: AudioStreamPlayer, wav: AudioStreamWAV, tuning := 1.0, gain := 1.0, from_s := 0.0
) -> void:
	player.stream = wav
	player.pitch_scale = tuning
	player.volume_linear = gain
	player.play(from_s)


func _piece(note: ChartNote) -> String:
	if note and not note.part in ["", "drums", "full"]:
		return note.part
	if note and not note.piece.is_empty():
		return note.piece
	if not _chart.piece.is_empty():
		return _chart.piece
	return note.part if note and not note.part.is_empty() else _chart.part


func _pitch(note: ChartNote, time_ms: int) -> int:
	if note and is_finite(note.pitch):
		return posmod(roundi(note.pitch) - 57, 12)
	for track in _harmony:
		var current := _at(track, time_ms + 55)
		if not current or not is_finite(current.pitch):
			continue
		if current.time_ms >= time_ms - 550 or current.end_time_ms >= time_ms:
			return posmod(roundi(current.pitch) - 57, 12)
	return _root


func _modal_pitch(seed_value: int) -> int:
	var counts: Array[int] = []
	counts.resize(12)
	for track: ChartMap in _harmony + [_chart]:
		var stride := maxi(1, ceili(track.notes.size() / float(ROOT_SAMPLES)))
		for i in range(0, track.notes.size(), stride):
			var pitch := track.notes[i].pitch
			if is_finite(pitch):
				counts[posmod(roundi(pitch) - 57, 12)] += 1
		var peak: int = counts.max()
		if peak > 0:
			return counts.find(peak)
	return posmod(seed_value, 12)


static func _at(chart: ChartMap, ms: int) -> ChartNote:
	var lo := 0
	var hi := chart.notes.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if chart.notes[mid].time_ms <= ms:
			lo = mid + 1
		else:
			hi = mid
	return chart.notes[lo - 1] if lo > 0 else null
