extends TestCase

const Main := preload("res://scripts/main.gd")


func test_beat_interval_at_120_bpm() -> void:
	assert_almost_eq(Main.beat_interval(120.0), 0.5)


func test_beat_interval_at_60_bpm() -> void:
	assert_almost_eq(Main.beat_interval(60.0), 1.0)
