extends Node3D
## godot --path . res://scripts/notes/demo/shard_demo.tscn [-- --opal | --stress]

const KIND := ShardField.Kind
const LOOP_MS := 4000.0
const BOUNCE_MS := 3000.0
const PATTERN := [
	[0, 0, KIND.COMBO],
	[0, 3, KIND.COMBO],
	[250, 1, KIND.SLICE],
	[500, 2, KIND.SMASH],
	[750, 3, KIND.SLICE],
	[1000, 0, KIND.SMASH],
	[1000, 2, KIND.SMASH],
	[1250, 1, KIND.SLICE],
	[1500, 3, KIND.SLICE],
	[1750, 2, KIND.SMASH],
	[2000, 1, KIND.COMBO],
	[2000, 2, KIND.COMBO],
	[2250, 3, KIND.SLICE],
	[2500, 0, KIND.SMASH],
	[2750, 1, KIND.SLICE],
	[BOUNCE_MS, 2, KIND.SMASH],
	[3250, 0, KIND.SMASH],
	[3500, 1, KIND.SLICE],
	[3500, 3, KIND.SLICE],
]

var _field := ShardField.new()
var _song_ms := 0.0
var _stress := false

@onready var _a: Orb = $OrbA
@onready var _b: Orb = $OrbB


func _ready() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_4X
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	_a.partner = _b
	_b.partner = _a
	add_child(_field)
	var args := OS.get_cmdline_user_args()
	_stress = "--stress" in args
	if _stress:
		_stress_chart()
	else:
		_demo_chart()
	if "--opal" in args:
		_field.shard_material.set_shader_parameter(&"iridescence", 1.0)


func _process(delta: float) -> void:
	_song_ms = fposmod(_song_ms + delta * 1000.0, LOOP_MS)
	# Play the middle repeat so both the approach and the shatter cross the loop seam.
	_field.advance(LOOP_MS + _song_ms)
	if not _stress:
		var since_bounce := fposmod(_song_ms - BOUNCE_MS, LOOP_MS)
		_b.energy = 0.5 * smoothstep(0.0, ShardField.FX_MS, since_bounce)


func _demo_chart() -> void:
	var rows := []
	for cycle in 3:
		for note: Array in PATTERN:
			rows.append([cycle * LOOP_MS + note[0], note[1], note[2]])
	var starts := [
		Vector3(-11, 6, -7), Vector3(-11, -6, -7), Vector3(11, 6, -7), Vector3(11, -6, -7)
	]
	_field.configure(rows, starts, [_a.position, _a.position, _b.position, _b.position])
	for i in rows.size():
		if fposmod(rows[i][0], LOOP_MS) == BOUNCE_MS:
			_field.bounce(i)
		else:
			_field.shatter(i)


func _stress_chart() -> void:
	var starts := PackedVector3Array()
	var targets := PackedVector3Array()
	for lane in 20:
		var side := -1.0 if lane % 2 == 0 else 1.0
		starts.append(Vector3(11.8 * side, 6.5 - 13.0 * (lane / 2) / 9.0, -9.0))
		targets.append(_a.position if side < 0.0 else _b.position)
	var rows := []
	for i in 1200:
		rows.append([i * 10, i % 20, i % 3])
	_field.configure(rows, starts, targets, 2000.0)
	_field.advance(LOOP_MS + 5.0)
	print("Stress chart: ", _field.active_count(), " shards in window ", get_window().size)
