class_name RaceSession
extends Node

var pilot_file := "user://pilot.txt"

var library := SongLibrary.new()
var menu := LaunchMenu.new()
var race: RaceRun
var link := RaceLink.new()
var community := CommunityLibrary.new()
var preview := AudioStreamPlayer.new()
var selection: SongLibrary.Course

var _preview_fade: Tween

var _stage: OrbStage
var _camera: Camera3D
var _orb: Orb
var _songs: Array[SongLibrary.Entry]
var _index := 0
var _online := false
var _room: Dictionary
var _message := ""
var _can_download := false
var _seats: Array
var _seat := -1
var _tier := "normal"


func _init(stage: OrbStage, camera: Camera3D, orb: Orb) -> void:
	_stage = stage
	_camera = camera
	_orb = orb


func _ready() -> void:
	process_priority = 1
	add_child(library)
	add_child(menu)
	add_child(link)
	add_child(community)
	add_child(preview)
	community.connect_menu(menu, library, _url)
	community.installed.connect(_use_download)
	menu.preview_requested.connect(_preview)
	menu.preview_stopped.connect(_stop_preview)
	preview.finished.connect(_stop_preview)
	menu.import_requested.connect(library.pick_import)
	library.reading_zip.connect(
		menu.show_status.bind(
			"Local import", "Reading ZIP", "Checking the map and audio on this device.", ""
		)
	)
	library.imported.connect(_imported)
	library.import_failed.connect(_import_failed)
	menu.select_song.connect(_select_song)
	menu.select_map.connect(_select_map)
	menu.pilot_changed.connect(_paint)
	menu.enter.connect(_enter)
	menu.back.connect(_back)
	menu.download.connect(_request)
	menu.approve.connect(link.approve)
	menu.launch.connect(link.lock_room)
	link.waiting.connect(_waiting)
	link.room.connect(_lobby)
	link.notice.connect(_status)
	link.transfer.connect(_transfer)
	link.received.connect(_received)
	link.matched.connect(_match)
	link.starting.connect(_start)
	link.pack.connect(_positions)
	link.result.connect(_result)
	link.failed.connect(_back)

	var pilot := (
		FileAccess.get_file_as_string(pilot_file) if FileAccess.file_exists(pilot_file) else ""
	)
	if not LaunchMenu.valid_name(pilot):
		pilot = "Pilot%04d" % randi_range(1, 9999)
	menu.configure_pilot(pilot)
	_refresh_songs()
	_select_song(0)
	_back(library.last_error)
	if selection:
		print("Ready: %s (%s)" % [selection.title, selection.map_id])


func _paint(username: String) -> void:
	_orb.position = Vector3(3.1, 0.56, 0)
	_orb.scale = Vector3.ONE * 3.3
	_orb.energy = 0.95
	_orb.set_race(FlightConsole.pilot_hue(username), Vector2.ZERO)


func _refresh_songs() -> void:
	_songs = library.list_songs()
	_songs.sort_custom(
		func(a: SongLibrary.Entry, b: SongLibrary.Entry) -> bool:
			if a.package_dir == SongLibrary.BUILTIN or b.package_dir == SongLibrary.BUILTIN:
				return b.package_dir != SongLibrary.BUILTIN
			var order := a.title.naturalnocasecmp_to(b.title)
			return a.package_dir < b.package_dir if order == 0 else order < 0
	)


func _preview() -> void:
	if not selection or race or _online:
		return
	_stop_preview()
	preview.stream = selection.stream
	preview.volume_linear = 0.0
	var length := selection.package.duration_ms / 1000.0
	var span := minf(length, 12.0)
	preview.play(minf(length * 0.33, length - span))
	menu.set_previewing(true)
	_preview_fade = create_tween()
	var fade := minf(span * 0.25, 0.25)
	_preview_fade.tween_property(preview, "volume_linear", 0.55, fade)
	_preview_fade.tween_interval(span - 2.0 * fade)
	_preview_fade.tween_property(preview, "volume_linear", 0.0, fade)
	_preview_fade.tween_callback(_stop_preview)


func _stop_preview() -> void:
	if _preview_fade:
		_preview_fade.kill()
		_preview_fade = null
	preview.stop()
	preview.stream = null
	menu.set_previewing(false)


func _import_failed(message: String) -> void:
	if not race and not _online and menu.visible:
		menu.return_to_setup(message)


func _imported(entry: SongLibrary.Entry) -> void:
	if race or _online or not menu.visible:
		return
	_refresh_songs()
	for i in _songs.size():
		if _songs[i].package_dir == entry.package_dir:
			_select_song(i)
			if selection:
				community.imported(selection)
			return
	menu.return_to_setup("Could not reopen that map.")


func _select_song(index: int) -> void:
	_index = index
	menu.set_tracks(_songs, index)
	if _songs.is_empty():
		selection = null
		menu.set_chart(null, 0)
		return
	var ids := _songs[index].map_ids
	_select_map(_tier if "full." + _tier in ids else ids[0].trim_prefix("full."))


func _select_map(tier: String) -> void:
	_tier = tier
	selection = library.load_course(_songs[_index].package_dir, "full." + tier, selection)
	if selection:
		menu.set_chart(selection.chart, selection.package.duration_ms)
		menu.set_shareable(selection.package_dir != SongLibrary.BUILTIN)
	else:
		menu.set_chart(null, 0)
		menu.return_to_setup(library.last_error)


func _enter(mode: String, username: String, code: String) -> void:
	if race or _online or not menu.visible or (mode != "join" and not selection):
		return
	if preview.stream:
		_stop_preview()
	var file := FileAccess.open(pilot_file, FileAccess.WRITE)
	if file:
		file.store_string(username)
		file.close()
	_online = mode not in ["solo", "practice"]
	if not _online:
		_prepare(selection, RaceRun.Mode.PRACTICE if mode == "practice" else RaceRun.Mode.SOLO)
		_start(RaceRun.LEAD_MS)
		return
	menu.show_status("Online race", "Connecting", "")
	if mode == "join":
		link.join_private(_url(), username, code, RaceRun.LEAD_MS)
		return
	if mode == "queue":
		_prepare(selection)
		link.queue_public(
			_url(), username, selection.key, selection.package.duration_ms, RaceRun.LEAD_MS
		)
		return
	var archive := PackedByteArray()
	if mode == "share":
		archive = library.share(selection)
		if archive.is_empty():
			_back(library.last_error)
			return
	var offer := library.offer(selection, archive)
	if offer.is_empty():
		_back(library.last_error)
		return
	link.open_private(_url(), username, offer, archive, RaceRun.LEAD_MS)


func _prepare(course: SongLibrary.Course, mode := RaceRun.Mode.ONLINE) -> void:
	race = RaceRun.new()
	add_child(race)
	race.prepare(course, _stage, _camera, _orb, FlightConsole.pilot_hue(menu.pilot_name()), mode)
	race.completed.connect(_completed)


func _url() -> String:
	if OS.has_feature("web"):
		var location := JavaScriptBridge.get_interface("location")
		return (
			("wss://" if location.protocol == "https:" else "ws://") + str(location.host) + "/race"
		)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--server="):
			return arg.trim_prefix("--server=")
	return "wss://orbeat.nasirk.ca/race"


func _waiting() -> void:
	menu.show_status(
		"Public queue",
		"Finding a rival",
		(
			"%s   /   %s\nWaiting for the same map and difficulty."
			% [selection.title.left(34), _tier.capitalize()]
		)
	)


func _lobby(data: Dictionary) -> void:
	var arrived := _room.is_empty()
	_room = data
	if not arrived:
		menu.show_room(data, _message, _can_download)
		return
	var course := selection if data.id == data.host else library.locate(data.offer)
	if course:
		_load_room(course)
	else:
		_can_download = data.offer.size > 0
		_status(
			(
				"Map not in your library."
				if _can_download
				else "No shared copy. Leave and import this map first."
			)
		)


func _status(message: String) -> void:
	_message = message
	menu.show_room(_room, message, _can_download)


func _request() -> void:
	if _can_download:
		_can_download = false
		_status("Waiting for the host to approve your copy.")
		link.request_file()


func _transfer(upload: bool, done: int, total: int) -> void:
	var verb := "Uploading" if upload else "Downloading"
	if done < total:
		_status("%s   %d%%" % [verb, 100.0 * done / total])
	else:
		_status("Copy sent" if upload else "Checking download")


func _received(bytes: PackedByteArray) -> void:
	var course := library.accept_shared(bytes, _room.offer)
	if not course:
		_back(library.last_error)
		return
	_use_download(course)
	_load_room(course)


func _use_download(course: SongLibrary.Course) -> void:
	_refresh_songs()
	for i in _songs.size():
		if _songs[i].package_dir == course.package_dir:
			_index = i
			selection = course
			_tier = course.map_id.trim_prefix("full.")
			menu.set_tracks(_songs, i)
			menu.set_chart(course.chart, course.package.duration_ms)
			menu.set_shareable(course.package_dir != SongLibrary.BUILTIN)
			break


func _load_room(course: SongLibrary.Course) -> void:
	_prepare(course)
	_status("Ready")
	link.loaded(course.key, course.package.duration_ms)


func _match(id: int, seats: Array) -> void:
	_room = {}
	_seat = id
	_seats = seats
	race.join_pack(_camera, id, seats)
	menu.show_status("Start grid", "Syncing", "Waiting for %d pilots." % seats.size())


func _start(lead_ms: int) -> void:
	menu.hide()
	race.start(lead_ms)


func _positions(rows: Array) -> void:
	race.pack.receive(rows)


func _process(_delta: float) -> void:
	if _online and race and race.song.clock.playing and not race.flight.finished:
		link.report(roundi(race.song.clock.song_ms), race.flight.distance_m, race.flight.xy)


func _completed() -> void:
	if _online:
		link.finish(race.flight.distance_m)
		if race:
			race.stop()
			menu.show_status("Finish", "Waiting", "Checking the final distances.", "")
	else:
		_result("practice" if race.mode == RaceRun.Mode.PRACTICE else "solo", 1, [])


func _result(outcome: String, rank: int, rows: Array) -> void:
	var flight := race.flight
	var heading := (
		{
			"solo": "Solo finish",
			"practice": "Practice complete",
			"win": "You win",
			"loss": "Race finish",
			"draw": "Tie for first",
			"forfeit_win": "Last pilot. You win",
			"forfeit_loss": "Forfeit"
		}[outcome]
		as String
	)
	var stats := (
		"%d hits   /   %d misses   /   %d off beat\n%d best streak   /   %d collisions"
		% [flight.hits, flight.misses, flight.errors, flight.best_streak, flight.collisions]
	)
	if _online:
		menu.show_places(heading, rank, _seat, _seats, rows, stats)
	else:
		menu.show_status(heading, "%.2f m" % flight.distance_m, stats, "Back to menu")
	print("Finish: %s, %.3f m" % [outcome, flight.distance_m])
	_close()


func _back(message := "") -> void:
	_close()
	menu.show_menu(message)


func _close() -> void:
	_online = false
	_can_download = false
	_message = ""
	_room = {}
	_seat = -1
	_seats = []
	link.cancel()
	if race:
		race.stop()
		_stage.show_title()
		race.queue_free()
		race = null
		_paint(menu.pilot_name())


func _unhandled_key_input(event: InputEvent) -> void:
	if event.keycode == KEY_ESCAPE and event.pressed and not event.echo:
		if not library.reading and not (race and race.flight.finished):
			_back()
		get_viewport().set_input_as_handled()
