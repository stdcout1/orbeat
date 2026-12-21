class_name LaunchTimeline
extends FlightConsole

const BURST := Color("ffdc9d")
const FLOOR_Y := 109.0
const HEIGHT := 55.0
const SAMPLES := 168

var _pace: LaunchPace


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_PASS


func set_chart(chart: ChartMap, length_ms: int) -> void:
	visible = chart != null
	if not visible:
		return
	_pace = LaunchPace.new(chart, length_ms)
	tooltip_text = "Tap pace, not a score out of five. 70% average + 30% peak taps per second."
	if _pace.taps and length_ms >= LaunchPace.BURST_MS:
		tooltip_text += "\nFastest two seconds near %s." % clock_text(_pace.peak_ms)
	queue_redraw()


func _draw() -> void:
	if not _pace:
		return
	var font := get_theme_default_font()
	var star := PackedVector2Array()
	for i in 10:
		star.append(Vector2(13, 21) + Vector2.UP.rotated(i * PI / 5.0) * (6 if i % 2 else 13))
	draw_colored_polygon(star, SIGNAL)
	draw_string(
		HEAD, Vector2(32, 31), "%.1f" % _pace.stars, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, SIGNAL
	)
	draw_string(
		font, Vector2(99, 27), "%d taps" % _pace.taps, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, ICE
	)
	draw_string(
		font,
		Vector2(222, 27),
		"%.1f/s average" % _pace.average,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		17,
		ICE
	)
	draw_circle(Vector2(394, 21), 4, BURST, true, -1, true)
	draw_string(
		font, Vector2(406, 27), "%.1f/s peak" % _pace.peak, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, ICE
	)
	if _pace.taps:
		_draw_pace()
	draw_line(Vector2(0, FLOOR_Y), Vector2(size.x, FLOOR_Y), Color(MUTED, 0.6), 1, true)
	var divisions := 4 if _pace.duration_ms >= 4000 else 1
	for i in divisions + 1:
		var t := float(i) / divisions
		var x := t * size.x
		draw_line(Vector2(x, FLOOR_Y), Vector2(x, FLOOR_Y + 6), MUTED, 1, true)
		var label := clock_text(t * _pace.duration_ms)
		var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_string(
			font,
			Vector2(x - t * width, FLOOR_Y + 25),
			label,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			14,
			MUTED
		)


func _draw_pace() -> void:
	var line := PackedVector2Array()
	var top := Color(SIGNAL, 0.36)
	var bottom := Color(SIGNAL, 0.02)
	var fill := PackedColorArray([bottom, top, top, bottom])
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
		if i:
			var prev := line[-1]
			var strip := PackedVector2Array(
				[Vector2(prev.x, FLOOR_Y), prev, point, Vector2(point.x, FLOOR_Y)]
			)
			draw_primitive(strip, fill, PackedVector2Array())
		line.append(point)
	draw_polyline(line, SIGNAL, 2.0, true)
	draw_circle(line[peak_index], 6, INK, true, -1, true)
	draw_circle(line[peak_index], 4, BURST, true, -1, true)
