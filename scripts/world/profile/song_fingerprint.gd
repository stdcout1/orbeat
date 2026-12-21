class_name SongFingerprint
extends RefCounted
## Chart activity, not a loudness or genre estimate. The caller sets art direction.

const CHAPTER_BEATS := 8.0
const DENSE_ONSETS_PER_BEAT := 4.0
const SLOTS_PER_BEAT := 4
const PATTERN_SLOTS := 4 * SLOTS_PER_BEAT

var seed_value: int
var trip: float
var tone: float

var _timing: SongTiming
var _start_beat: float
var _chapters: Dictionary[int, float] = {}


static func analyze(
	tracks: Dictionary[String, ChartMap], timing: SongTiming, duration_ms: int
) -> SongFingerprint:
	var profile := SongFingerprint.new()
	if duration_ms <= 0 or not timing or timing.anchors.size() < 2:
		return profile
	profile._timing = timing
	profile._start_beat = timing.beat_at_ms(0.0)
	var beats := timing.beat_at_ms(duration_ms) - profile._start_beat
	var first_comparison := roundi(profile._start_beat * SLOTS_PER_BEAT) + PATTERN_SLOTS
	var attacks := 0
	var held_beats := 0.0
	var melodic_weight := 0.0
	var checked_onsets := 0
	var new_onsets := 0

	var parts := tracks.keys()
	parts.sort()
	for part in parts:
		var chart := tracks[part]
		if not chart:
			continue
		var slots: Dictionary[int, bool] = {}
		for note in chart.notes:
			if note.time_ms < 0 or note.time_ms >= duration_ms:
				continue
			var end_ms := note.end_time_ms if note.kind == ChartNote.Kind.HOLD else note.time_ms
			profile.seed_value = hash(
				[profile.seed_value, part, note.time_ms, end_ms, note.lane, note.pitch]
			)
			var beat := timing.beat_at_ms(note.time_ms)
			var length := 0.0
			if end_ms > note.time_ms:
				length = timing.beat_at_ms(mini(end_ms, duration_ms)) - beat
			profile._add_note(beat - profile._start_beat, length)
			attacks += 1
			held_beats += length
			if part in ["guitar", "bass", "vocals"]:
				melodic_weight += 1.0 + length

			var slot := roundi(beat * SLOTS_PER_BEAT)
			if slot >= first_comparison and slot not in slots:
				checked_onsets += 1
				if slot - PATTERN_SLOTS not in slots:
					new_onsets += 1
			slots[slot] = true

	if attacks == 0:
		return profile
	var density := minf(1.0, attacks / beats / DENSE_ONSETS_PER_BEAT)
	var sustain := minf(1.0, held_beats / beats)
	var variety := float(new_onsets) / maxi(1, checked_onsets)
	profile.trip = (density + sustain + variety) / 3.0
	profile.tone = minf(1.0, melodic_weight / (attacks + held_beats))

	var peak := maxf(CHAPTER_BEATS * DENSE_ONSETS_PER_BEAT, profile._chapters.values().max())
	for i in profile._chapters:
		profile._chapters[i] /= peak
	return profile


func intensity_at(song_ms: float) -> float:
	if _chapters.is_empty() or not is_finite(song_ms):
		return 0.0
	var chapter := (_timing.beat_at_ms(song_ms) - _start_beat) / CHAPTER_BEATS - 0.5
	var i := floori(chapter)
	return lerpf(
		_chapters.get(i, 0.0), _chapters.get(i + 1, 0.0), smoothstep(0.0, 1.0, chapter - i)
	)


func _add_note(start: float, length: float) -> void:
	var i := floori(start / CHAPTER_BEATS)
	_chapters[i] = _chapters.get(i, 0.0) + 1.0
	var end := start + length
	while start < end:
		var stop := minf(end, (i + 1) * CHAPTER_BEATS)
		_chapters[i] = _chapters.get(i, 0.0) + 0.5 * (stop - start)
		start = stop
		i += 1
