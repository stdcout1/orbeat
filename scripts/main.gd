extends Node3D

const SONG := "res://songs/dawnline/package"

var preview := false
var song: SongStage
var shards: ShardField
var score: SongWorld

var _homes := PackedVector3Array()

@onready var _world: SubViewport = $World
@onready var _camera: Camera3D = $World/Camera3D
@onready var _stage: OrbStage = $Post
@onready var _orbs: Array[Orb] = [$World/OrbA, $World/OrbB]


## Seconds per beat at the given tempo.
static func beat_interval(bpm: float) -> float:
	assert(bpm > 0.0, "bpm must be positive")
	return 60.0 / bpm


func _ready() -> void:
	print("Orbeat started")
	if OS.has_feature("web"):
		print("Web detail: ", "fast" if WebDetail.fast else "full")
	if WebDetail.fast:
		_world.msaa_3d = Viewport.MSAA_DISABLED
	get_viewport().size_changed.connect(_size_world)
	_size_world()
	_stage.configure(_world, _camera, _orbs)
	var args := OS.get_cmdline_user_args()
	if not preview and "--preview" not in args and "--no-song" not in args:
		RaceWarmup.prepare(self)
		_orbs[1].hide()
		_orbs[1].process_mode = Node.PROCESS_MODE_DISABLED
		var game := RaceSession.new(_stage, _camera, _orbs[0])
		game.name = &"Race"
		add_child(game)
		set_process(false)
		return
	_orbs[0].partner = _orbs[1]
	_orbs[1].partner = _orbs[0]
	var tuning := TuningPanel.new()
	tuning.name = &"TuningPanel"
	for orb in _orbs:
		tuning.presets.append(orb.params)
	add_child(tuning)
	if not "--no-song" in OS.get_cmdline_user_args():
		_start_song()


func _process(_delta: float) -> void:
	if song and song.clock.playing:
		_present(song.clock.song_ms)


func _present(ms: float) -> void:
	var pose := score.route.sample(ms)
	for side in _orbs.size():
		var offset := pose.left if side == 0 else pose.right
		var target := _homes[side] + Vector3(offset.x, offset.y, 0.0)
		_orbs[side].position = target
		for lane in ChartShards.LANES_PER_PLAYER:
			shards.aim(side * ChartShards.LANES_PER_PLAYER + lane, target)
	shards.advance(ms)
	_stage.show_world(score, ms, pose)


func _start_song() -> void:
	var result := M2mPackage.load(SONG)
	if result is ChartError:
		push_error("Cannot load %s: %s" % [SONG, result])
		return
	var package: M2mPackage = result
	var entry := package.find_map("full", "normal", "", ChartShards.LANES_PER_PLAYER)
	if not entry:
		push_error("Cannot find a four-lane full normal map in %s" % SONG)
		return
	result = package.load_map(entry.id)
	if result is ChartError:
		push_error("Cannot load %s: %s" % [entry.id, result])
		return
	var chart: ChartMap = result
	if chart.lane_count != entry.lane_count:
		push_error("Lane count for %s does not match the manifest" % entry.id)
		return
	if package.timing is ChartError:
		push_error("Cannot load timing for %s: %s" % [SONG, package.timing])
		return

	score = SongWorld.build(package, SONG.get_base_dir(), OS.get_cmdline_user_args())
	print(
		(
			"World: seed %d, trip %.3f, peak %.2f"
			% [score.fingerprint.seed_value, score.fingerprint.trip, score.peak_trip]
		)
	)
	var rows := ChartShards.rows(chart)
	var targets := PackedVector3Array()
	for orb in _orbs:
		_homes.append(orb.position)
		for lane in chart.lane_count:
			targets.append(orb.position)
	shards = ShardField.new()
	shards.name = &"Shards"
	_world.add_child(shards)
	shards.configure_flights(rows, ChartShards.flights(rows, targets), targets)
	for i in rows.size():
		shards.shatter(i)
	song = SongStage.new()
	song.name = &"Song"
	song.clock.lead_in_ms = shards.max_travel_ms
	add_child(song)
	song.clock.finished.connect(func() -> void: _present(song.clock.song_ms))
	song.start(SONG + "/audio.wav", _orbs, package.timing)
	if song.clock.playing:
		print("Song: %s, %d shards" % [package.title, rows.size()])


func _size_world() -> void:
	var size := get_window().size
	var base := get_window().content_scale_size
	if base.x > 0 and base.y > 0:
		var aspect := float(base.x) / base.y
		size = Vector2i(
			mini(size.x, roundi(size.y * aspect)), mini(size.y, roundi(size.x / aspect))
		)
	_world.size = size.max(Vector2i(2, 2))
