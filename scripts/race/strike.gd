class_name Strike
extends MeshInstance3D

const DECAY_MS := 145.0

var _fire := ShaderMaterial.new()
var _hits: Array[Dictionary] = []


func _init() -> void:
	var wave := QuadMesh.new()
	wave.size = Vector2(2.0, 2.0)
	mesh = wave
	_fire.shader = preload("res://scripts/race/strike.gdshader")
	material_override = _fire
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	hide()


func judge(event: Dictionary) -> void:
	if event.kind in ["perfect", "hit"]:
		_hits.append(event)
	else:
		_hits.clear()


## Overlapping catches share one pulse. A fresh tap can't cut off the previous arrival.
func present(ms: float, center: Vector3, hue: float) -> float:
	while not _hits.is_empty() and ms - _hits[0].at_ms >= ShardField.FEED_MS + DECAY_MS:
		_hits.pop_front()
	visible = not _hits.is_empty()
	if not visible:
		return 0.0
	position = center
	var charge := 0.0
	var age := 0.0
	for hit in _hits:
		var since: float = ms - hit.at_ms
		var strength := smoothstep(0.68, 1.0, since / ShardField.FEED_MS)
		strength *= 1.0 - smoothstep(0.0, DECAY_MS, since - ShardField.FEED_MS)
		strength *= 1.0 if hit.kind == "perfect" else 0.76
		if strength >= charge:
			charge = strength
			age = since
	var release := maxf(0.0, (age - ShardField.FEED_MS) / DECAY_MS)
	var radius := 0.32 + 0.39 * minf(1.0, age / ShardField.FEED_MS)
	scale = Vector3.ONE * (radius + 0.82 * (1.0 - (1.0 - release) ** 3))
	_fire.set_shader_parameter(&"race_hue", hue)
	_fire.set_shader_parameter(&"charge", charge)
	_fire.set_shader_parameter(&"release", release)
	return charge
