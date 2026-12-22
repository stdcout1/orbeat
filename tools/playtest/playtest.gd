extends SceneTree

const Pilot := preload("pilot.gd")
const TIERS := ["easy", "normal", "hard", "expert"]
const PROFILES := ["auto", "one", "two", "fast", "expert", "slow", "taps", "steer"]

var course := RaceCourse.new()
var pearls := ShardField.new()
var library := SongLibrary.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(library)
	root.add_child(course)
	root.add_child(pearls)
	var args := OS.get_cmdline_user_args()
	var tier := args[0] if args.size() > 0 else "all"
	var profile := args[1] if args.size() > 1 else "auto"
	var entry := args[2] if args.size() > 2 else "race"
	if (
		args.size() > 3
		or (tier != "all" and tier not in TIERS)
		or profile not in PROFILES
		or entry not in ["race", "practice"]
	):
		printerr("Choose a tier or all, a profile ", PROFILES, " and race or practice")
		quit(2)
		return
	print(
		"tier profile seed   hits/targets  misses stray other  crashes/gates  best  meters   ",
		entry
	)
	for level: String in TIERS:
		if tier != "all" and tier != level:
			continue
		var mode := profile
		if mode == "auto":
			mode = "expert" if level == "expert" else "one"
		var song := library.load_course(SongLibrary.BUILTIN, "full." + level)
		if not song:
			push_error(library.last_error)
			quit(1)
			return
		prepare(song)
		var rhythm := RaceRhythm.new(song.chart, song.package.timing, course, entry == "practice")
		var times := rhythm.times
		var gates := crossing_count()
		pearls.configure_solo(song.chart, 0.5, times)
		for trial in range(1, 6):
			var pilot := Pilot.new(mode, trial)
			var result := race(pilot, rhythm, song.package.duration_ms)
			if not pilot.valid_focus():
				push_error(
					"Missing or overlapping decisions on %s %s, seed %d" % [level, mode, trial]
				)
				quit(1)
				return
			var flight: RaceFlight = result.flight
			if (
				not flight.finished
				or times.is_empty()
				or flight.hits + flight.misses != times.size()
				or not gates
				or (
					result.events.size()
					!= times.size() + flight.collisions + flight.errors + flight.skims
				)
			):
				push_error("Incomplete race")
				quit(1)
				return
			print(
				(
					"%6s %6s %2d   %4d/%3d      %4d %4d %4d     %3d/%2d      %3d   %6.1f"
					% [
						level,
						mode,
						trial,
						flight.hits,
						times.size(),
						flight.misses,
						flight.errors,
						result.other,
						flight.collisions,
						gates,
						flight.best_streak,
						flight.distance_m
					]
				)
			)
	quit()


func prepare(song: SongLibrary.Course) -> void:
	var world := SongWorld.build(song.package, SongLibrary.BUILTIN.get_base_dir(), [], song.chart)
	course.moon_fork = true
	course.updraft = true
	course.configure(song.package, world, null)


func crossing_count() -> int:
	var count := 0
	var well := course.approaching(0)
	while well:
		count += 1
		well = course.approaching(well.time_ms + 1)
	return count


func race(pilot: Pilot, rhythm: RaceRhythm, duration: int) -> Dictionary:
	var times := rhythm.times
	var flight := RaceFlight.new()
	flight.configure(times, duration, course.sample, rhythm.accents)
	flight.skim_boost = RaceFlight.SKIM_MPS
	flight.weight = pearls.solo_mass
	var other := 0
	var events: Array[Dictionary] = []
	var ms := -RaceRun.LEAD_MS
	var next := 0
	var awarded := -Pilot.IDLE
	while not flight.finished:
		var drive := pilot.steer
		var press := pilot.respond(ms)
		for event in flight.advance(ms, drive, press):
			if event.kind in ["perfect", "hit"]:
				awarded = event.time_ms
				if awarded != pilot.target_ms:
					other += 1
			events.append(event)
		if ms == duration:
			break
		var warning := course.approaching(ms)
		if warning and warning.time_ms - ms > RaceCourse.WARNING_MS:
			warning = null
		while next < times.size() and times[next] < ms:
			next += 1
		var arc := -Pilot.IDLE
		if (
			next < times.size()
			and times[next] != awarded
			and times[next] - ms < ShardField.CHARGE_MS
		):
			arc = times[next]
		pilot.observe(ms, flight.xy, warning, arc)
		ms = mini(ms + RaceFlight.STEP_MS, duration)
	return {"flight": flight, "other": other, "events": events}
