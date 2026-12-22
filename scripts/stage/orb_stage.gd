class_name OrbStage
extends ColorRect

const AFTERIMAGE := preload("res://scripts/stage/afterimage.gdshader")
const CRUISE_MPS := RaceFlight.CRUISE

# gdlint:ignore = class-variable-name
static var LENS: Shader = (
	load("res://scripts/stage/fast/lens.gdshader")
	if WebDetail.fast
	else load("res://scripts/stage/lens.gdshader")
)

## World-space course tangent at the player, independent of camera bank and steering.
var heading := Vector3.FORWARD

var course_eye: Camera3D
var coarse := not "--short-trails" in OS.get_cmdline_user_args()
var cities := not "--dark" in OS.get_cmdline_user_args()
var _scenery: SubViewport
var _world: SubViewport
var _camera: Camera3D
var _orbs: Array[Orb]
var _lens := ShaderMaterial.new()
var _targets: Array[SubViewport] = []
var _trails: Array[ShaderMaterial] = []
var _read := 0
var _history_valid := false
var _clock := 0.0
var _song_trip := -1.0
var _afterimages := true
var _orb_lenses := PackedVector4Array([Vector4.ZERO, Vector4.ZERO])
var _orb_echoes := PackedVector4Array([Vector4.ZERO, Vector4.ZERO])
var _orb_effects := PackedVector4Array([Vector4.ZERO, Vector4.ZERO])


func configure(world: SubViewport, camera: Camera3D, orbs: Array[Orb]) -> void:
	process_priority = 2
	_world = world
	_camera = camera
	_orbs = orbs
	_lens.shader = LENS
	_lens.set_shader_parameter(&"noise_grid", ValueNoise.grid())
	_lens.set_shader_parameter(&"world", _world.get_texture())
	material = _lens
	_scenery = SubViewport.new()
	_scenery.own_world_3d = true
	_scenery.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_scenery.size = world.size
	add_child(_scenery)
	course_eye = Camera3D.new()
	course_eye.environment = world.find_world_3d().environment
	_scenery.add_child(course_eye)
	_lens.set_shader_parameter(&"course_image", _scenery.get_texture())
	for i in 2:
		var target := SubViewport.new()
		target.name = "Afterimage%d" % i
		target.disable_3d = true
		target.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(target)
		_targets.append(target)
		var trail := ShaderMaterial.new()
		trail.shader = AFTERIMAGE
		trail.set_shader_parameter(&"world", _world.get_texture())
		_trails.append(trail)
		var pass_rect := ColorRect.new()
		pass_rect.material = trail
		target.add_child(pass_rect)
		pass_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in 2:
		_trails[i].set_shader_parameter(&"previous", _targets[1 - i].get_texture())


func show_title() -> void:
	_scenery.render_target_update_mode = SubViewport.UPDATE_DISABLED
	heading = Vector3.FORWARD
	_history_valid = false
	_song_trip = -1.0
	_afterimages = true
	_set_flyby(0.0)
	_lens.set_shader_parameter(&"song_trip", _song_trip)
	_lens.set_shader_parameter(&"race_speed", -1.0)


func show_world(score: SongWorld, ms: float, pose: StarRoute.Pose) -> void:
	_sample_song(score, ms, -1.0)
	_set_flyby(pose.visibility)
	if pose.visibility > 0.0:
		_lens.set_shader_parameter(&"flyby_seed", pose.seed_fraction)
		_project_mass(Vector3(pose.obstacle.x, pose.obstacle.y, 0.0), pose.radius)


func show_race(world: SongWorld, ms: float, speed01: float, distance_m: float) -> void:
	if _scenery.size != _world.size:
		_scenery.size = _world.size
	_scenery.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	course_eye.global_transform = _camera.global_transform
	course_eye.fov = _camera.fov
	_lens.set_shader_parameter(&"sky_basis", _camera.global_basis)
	_lens.set_shader_parameter(&"slope", tan(deg_to_rad(_camera.fov * 0.5)))
	_lens.set_shader_parameter(&"coarse", coarse)
	_lens.set_shader_parameter(&"passage", distance_m if cities else -1.0)
	var travel_s := minf(0.0, ms * 0.001) + distance_m / CRUISE_MPS
	_sample_song(world, ms, speed01, travel_s)
	var horizon := _camera.unproject_position(_camera.global_position + heading * 1000.0)
	_lens.set_shader_parameter(&"horizon", horizon / Vector2(_world.size))
	_set_flyby(0.0)


func bend_stars(center: Vector3, radius: float, companion := Vector3.INF) -> void:
	var depth := -_camera.to_local(center).z
	if radius <= 0.0 or depth <= radius:
		_set_flyby(0.0)
		return
	_project_mass(center, radius)
	_set_flyby(smoothstep(radius, 3.0 * radius, depth), _proximity(center, radius))
	if companion.is_finite():
		var other_depth := -_camera.to_local(companion).z
		if other_depth > radius:
			var uv := _camera.unproject_position(companion) / Vector2(_world.size)
			var force := (
				_proximity(companion, radius) * smoothstep(radius, 3.0 * radius, other_depth)
			)
			_lens.set_shader_parameter(&"companion", Vector3(uv.x, uv.y, force))


func _proximity(center: Vector3, radius: float) -> float:
	var offset := center - _orbs[0].global_position
	var gap := maxf(0.0, offset.length() - radius - _orbs[0].active_radius) / radius
	var passage := smoothstep(-6.0 * radius, 0.0, offset.dot(heading.normalized()))
	return passage / (1.0 + 0.08 * gap * gap)


func _set_flyby(visibility: float, proximity := 0.0) -> void:
	_lens.set_shader_parameter(&"companion", Vector3.ZERO)
	_lens.set_shader_parameter(&"flyby_visibility", visibility)
	_lens.set_shader_parameter(&"flyby_proximity", proximity)


func _sample_song(score: SongWorld, ms: float, speed: float, travel_s := NAN) -> void:
	var seconds := ms * 0.001
	if _song_trip < 0.0 or absf(_clock - seconds) > 0.1:
		_history_valid = false
	_clock = seconds
	_song_trip = score.trip_at(ms)
	_afterimages = speed < 0.0
	if speed >= 0.0:
		var rush := speed * (0.7 + 0.3 * speed)
		_song_trip = lerpf(0.36 * _song_trip, 0.84 + 0.16 * _song_trip, rush)
	score.sky.apply_to(_lens, ms, travel_s)
	_lens.set_shader_parameter(&"race_speed", speed)
	_lens.set_shader_parameter(&"song_trip", _song_trip)
	_lens.set_shader_parameter(&"tone", score.fingerprint.tone)


func _project_mass(spot: Vector3, radius: float) -> void:
	var center := _camera.unproject_position(spot)
	var pixels := Vector2(_world.size)
	var rim := _camera.unproject_position(spot + _camera.global_basis.y * radius)
	_lens.set_shader_parameter(&"flyby_center_uv", center / pixels)
	_lens.set_shader_parameter(&"flyby_radius_heights", center.distance_to(rim) / pixels.y)


func _process(delta: float) -> void:
	if _song_trip < 0.0:
		_clock += delta
	var pixels := Vector2(_world.size)
	var aspect := pixels.x / pixels.y
	for i in _orbs.size():
		var orb := _orbs[i]
		var active := orb.is_visible_in_tree()
		if active != (_orb_lenses[i].z > 0.0):
			_history_valid = false
		if not active:
			_orb_lenses[i] = Vector4.ZERO
			_orb_echoes[i] = Vector4.ZERO
			_orb_effects[i] = Vector4.ZERO
			continue
		var position_3d := orb.visual_center()
		var center := _camera.unproject_position(position_3d)
		var top := _camera.unproject_position(position_3d + Vector3.UP * orb.active_radius)
		var uv := center / pixels
		var radius := center.distance_to(top) / pixels.y
		var strength := lerpf(0.62, 1.38, orb.energy)
		_orb_lenses[i] = Vector4(uv.x, uv.y, radius, orb.params.distortion * strength)
		_orb_echoes[i] = Vector4(
			orb.echo_offset.x / aspect,
			orb.echo_offset.y,
			orb.echo_strength,
			orb.params.blur * strength
		)
		var trip := orb.params.trip
		if _song_trip >= 0.0:
			trip = minf(1.0, trip * _song_trip / OrbParams.DEFAULT_TRIP)
		_orb_effects[i] = Vector4(trip, orb.params.space, orb.energy, 0.0)
	_lens.set_shader_parameter(&"aspect", aspect)
	_lens.set_shader_parameter(&"clock", _clock)
	_lens.set_shader_parameter(&"orbs", _orb_lenses)
	_lens.set_shader_parameter(&"echoes", _orb_echoes)
	_lens.set_shader_parameter(&"effects", _orb_effects)
	_update_history(delta, aspect)


func _update_history(delta: float, aspect: float) -> void:
	var enabled := _afterimages and (_orb_effects[0].x > 0.0 or _orb_effects[1].x > 0.0)
	_lens.set_shader_parameter(&"has_history", enabled and _history_valid)
	if not enabled:
		_history_valid = false
		return
	var size := (_world.size / 2).max(Vector2i(2, 2))
	if size != _targets[0].size:
		for target in _targets:
			target.size = size
		_history_valid = false
		_lens.set_shader_parameter(&"has_history", false)
	# Present the completed target while its partner records the next frame.
	var write := 1 - _read
	var trail := _trails[write]
	trail.set_shader_parameter(&"has_history", _history_valid)
	trail.set_shader_parameter(&"aspect", aspect)
	trail.set_shader_parameter(&"clock", _clock)
	trail.set_shader_parameter(&"fold", smoothstep(0.6, 1.0, _song_trip))
	trail.set_shader_parameter(&"frame_dt", minf(delta, 0.067))
	trail.set_shader_parameter(&"orbs", _orb_lenses)
	trail.set_shader_parameter(&"effects", _orb_effects)
	_lens.set_shader_parameter(&"history", _targets[_read].get_texture())
	_targets[write].render_target_update_mode = SubViewport.UPDATE_ONCE
	_read = write
	_history_valid = true
