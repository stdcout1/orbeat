class_name LaunchTimeline
extends FlightConsole

const FLOOR_Y := 86.0
const HEIGHT := 70.0
const SAMPLES := 168

var _pace: LaunchPace


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_PASS


func set_chart(chart: ChartMap, length_ms: int) -> void:
	visible = chart != null
	if not visible:
		return
	_pace = LaunchPace.new(chart, length_ms)
	tooltip_text = "Stars and pace show the original map, before Flow or Practice removes taps."
	queue_redraw()


func _draw() -> void:
	if not _pace:
		return
	if _pace.taps:
		_draw_pace()
	draw_line(Vector2(0, FLOOR_Y), Vector2(size.x, FLOOR_Y), Color(MUTED, 0.6), 1, true)
	var star := PackedVector2Array()
	for i in 10:
		star.append(Vector2(13, 115) + Vector2.UP.rotated(i * PI / 5.0) * (6 if i % 2 else 13))
	draw_colored_polygon(star, SIGNAL)
	draw_string(
		HEAD, Vector2(32, 125), "%.1f" % _pace.stars, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, SIGNAL
	)
	draw_string(
		get_theme_default_font(),
		Vector2(0, 122),
		clock_text(_pace.duration_ms),
		HORIZONTAL_ALIGNMENT_RIGHT,
		size.x,
		19,
		MUTED
	)


func _draw_pace() -> void:
	var line := PackedVector2Array()
	var columns := PackedVector2Array()
	var fill := PackedColorArray()
	var scale_y := HEIGHT / maxf(6.0, _pace.peak)
	var peak_index := roundi(float(_pace.peak_ms) / _pace.duration_ms * SAMPLES)
	var half_step := roundi(_pace.duration_ms / (2.0 * SAMPLES))
	for i in SAMPLES + 1:
		var t := float(i) / SAMPLES
		var center := roundi(t * _pace.duration_ms)
		var rate := (
			(
				_pace.taps_per_second(center - half_step)
				+ 2.0 * _pace.taps_per_second(center)
				+ _pace.taps_per_second(center + half_step)
			)
			/ 4.0
		)
		if i == peak_index:
			rate = _pace.peak
		var point := Vector2(size.x * t, FLOOR_Y - rate * scale_y)
		columns.append(Vector2(point.x, FLOOR_Y))
		columns.append(point)
		fill.append(Color(SIGNAL, 0.17 + 0.36 * rate / _pace.peak))
		line.append(point)
	draw_multiline_colors(columns, fill, 1.8, true)
	draw_polyline(line, SIGNAL, 2.0, true)
