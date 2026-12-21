extends TestCase

const ROOT := "res://tests/fixtures/m2m/song_tempo_change/package"


func test_clock_uses_samples_across_the_tempo_change_and_outside_the_anchors() -> void:
	var package := M2mPackage.load(ProjectSettings.globalize_path(ROOT)) as M2mPackage
	assert_true(package != null)
	if not package:
		return
	var timing := package.timing as SongTiming
	assert_true(timing != null, str(package.timing))
	if not timing:
		return
	assert_eq(timing.anchors[1].beat, PackedInt64Array([56, 0, 1]))
	assert_eq(timing.anchors[1].sample, 1261273)
	var change_ms := 1261273 * 1000.0 / 44100
	assert_almost_eq(timing.beat_at_ms(change_ms), 56.0, 1e-9)
	assert_almost_eq(timing.ms_at_beat(55.0), change_ms - 500.0, 1e-9)
	assert_almost_eq(timing.ms_at_beat(57.0), change_ms + 60000.0 / 132, 1e-9)
	assert_almost_eq(timing.beat_at_ms(600.0), -13.0 / 22050, 1e-9)
	for beat in [-3.25, 0.0, 0.125, 55.75, 56.0, 56.25, 78.0, 90.5]:
		assert_almost_eq(timing.beat_at_ms(timing.ms_at_beat(beat)), beat, 1e-9)
	for ms in [-1500.0, 0.0, 28600.5, 40000.0, 51000.25]:
		assert_almost_eq(timing.ms_at_beat(timing.beat_at_ms(ms)), ms, 1e-9)
	assert_eq(timing.beats.size(), 85)
	assert_eq(timing.beats[0].beat, -1)
	assert_eq(timing.beats[0].time_ms, 100)
	assert_eq(timing.downbeats.size(), 21)
	assert_eq(timing.downbeats[0].time_ms, 600)
	assert_eq(timing.downbeats[14].beat, 56)
	for line in timing.beats:
		assert_almost_eq(timing.ms_at_beat(line.beat), line.sample * 1000.0 / 44100, 0.012)
		assert_eq(line in timing.downbeats, line.beat_in_bar == 0)


func test_optional_section_intensity_is_independent_of_the_beat_grid() -> void:
	var doc := {
		"tempo":
		{
			"anchors": [{"beat": [0, 0, 1], "sample": 0}, {"beat": [1, 0, 1], "sample": 500}],
			"time_signatures": []
		},
		"beats": [],
		"timing_points": [],
		"sections":
		[
			{"start_ms": 0, "end_ms": 500, "intensity": null},
			{"start_ms": 500, "end_ms": 2500, "intensity": 0.81, "label": "build"},
			{"start_ms": 2500, "end_ms": 2500, "intensity": 1.0},
			{"start_ms": 2500, "end_ms": 5000, "intensity": 42.0},
			null,
		]
	}
	var timing := SongTiming.parse(doc, 1000, "song.json") as SongTiming
	assert_eq(timing.sections.size(), 1)
	var build := timing.sections[0]
	assert_eq(build.label, "build")
	assert_eq(build.start_ms, 500)
	assert_eq(build.end_ms, 2500)
	assert_eq(build.intensity, 0.81)
	assert_eq(timing.beat_at_ms(2500), 5.0)


func test_fractional_anchors_and_invalid_tempo() -> void:
	var doc := {
		"tempo":
		{
			"anchors": [{"beat": [-1, 1, 2], "sample": 1000}, {"beat": [1, 1, 2], "sample": 2000}],
			"time_signatures": []
		},
		"beats": [],
		"timing_points": []
	}
	var timing := SongTiming.parse(doc, 1000, "song.json") as SongTiming
	assert_true(timing != null)
	if timing:
		assert_almost_eq(timing.ms_at_beat(0.5), 1500.0)
	doc.tempo.anchors[1].sample = 1000
	var error := SongTiming.parse(doc, 1000, "song.json") as ChartError
	assert_true(error != null)
	if error:
		assert_eq(error.stage, "song")
		assert_eq(error.reason, "order")
