extends TestCase


func test_race_taps_drive_the_rating_not_the_map_tier_or_chords() -> void:
	var chart := _chart([0, 0, 70, 500, 1000, 1500, 2000, 2500])
	chart.tier = "easy"
	var pace := LaunchPace.new(chart, 3000)
	assert_eq(pace.taps, 6)
	assert_eq(pace.average, 2.0)
	assert_eq(pace.peak, 2.0)
	assert_eq(pace.stars, 2.0)
	chart.tier = "expert"
	assert_eq(LaunchPace.new(chart, 3000).stars, pace.stars)


func test_a_burst_across_a_clock_boundary_counts_but_sustained_pace_matters_more() -> void:
	var burst := _chart([1000, 1400, 1800, 2200, 2600, 2999])
	var pace := LaunchPace.new(burst, 6000)
	assert_eq(pace.average, 1.0)
	assert_eq(pace.peak, 3.0)
	assert_eq(pace.taps_per_second(pace.peak_ms), 3.0)
	assert_eq(pace.taps_per_second(5000), 0.0)
	assert_almost_eq(pace.stars, 1.6)
	var steady := LaunchPace.new(_chart([0, 1000, 2000, 3000, 4000, 5000]), 6000)
	assert_true(steady.stars < pace.stars)
	assert_true(LaunchPace.new(burst, 3000).stars > pace.stars)


func test_a_brief_peak_between_display_samples_in_a_long_song() -> void:
	var pace := LaunchPace.new(_chart([8510, 9010, 9510, 10010, 599999]), 600000)
	assert_eq(pace.peak, 2.0)
	assert_eq(pace.taps_per_second(pace.peak_ms), pace.peak)
	assert_eq(pace.taps_per_second(250000), 0.0)
	assert_eq(pace.taps_per_second(600000), 0.5)


func test_empty_and_short_courses_have_finite_pace() -> void:
	for pace in [LaunchPace.new(null, 0), LaunchPace.new(ChartMap.new(), 60000)]:
		assert_eq(pace.stars, 0.0)
		assert_eq(pace.taps_per_second(500), 0.0)
	var short := LaunchPace.new(_chart([0, 250]), 500)
	assert_eq(short.stars, 4.0)
	assert_eq(short.taps_per_second(0), 4.0)
	var rounded_end := LaunchPace.new(_chart([0, 1000]), 1000)
	assert_eq(rounded_end.taps_per_second(1000), 2.0)


func test_bundled_course_counts_playable_taps_and_includes_the_outro() -> void:
	var song := M2mPackage.load(SongLibrary.BUILTIN) as M2mPackage
	var pace := LaunchPace.new(song.load_map("full.normal"), song.duration_ms)
	assert_eq(pace.taps, 508)
	assert_almost_eq(pace.average, 508.0 / 144.125)
	assert_eq(pace.peak, 4.0)
	assert_eq("%.1f" % pace.stars, "3.7")


func _chart(times: Array[int]) -> ChartMap:
	var chart := ChartMap.new()
	for time in times:
		var note := ChartNote.new()
		note.time_ms = time
		chart.notes.append(note)
	return chart
