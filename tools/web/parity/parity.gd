extends Node

const OPENING := [
	14.75,
	15.0,
	579.75,
	830.0,
	1170.0,
	1420.25,
	1568.5,
	1735.0,
	1985.25,
	2125.0,
	2375.0,
	2569.0,
	2575.0
]
const STEERING := [
	Vector2.RIGHT,
	Vector2.ONE,
	Vector2.ZERO,
	Vector2.LEFT,
	-Vector2.ONE,
	Vector2.ZERO,
	Vector2.UP,
	Vector2.DOWN
]

var course := RaceCourse.new()
var shards := ShardField.new()
var flight := RaceFlight.new()


func _ready() -> void:
	var library := SongLibrary.new()
	add_child(library)
	add_child(course)
	add_child(shards)
	var song := library.load_course(SongLibrary.BUILTIN, "full.expert")
	if not song:
		push_error(library.last_error)
		get_tree().quit(1)
		return
	var world := SongWorld.build(song.package, SongLibrary.BUILTIN.get_base_dir(), [], song.chart)
	course.moon_fork = true
	course.updraft = true
	course.configure(song.package, world, null)
	var rhythm := RaceRhythm.new(song.chart, song.package.timing, course)
	shards.configure_solo(song.chart, 0.5, rhythm.times)
	flight.configure(rhythm.times, song.package.duration_ms, course.sample, rhythm.accents)
	flight.weight = shards.solo_mass
	flight.skim_boost = RaceFlight.SKIM_MPS
	var chart := {
		"title": song.title,
		"map": song.chart.id,
		"duration_ms": song.package.duration_ms,
		"rows": song.chart.notes.size(),
		"targets": rhythm.times.size(),
	}
	var trace := {
		"web": OS.has_feature("web"),
		"stream": song.stream.get_class(),
		"chart": chart,
		"normal": _normal(song.package),
		"crossings": _crossings(),
		"events": [],
		"frames": [],
	}
	_replay(song.package.duration_ms, trace)
	print("ORBEAT_PARITY ", JSON.stringify(trace, "", false, true))
	if not OS.has_feature("web"):
		get_tree().quit()


func _normal(package: M2mPackage) -> Dictionary:
	var chart := package.load_map("full.normal") as ChartMap
	var world := SongWorld.build(package, SongLibrary.BUILTIN.get_base_dir(), [], chart)
	var route := RaceCourse.new()
	add_child(route)
	route.moon_fork = true
	route.updraft = true
	route.configure(package, world, null)
	var results := {}
	for practice in [false, true]:
		var rhythm := RaceRhythm.new(chart, package.timing, route, practice)
		var run := RaceFlight.new()
		run.configure(rhythm.times, package.duration_ms, route.sample, rhythm.accents)
		var pace := 0.0
		for at in rhythm.times:
			run.advance(at, Vector2.ZERO, true)
			if at == 125:
				pace = run.pace
		run.advance(package.duration_ms, Vector2.ZERO, false)
		results["practice" if practice else "flow"] = {
			"targets": rhythm.times,
			"main": rhythm.accents.keys(),
			"first_pace": pace,
			"hits": run.hits,
			"meters": run.distance_m,
		}
	return results


func _crossings() -> Array:
	var crossings := []
	var well := course.approaching(0)
	while well:
		var crossing := {
			"time_ms": well.time_ms,
			"kind": well.kind,
			"center": [well.center.x, well.center.y],
			"radius": well.radius,
			"release_ms": well.release_ms,
		}
		crossings.append(crossing)
		well = course.approaching(well.time_ms + 1)
	return crossings


func _replay(duration_ms: int, trace: Dictionary) -> void:
	var ticks := PackedFloat64Array(OPENING)
	for ms in range(-3000, duration_ms, 125):
		if float(ms) not in OPENING:
			ticks.append(ms)
	ticks.append(duration_ms)
	ticks.sort()
	for ms in ticks:
		var drive: Vector2 = STEERING[posmod(floori(ms / 625.0), STEERING.size())]
		var press := ms in OPENING or (ms >= 2875 and int(ms) % 250 == 125)
		for event in flight.advance(ms, drive, press):
			if event.time_ms >= 0:
				var pearl := shards.judge_solo(event.time_ms, event.kind != "miss", event.at_ms)
				event.mass = pearl.mass
			trace.events.append(event)
		trace.frames.append(_frame(ms))
	trace.finish = {
		"finished": flight.finished,
		"hits": flight.hits,
		"misses": flight.misses,
		"errors": flight.errors,
		"best_streak": flight.best_streak,
		"collisions": flight.collisions,
		"skims": flight.skims,
	}


func _frame(ms: float) -> Dictionary:
	var station := course.path.station(ms)
	var origin := station.origin
	var forward := -station.basis.z
	return {
		"ms": ms,
		"xy": [flight.xy.x, flight.xy.y],
		"pull": [flight.pull.x, flight.pull.y],
		"origin": [origin.x, origin.y, origin.z],
		"forward": [forward.x, forward.y, forward.z],
		"speed_mps": flight.speed_mps,
		"surge": flight.surge,
		"distance_m": flight.distance_m,
	}
