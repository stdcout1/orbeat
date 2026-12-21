class_name StarRoute
extends RefCounted
## The lens grazes one orb's home at approach 0.75, on an authored instrument onset.

const REVEAL_MS := 1800.0
const RECOVERY_MS := 1000.0
const HOME := Vector2(1.75, -0.045)
const GRAZE := Vector2(0.17, 0.10)


class Pose:
	var left: Vector2
	var right: Vector2
	var obstacle: Vector2
	var radius: float
	var seed_fraction: float
	var approach: float
	var visibility: float


class Accent:
	var time_ms: int
	var notes: int
	var sustain_ms: int

	func weight() -> float:
		return notes + minf(sustain_ms / 1000.0, 1.0)


class DodgeSequence:
	var balance := 0
	var streak := 1
	var alternating := 1
	var tie := RandomNumberGenerator.new()

	func _init(seed_value: int) -> void:
		tie.seed = seed_value ^ 0x732AC

	func next(quadrant: int, step: int) -> int:
		balance += 1 if quadrant % 2 == 1 else -1
		var switch_side := step != 2
		if absi(balance) >= 4 or streak >= 3:
			switch_side = true
		elif alternating >= 5:
			switch_side = false
		streak = 1 if switch_side else streak + 1
		alternating = alternating + 1 if switch_side else 1
		if not switch_side:
			return (quadrant + 2) % 4
		if step == 2:
			step = 1 if tie.randf() < 0.5 else 3
		return (quadrant + step) % 4


class Flyby:
	var time_ms: int
	var direction: Vector2
	var seed_fraction: float
	var left: Vector2
	var right: Vector2
	var drift: Vector3

	func _init(accent: Accent, quadrant: int, angle: float) -> void:
		time_ms = accent.time_ms
		seed_fraction = float(hash([time_ms, quadrant]) & 0xffff) / 65536.0
		direction = Vector2(1 if quadrant & 1 else -1, 1 if quadrant & 2 else -1)
		var evade := direction * (1.51 * Vector2.from_angle(angle) - GRAZE)
		var wing := direction * Vector2(-0.8, -1.05) * minf(0.5 + accent.notes * 0.1, 1.0)
		if accent.sustain_ms > 0:
			wing = direction * Vector2(0.32, 0.7 + minf(accent.sustain_ms / 5000.0, 0.4))
		left = evade if direction.x < 0 else wing
		right = wing if direction.x < 0 else evade
		drift = Vector3(-0.4 * direction.x, -0.45 * left.y, -0.45 * right.y)

	func steer(pose: Pose, delta_ms: float) -> void:
		var phase := clampf(0.75 * (1.0 + delta_ms / REVEAL_MS), 0.0, 1.0)
		var scale := pow(phase / 0.75, 3.0)
		if delta_ms > 0.0:
			var exit := 3.0 * delta_ms / REVEAL_MS
			scale = 1.0 + exit + exit * exit * (1.0 + 6.0 * exit)
		var dive := scale - 1.0
		var bend := 0.9 * dive + 0.6 * dive * dive / maxf(1.0, scale)
		pose.obstacle.x = direction.x * (HOME.x - GRAZE.x) * scale
		pose.obstacle.y = HOME.y * direction.x - direction.y * (GRAZE.y + bend)
		pose.radius = 0.4 * scale + 0.07 * pow(minf(dive, 0.0), 2.0)
		pose.seed_fraction = seed_fraction
		pose.approach = phase
		pose.visibility = smoothstep(0.0, 0.16, phase) * (1.0 - smoothstep(480.0, 760.0, delta_ms))

		var bank := _arc(delta_ms, -1400.0, -160.0)
		var dodge := _arc(delta_ms, -1250.0, 50.0)
		var follow := _arc(delta_ms, -950.0, 230.0)
		pose.left += (left - pose.left) * Vector2(bank, dodge if direction.x < 0 else follow)
		pose.right += (right - pose.right) * Vector2(bank, follow if direction.x < 0 else dodge)

	func _arc(t: float, start: float, peak: float) -> float:
		return smoothstep(start, peak, t) - smoothstep(peak, RECOVERY_MS, t)


var _times := PackedFloat64Array()
var _flybys: Array[Flyby] = []


static func build(
	tracks: Dictionary[String, ChartMap], timing: SongTiming, seed_value: int
) -> StarRoute:
	var accents: Dictionary[int, Accent] = {}
	for track in tracks.values():
		for note in track.notes:
			var slot := roundi(timing.beat_at_ms(note.time_ms) * 4.0)
			if not accents.has(slot):
				accents[slot] = Accent.new()
				accents[slot].time_ms = note.time_ms
			var accent := accents[slot]
			accent.time_ms = mini(accent.time_ms, note.time_ms)
			accent.notes += 1
			if note.kind == ChartNote.Kind.HOLD:
				accent.sustain_ms = maxi(accent.sustain_ms, note.end_time_ms - note.time_ms)

	var slots := accents.keys()
	slots.sort()
	var peaks: Array[Accent] = []
	for slot in slots:
		var accent := accents[slot]
		if not peaks.is_empty() and accent.time_ms - peaks[-1].time_ms < REVEAL_MS + RECOVERY_MS:
			if accent.weight() <= peaks[-1].weight():
				continue
			peaks.pop_back()
		peaks.append(accent)

	var route := StarRoute.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var quadrant := rng.randi_range(0, 3)
	var dodges := DodgeSequence.new(seed_value)
	for peak in peaks:
		var angle := deg_to_rad(rng.randf_range(51.0, 68.0))
		route._times.append(peak.time_ms)
		route._flybys.append(Flyby.new(peak, quadrant, angle))
		quadrant = dodges.next(quadrant, rng.randi_range(1, 3))
	return route


func sample(song_ms: float) -> Pose:
	var pose := Pose.new()
	if _flybys.is_empty():
		return pose
	var i := _times.bsearch(song_ms)
	var previous := _flybys[i - 1] if i > 0 else null
	var upcoming := _flybys[i] if i < _flybys.size() else null
	var start: float = previous.time_ms if previous else upcoming.time_ms - REVEAL_MS
	var end: float = upcoming.time_ms if upcoming else previous.time_ms + RECOVERY_MS
	var entry := previous.drift if previous else Vector3.ZERO
	var exit := upcoming.drift if upcoming else Vector3.ZERO
	var drift := entry.lerp(exit, smoothstep(start, end, song_ms))
	pose.left = Vector2(drift.x, drift.y)
	pose.right = Vector2(drift.x, drift.z)
	var active := previous if previous and song_ms < previous.time_ms + RECOVERY_MS else upcoming
	if active and song_ms >= active.time_ms - REVEAL_MS:
		active.steer(pose, song_ms - active.time_ms)
	return pose
