class_name SongWorld
extends RefCounted
## Races without instrument maps can supply the selected chart as a fallback.

const DRUMS := ["kick", "snare", "hihat", "ride", "cymbal"]
const MELODIC := ["bass", "guitar", "vocals"]
const CLIMAX_INTENSITY := 0.70
const CROSSFADE_MS := 900.0

var fingerprint: SongFingerprint
var peak_trip: float
var tracks: Dictionary[String, ChartMap]
var route: StarRoute:
	get:
		if route == null:
			route = StarRoute.build(tracks, _timing, fingerprint.seed_value)
		return route
var sky: InstrumentSky

var _timing: SongTiming
var _climax_trip: float
var _climaxes: Array[SongTiming.Section] = []


static func build(
	package: M2mPackage, directory: String, args: PackedStringArray, fallback: ChartMap = null
) -> SongWorld:
	var tracks := load_tracks(package, fallback)
	var world := SongWorld.new()
	world.fingerprint = SongFingerprint.analyze(tracks, package.timing, package.duration_ms)
	world._direct(package.timing, directory, args)
	world._timing = package.timing
	world.tracks = tracks
	world.sky = InstrumentSky.build(tracks, package.timing)
	return world


static func load_tracks(
	package: M2mPackage, fallback: ChartMap = null
) -> Dictionary[String, ChartMap]:
	var tracks: Dictionary[String, ChartMap] = {}
	for part: String in DRUMS + MELODIC:
		var summary := (
			package.find_map("drums", "normal", part, 1)
			if part in DRUMS
			else package.find_map(part, "normal")
		)
		if not summary:
			continue
		var result := package.load_map(summary.id)
		if result is ChartError:
			push_warning("Skipping scenery for %s: %s" % [summary.id, result])
			continue
		tracks[part] = result
	if tracks.is_empty() and fallback:
		tracks["full"] = fallback
	return tracks


func trip_at(song_ms: float) -> float:
	var blend := 0.0
	for section in _climaxes:
		var outside := maxf(section.start_ms - song_ms, song_ms - section.end_ms)
		blend = maxf(blend, 1.0 - smoothstep(0.0, CROSSFADE_MS, outside))
	var ceiling := lerpf(peak_trip, _climax_trip, blend)
	return ceiling * lerpf(0.55, 1.0, fingerprint.intensity_at(song_ms))


func _direct(timing: SongTiming, directory: String, args: PackedStringArray) -> void:
	peak_trip = fingerprint.trip
	for arg in args:
		if arg.begins_with("--trip="):
			var value := arg.trim_prefix("--trip=")
			if value.is_valid_float() and value.to_float() >= 0.0 and value.to_float() <= 1.0:
				peak_trip = value.to_float()
				return
			push_warning("Expected --trip=0..1, ignoring %s" % arg)
	if directory.is_empty():
		return
	var path := directory.path_join("world.cfg")
	if not FileAccess.file_exists(path):
		return
	var config := ConfigFile.new()
	if config.load(path) != OK:
		push_warning("Invalid visual settings in %s, using chart fingerprint" % path)
		return
	peak_trip = _setting(config, "trip", peak_trip)
	_climax_trip = _setting(config, "climax_trip", peak_trip)
	if _climax_trip > peak_trip:
		for section in timing.sections:
			if section.intensity >= CLIMAX_INTENSITY:
				_climaxes.append(section)


static func _setting(config: ConfigFile, key: String, fallback: float) -> float:
	var value: Variant = config.get_value("visuals", key, fallback)
	if (value is int or value is float) and value >= 0.0 and value <= 1.0:
		return value
	push_warning("Expected %s in 0..1, using %s" % [key, fallback])
	return fallback
