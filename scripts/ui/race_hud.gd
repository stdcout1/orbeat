class_name RaceHud
extends FlightConsole

const GLINT := preload("res://scripts/ui/visor/glint.png")
const STRIKE := Vector2(492, RaceMeter.BEAT_Y)
const LOOKAHEAD := 1150.0
const MOON := Color("b8dfe5")
const SUN := Color("ffdbab")

static var _dot := _dot_texture()

var pilots := 1
var meter := RaceMeter.new()
var _duration_ms: int
var _times: PackedInt64Array
var _flight: RaceFlight
var _ms := -INF
var _title: Label


func configure(
	course: SongLibrary.Course, flight: RaceFlight, times: PackedInt64Array, practice := false
) -> void:
	_flight = flight
	_times = times
	_duration_ms = course.package.duration_ms
	var title := "Practice   /   " + course.title if practice else course.title
	_title = caption(self, title, Rect2(0, 0, 238, 30), 19)
	_title.add_theme_constant_override("outline_size", 4)
	_title.add_theme_color_override("font_outline_color", Color(INK, 0.72))
	add_child(meter)
	hide()


func present(ms: float) -> void:
	_ms = ms
	meter.present(ms, _flight)
	_title.position = Vector2(40 + 16 * meter.rush, 19 + 7 * meter.rush) + _flight.xy
	show()
	queue_redraw()


func _draw() -> void:
	if not _flight or not is_finite(_ms):
		return
	_route()
	_horizon()
	_taps()
	if meter.countdown:
		var hint := "Dodge planets. Fly through openings."
		if pilots > 1:
			hint = "%d pilots    /    Farthest wins." % pilots
		_label(Vector2(640, 306), hint + " Tap K or L on the beat.", 22, ICE)


func _route() -> void:
	var origin := _title.position + Vector2(0, 38)
	var elapsed := clampf(_ms / _duration_ms, 0.0, 1.0)
	var end := origin + Vector2(230, 6 * meter.rush)
	var cursor := origin.lerp(end, elapsed)
	draw_line(origin, end, Color(INK, 0.62), 3, true)
	draw_line(cursor, end, Color(MOON, 0.46), 1, true)
	draw_line(origin, cursor, SUN, 1.4, true)
	_glint(cursor, Vector2(52, 30), SUN)
	_disc(cursor, 3, SUN)
	_label(
		origin + Vector2(0, 24),
		"%d m" % roundi(_flight.distance_m),
		17,
		SUN,
		HORIZONTAL_ALIGNMENT_LEFT
	)
	_label(
		end + Vector2(0, 24),
		clock_text(_duration_ms - maxf(_ms, 0)),
		17,
		ICE,
		HORIZONTAL_ALIGNMENT_RIGHT
	)
	var right := Vector2(1280 - origin.x, origin.y - 16)
	if pilots == 1:
		_label(right, "ESC     EXIT", 15, MOON, HORIZONTAL_ALIGNMENT_RIGHT)


func _horizon() -> void:
	var rush := meter.rush
	var origin := meter.crown + Vector2(0, 49 + 6 * rush)
	var caption_at := origin + Vector2(0, 5)
	if meter.response.x < 1.0:
		_label(caption_at, "I M P A C T", 17, ALERT)
	elif meter.response.z < 1.0:
		_label(caption_at, "S K I M", 17, Color("80ffcd"))
	else:
		_label(caption_at, "K M / H", 15, ICE)
	var fill := _flight.speed01
	var high := meter.flare
	if high > 0.01:
		var lift := Color("ffb681", high)
		var pulse := Color("ff98ea", high)
		for side: float in [-1.0, 1.0]:
			var arc := PackedVector2Array()
			var iridescence := PackedColorArray()
			for j in 36:
				var f := j / 35.0
				arc.append(
					_arc(origin, 0.5 + side * (0.05 + f * 0.51)) + Vector2(0, 6 + f * high * 5)
				)
				var beam := lift.lerp(pulse, f)
				beam.a *= sin(PI * f)
				iridescence.append(beam)
			draw_polyline_colors(arc, iridescence, 1.0 + 3.0 * high, true)
	var line := PackedVector2Array()
	var colors := PackedColorArray()
	var tip := _arc(origin, fill)
	for i in 81:
		var t := i / 80.0
		var ink := MOON.lerp(SUN, t)
		if t > fill:
			ink = Color(MOON, 0.42)
		line.append(_arc(origin, t))
		colors.append(ink)
	draw_polyline(line, Color(INK, 0.8), 6, true)
	draw_polyline_colors(line, colors, 2.4, true)
	for i in 5:
		_disc(_arc(origin, i / 4.0), 2.6, Color(ICE, 0.82))
	_glint(tip, Vector2(112, 62) * (0.72 + 0.28 * rush + meter.pulse * 0.45), SUN)
	_disc(tip, 3.4 + meter.pulse, ICE)


func _arc(origin: Vector2, t: float) -> Vector2:
	var bend := 2.0 * t - 1.0
	return origin + Vector2(bend * 182.0, 16.0 - 35.0 * bend * bend)


static func _dot_texture() -> GradientTexture2D:
	var disc := GradientTexture2D.new()
	disc.fill = GradientTexture2D.FILL_RADIAL
	disc.fill_from = Vector2(0.5, 0.5)
	disc.fill_to = Vector2(1.0, 0.5)
	disc.gradient = Gradient.new()
	disc.gradient.offsets = PackedFloat32Array([0.82, 1.0])
	disc.gradient.colors = PackedColorArray([Color.WHITE, Color(Color.WHITE, 0.0)])
	return disc


func _disc(at: Vector2, radius: float, ink: Color) -> void:
	var half := Vector2.ONE * (radius * 1.1)
	draw_texture_rect(_dot, Rect2(at - half, half * 2.0), false, ink)


func _glint(at: Vector2, size: Vector2, ink: Color) -> void:
	draw_texture_rect(GLINT, Rect2(at - size * 0.5, size), false, ink)


func _taps() -> void:
	var rail := PackedVector2Array()
	for i in 33:
		rail.append(_note_at(i / 32.0))
	draw_polyline(rail, Color(INK, 0.75), 7, true)
	draw_polyline(rail, Color(MOON, 0.9), 1.7, true)
	var color := meter.accent
	var target := ICE.lerp(color, meter.pulse)
	_disc(STRIKE, 19, Color(INK, 0.8))
	draw_circle(STRIKE, 16, target, false, 2.5, true)
	if meter.age_ms < 280.0:
		var ring := meter.age_ms / 280.0
		var ink := Color(color, 1.0 - ring)
		if meter.tint == ALERT:
			draw_circle(STRIKE, 29.0 - 20.0 * ring, ink, false, 2.6, true)
		else:
			draw_circle(STRIKE, 17.0 + 19.0 * ring, ink, false, 2.0, true)
			if meter.tint == SIGNAL:
				draw_circle(STRIKE, 13.0 + 13.0 * ring, ink, false, 1.4, true)
			_glint(STRIKE, Vector2(184, 142) * (0.53 + meter.pulse), ink)
	for i in range(_times.bsearch(_ms - 60), _times.size()):
		var eta := _times[i] - _ms
		if eta > LOOKAHEAD:
			break
		var at := _note_at(eta / LOOKAHEAD)
		var near := absf(eta) <= RaceFlight.WINDOW_MS
		if _flight.weight.is_valid() and _flight.weight.call(_times[i]) >= 3:
			draw_circle(at, 12.8, SUN, false, 1.9, true)
		_disc(at, 10, Color(INK, 0.82))
		_disc(at, 8 if near else 7, SUN if near else MOON)
		_disc(at - Vector2(1.4, 1.4), 5.1, ICE)
		if near:
			_glint(at, Vector2(55, 72), ICE)
	_label(STRIKE + Vector2(0, 38), "K / L", 14, ICE)
	_label(meter.streak_at + Vector2(0, 39), "HIT STREAK", 14, ICE)
	if not meter.timing.is_empty():
		_label(Vector2(404 + 12 * meter.rush, RaceMeter.BEAT_Y + 32), meter.timing, 15, MOON)


func _note_at(t: float) -> Vector2:
	return STRIKE + Vector2(306 * t, -t * t * (6 + 12 * meter.rush + _flight.xy.y * 3))


func _label(
	at: Vector2, value: String, pixels: int, ink: Color, align := HORIZONTAL_ALIGNMENT_CENTER
) -> void:
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		at.x -= width * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		at.x -= width
	draw_string_outline(font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, 4, Color(INK, 0.76))
	draw_string(font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, ink)
