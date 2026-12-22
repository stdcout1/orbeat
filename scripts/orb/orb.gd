class_name Orb
extends Node3D
## One energy orb: a plasma cloud shaped by the Sculta model's puffs, star flares
## out of its core, and dust drifting off its edge. All three share one clock and colour law
## (cloud.gdshaderinc), so the breath and hue cycle stay locked across them.

const FLARE := preload("res://scripts/orb/flare.gdshader")
const DUST := preload("res://scripts/orb/dust.gdshader")
const MAX_PUFFS := 16
const MAX_WISPS := 6
const BOUND := 2.3
const CORE_SMOKE := 0.3
const RACE_RADIUS := 0.38
const AFTER_FLIGHT := 1

# gdlint:ignore=class-variable-name
static var CLOUD := (
	preload("res://scripts/orb/fast/cloud.gdshader")
	if WebDetail.fast
	else preload("res://scripts/orb/cloud.gdshader")
)

@export var params: OrbParams
@export var model: PackedScene
## Starting point in the hue cycle; the twins sit apart so each has its own colours.
@export_range(0.0, 1.0, 0.01) var hue0 := 0.88
@export var flare_count := 9

var energy: float = 0.5:
	set(value):
		energy = clampf(value, 0.0, 1.0)
var partner: Orb
var exhale := 0.0
var echo_offset := Vector2.ZERO
var echo_strength := 0.0
var active_radius := 1.0

var _geometry := Node3D.new()
var _cloud := MeshInstance3D.new()
var _flares: OrbFlares
var _dust := GPUParticles3D.new()
var _materials: Array[ShaderMaterial] = []
var _breaths := 0.0
var _flow_time := 0.0
var _hue_time := 0.0
var _age := 0.0
var _reaction := 0.0
var _incoming := 0.0
var _race_hue := -1.0
var _wisps := PackedVector4Array()
var _charge := 0.0


func visual_center() -> Vector3:
	return global_position if _race_hue >= 0.0 else _geometry.global_position


func set_race(
	hue: float, pull: Vector2, planet := Vector3.ZERO, radius := 0.0, plane := Basis.IDENTITY
) -> void:
	if _race_hue != hue:
		_race_hue = hue
		process_priority = AFTER_FLIGHT
		_flares.tidal = true
		for material in _materials:
			material.set_shader_parameter(&"race_hue", hue)
	active_radius = RACE_RADIUS * global_basis.x.length()
	var close_up := active_radius > 2.0 * RACE_RADIUS
	if close_up != _flares.close_up:
		_flares.close_up = close_up
		_cloud.material_override.set_shader_parameter(
			&"jitter_axis", Vector2.ZERO if close_up else null
		)
	echo_strength = 0.0
	echo_offset = Vector2.ZERO
	_cloud.material_override.set_shader_parameter(&"core_position", global_position)
	_cloud.material_override.set_shader_parameter(&"core_radius", active_radius)
	var tug := global_basis.inverse() * (plane * Vector3(pull.x, pull.y, 0.0))
	var axis := tug.normalized()
	var width := 0.56 - 0.12 * tug.length()
	_geometry.position = tug * 0.58
	_geometry.basis = Basis(
		Vector3.RIGHT * width + 0.92 * axis.x * tug,
		Vector3.UP * width + 0.92 * axis.y * tug,
		Vector3.BACK * width + 0.92 * axis.z * tug
	)
	_flares.global_transform = global_transform
	_flares.pull = tug
	_flares.sink = _ribbon_tip(planet, radius)


## Catch only the tips of the cloud facing the pearls. Keep the planetary stretch,
## flares and core position independent of the direction or size of a chord.
func absorb(
	directions: PackedVector3Array, plane: Basis, charge: float, dye := Vector2.ZERO
) -> void:
	_charge = charge
	var count := mini(directions.size(), MAX_WISPS)
	if count > 0:
		var to_cloud := _cloud.global_basis.inverse() * plane
		for i in count:
			var axis := (to_cloud * directions[i]).normalized()
			_wisps[i] = Vector4(axis.x, axis.y, axis.z, directions[i].length())
		_cloud.material_override.set_shader_parameter(&"wisps", _wisps)
	_cloud.material_override.set_shader_parameter(&"wisp_count", count)
	_cloud.material_override.set_shader_parameter(&"charge", charge)
	_cloud.material_override.set_shader_parameter(&"infusion", dye)


func _ribbon_tip(planet: Vector3, radius: float) -> Vector3:
	var offset := planet - global_position
	if radius <= 0.0 or offset.length() <= radius:
		return Vector3.ZERO
	var fade_depth := minf(active_radius, 0.5 * radius)
	return to_local(planet - offset.normalized() * (radius - fade_depth))


func puff_count() -> int:
	return _materials[0].get_shader_parameter(&"puff_count")


func _ready() -> void:
	_wisps.resize(MAX_WISPS)
	_geometry.name = &"Geometry"
	add_child(_geometry)
	_add_cloud()
	_flares = OrbFlares.new(_material(FLARE), params.seed, flare_count)
	_geometry.add_child(_flares)
	_add_dust()
	params.changed.connect(_apply_params)
	_apply_params()
	_process(0.0)


func _process(delta: float) -> void:
	_age += delta
	_breaths += delta * params.breath_rate
	_flow_time += delta * params.flow_speed * (lerpf(0.75, 1.25, energy) + 1.4 * _charge)
	_hue_time = fposmod(_hue_time + delta * params.hue_speed, 1.0)
	var cycles := _breaths + fposmod(params.seed * 0.61803399, 1.0)
	var phase := TAU * cycles
	var swell := 0.5 - 0.5 * cos(phase)
	exhale = maxf(0.0, sin(phase)) * lerpf(0.25, 1.0, energy)
	if _race_hue < 0.0:
		_pose_and_react(delta, swell)
	for material in _materials:
		material.set_shader_parameter(&"flow_time", _flow_time)
		material.set_shader_parameter(&"hue_time", _hue_time)
		material.set_shader_parameter(&"swell", swell)
		material.set_shader_parameter(&"breath_cycles", cycles)
		material.set_shader_parameter(&"energy", energy)
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var eye := _flares.global_transform.affine_inverse() * camera.global_position
		_flares.rebuild(eye, cycles, _flow_time, lerpf(0.8, 1.2, energy))


func _material(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	_materials.append(material)
	return material


func _add_cloud() -> void:
	var source := model.instantiate() as Node3D
	var puffs := PackedVector4Array()
	var centroid := Vector3.ZERO
	var weight := 0.0
	for node in source.find_children("puff_*", "MeshInstance3D", true, false):
		var puff := node as MeshInstance3D
		# glTF is Y-up; the layout was approved in Sculta's Z-up frame, so map it back.
		var gltf := puff.transform * puff.get_aabb().get_center()
		var center := Vector3(gltf.x, -gltf.z, gltf.y)
		var radius := 0.5 * puff.get_aabb().size.x
		puffs.append(Vector4(center.x, center.y, center.z, radius))
		centroid += center * radius
		weight += radius
	source.free()
	assert(puffs.size() > 0 and puffs.size() < MAX_PUFFS, "model needs 1..15 puffs")
	centroid /= weight
	for i in puffs.size():
		puffs[i] -= Vector4(centroid.x, centroid.y, centroid.z, 0.0)
	# Wrap the supernova core in smoke whatever the seed's layout leaves around it.
	puffs.append(Vector4(0.0, 0.0, 0.0, CORE_SMOKE))
	var count := puffs.size()
	puffs.resize(MAX_PUFFS)
	var cloud := _material(CLOUD)
	cloud.set_shader_parameter(&"noise_grid", ValueNoise.grid())
	cloud.set_shader_parameter(&"puffs", puffs)
	cloud.set_shader_parameter(&"puff_count", count)
	cloud.set_shader_parameter(&"bound", BOUND)
	var hull := SphereMesh.new()
	hull.radius = BOUND
	hull.height = BOUND * 2.0
	hull.radial_segments = 32
	hull.rings = 16
	_cloud.name = &"Cloud"
	_cloud.mesh = hull
	_cloud.material_override = cloud
	_cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cloud.extra_cull_margin = BOUND
	_geometry.add_child(_cloud)


func _add_dust() -> void:
	var flow := ParticleProcessMaterial.new()
	flow.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	flow.emission_sphere_radius = 1.15
	flow.direction = Vector3.ZERO
	flow.spread = 180.0
	flow.initial_velocity_min = 0.03
	flow.initial_velocity_max = 0.16
	flow.radial_accel_min = 0.01
	flow.radial_accel_max = 0.05
	flow.gravity = Vector3.ZERO
	flow.turbulence_enabled = true
	flow.turbulence_noise_strength = 0.6
	flow.turbulence_noise_scale = 2.4
	flow.turbulence_influence_min = 0.05
	flow.turbulence_influence_max = 0.15
	flow.scale_min = 0.35
	flow.scale_max = 1.3
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.2, 0.75, 1.0])
	fade.colors = PackedColorArray(
		[Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0)]
	)
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	flow.color_ramp = ramp
	var mote := QuadMesh.new()
	mote.size = Vector2(0.035, 0.035)
	mote.material = _material(DUST)
	_dust.name = &"Dust"
	_dust.amount = 220
	_dust.lifetime = 5.0
	_dust.preprocess = 5.0
	_dust.randomness = 1.0
	_dust.fixed_fps = 60
	_dust.use_fixed_seed = true
	_dust.seed = params.seed
	_dust.local_coords = true
	_dust.visibility_aabb = AABB(Vector3.ONE * -3.0, Vector3.ONE * 6.0)
	_dust.process_material = flow
	_dust.draw_pass_1 = mote
	_geometry.add_child(_dust)


func _apply_params() -> void:
	for material in _materials:
		material.set_shader_parameter(&"glow", params.glow)
		material.set_shader_parameter(&"seed", float(params.seed))
		material.set_shader_parameter(&"hue0", hue0)
	_materials[0].set_shader_parameter(&"wobble", params.wobble)
	_flares.material_override.set_shader_parameter(&"strength", 0.32 * params.flares / 0.5)
	(_dust.draw_pass_1.surface_get_material(0) as ShaderMaterial).set_shader_parameter(
		&"amount", params.wisps
	)


func _pose_and_react(delta: float, swell: float) -> void:
	var local_dir := Vector3.RIGHT
	if is_instance_valid(partner):
		local_dir = global_basis.inverse() * global_position.direction_to(partner.global_position)
		var follow := 1.0 - exp(-delta / 0.11)
		_incoming = lerpf(_incoming, partner.exhale, follow)
		_reaction = lerpf(_reaction, _incoming, follow)
	var strength := lerpf(0.55, 1.45, energy)
	var pulse := 1.0 + (swell - 0.5) * lerpf(0.068, 0.13, energy)
	active_radius = params.radius * pulse
	var lean := params.lean * strength * (0.78 + 0.68 * _reaction)
	var axis := Vector3.UP.cross(local_dir).normalized()
	var tilt := Basis(axis, lean * 0.22)
	var stretch := Basis(
		Vector3.RIGHT + 0.105 * lean * local_dir.x * local_dir,
		Vector3.UP + 0.105 * lean * local_dir.y * local_dir,
		Vector3.BACK + 0.105 * lean * local_dir.z * local_dir
	)
	_geometry.basis = tilt * stretch * active_radius
	var tremor := _tremor()
	var offset := tremor * params.tremble * strength
	_geometry.position = 0.115 * lean * local_dir + Vector3(offset.x, offset.y, 0.0) * 0.36
	echo_offset = (Vector2(0.007, -0.003) + offset * 0.29) * strength
	echo_strength = params.ghost * strength * (0.18 + 0.29 * absf(tremor.x))


func _tremor() -> Vector2:
	var tick := _age * 19.0 + float(params.seed) * 17.0
	var frame := floorf(tick)
	var weight := smoothstep(0.0, 0.87, tick - frame)
	return _tremor_sample(frame).lerp(_tremor_sample(frame + 1.0), weight)


func _tremor_sample(frame: float) -> Vector2:
	var x := fposmod(sin(frame * 17.714) * 26353.77, 1.0)
	var y := fposmod(sin(frame * 7.479) * 38977.82, 1.0)
	return Vector2(x, y) * 2.0 - Vector2.ONE
