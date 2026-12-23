class_name RaceMeter
extends FlightConsole

const CALLS := {
	"perfect": "PERFECT", "hit": "HIT", "miss": "MISS", "crash": "COLLISION", "stray": "OFF BEAT"
}
const AQUA := Color("59fffc")
const BEAT_Y := 174.0
const CALL_END := Vector2(431, BEAT_Y - 2)
const FACE := preload("res://scripts/ui/visor/apside.png")
const GLYPHS := "0123456789PERFCTHIMSOBALN"
const CELL := Vector2(200, 280)

var age_ms := INF
var tint := ICE
var speed_kmh := 0
var judgement := ""
var timing := ""
var accent: Color:
	get:
		if tint == SIGNAL:
			return Color("ffe5c3")
		return Color("abf3ff") if tint == AQUA else tint
var crown := Vector2.ZERO
var streak_at := Vector2.ZERO
var pulse := 0.0
var rush := 0.0
var flare := 0.0
var countdown := 0
var response := Vector3.ONE
var _stamp := -INF
var _crash_ms := -INF
var _miss_ms := -INF
var _skim_ms := -INF
var _ink := ShaderMaterial.new()
var _streak := 0


func _ready() -> void:
	super()
	_ink.shader = preload("res://scripts/ui/phase_type.gdshader")
	material = _ink


func judge(event: Dictionary) -> void:
	match event.kind:
		"skim":
			_skim_ms = event.at_ms
			return
		"crash":
			_crash_ms = event.at_ms
			_miss_ms = -INF
			_skim_ms = -INF
		"miss":
			if event.at_ms - _miss_ms >= 300.0:
				_miss_ms = event.at_ms
			_skim_ms = -INF
		"stray":
			_skim_ms = -INF
	_stamp = event.at_ms
	judgement = CALLS[event.kind]
	timing = ""
	tint = ALERT
	if event.kind == "perfect":
		tint = SIGNAL
	elif event.kind == "hit":
		tint = AQUA
		timing = "EARLY" if event.at_ms < event.time_ms else "LATE"


func present(ms: float, flight: RaceFlight) -> void:
	response = Vector3(
		clampf((ms - _crash_ms) / 510.0, 0.0, 1.0),
		clampf((ms - _miss_ms) / 260.0, 0.0, 1.0),
		clampf((ms - _skim_ms) / 640.0, 0.0, 1.0)
	)
	_streak = flight.streak
	countdown = ceili(-ms * 0.001) if ms < -280 else 0
	age_ms = maxf(0.0, ms - _stamp)
	if age_ms >= 430.0:
		judgement = ""
		timing = ""
	speed_kmh = roundi(flight.speed_mps * 3.6)
	pulse = 1.0 - smoothstep(0.0, 220.0, age_ms)
	flare = flight.bloom(ms)
	rush = smoothstep(0.3, 1.0, flight.speed01)
	crown = Vector2(640, 55 + 6 * rush) + flight.xy * Vector2(4, -2)
	streak_at = Vector2(924 - 20 * rush, BEAT_Y - 7 - 3 * rush)
	var focus := Vector2(640, 360) + flight.xy * Vector2(23, -26)
	_ink.set_shader_parameter(&"seconds", ms * 0.001)
	_ink.set_shader_parameter(&"rush", rush + 0.58 * flare)
	_ink.set_shader_parameter(&"pulse", pulse)
	_ink.set_shader_parameter(&"focus", focus)
	queue_redraw()


func _draw() -> void:
	var face := ICE.lerp(ALERT, pulse) if tint == ALERT else ICE
	_inscribe(
		crown,
		str(speed_kmh),
		68 + 12 * rush + 4 * pulse + 14 * flare,
		face.lerp(Color("ffbf6f"), flare)
	)
	_inscribe(streak_at, str(_streak), 34 + 4 * pulse, face)
	if countdown:
		_inscribe(Vector2(640, 236), str(countdown), 62, ICE)
	if not judgement.is_empty():
		var color := Color(accent, 1.0 - smoothstep(255.0, 430.0, age_ms))
		var at := CALL_END + Vector2(12 * rush, -4 * pulse)
		_inscribe(at, judgement, 34 + 3 * pulse, color, true)


func _inscribe(at: Vector2, value: String, height: float, color: Color, callout := false) -> void:
	var advance := height * (0.82 if callout else 0.705)
	var width := (value.length() - 1) * advance
	at.x -= width + 0.32 * height if callout else width * 0.5
	var size := Vector2(height, 1.4 * height)
	for letter in value:
		var index := GLYPHS.find(letter)
		if index >= 0:
			var tile := Vector2(index % 10, floori(index * 0.1)) * CELL
			draw_texture_rect_region(FACE, Rect2(at - 0.5 * size, size), Rect2(tile, CELL), color)
		at.x += advance
