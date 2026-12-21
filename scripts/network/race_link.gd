class_name RaceLink
extends Node
## One race per control socket. Terminal signals may immediately open another race.

signal waiting
signal room(data: Dictionary)
signal notice(reason: String)
signal transfer(upload: bool, done: int, total: int)
signal received(bytes: PackedByteArray)
signal matched(id: int, seats: Array)
signal starting(lead_ms: int)
signal pack(rows: Array)
signal result(outcome: String, rank: int, rows: Array)
signal failed(reason: String)

enum State { IDLE, CONNECTING, WAITING, QUEUED, ROOM, PROBING, READY, RACING, FINISHED }
enum Share { NONE, REQUESTED, TRANSFERRING, COMPLETE }

const TIMEOUT_MS := 5000
const LOBBY_TIMEOUT_MS := 30000
const SETTLE_MS := 100
const FINISH_MARGIN_MS := 50
const REPORT_INTERVAL_MS := 125

var _socket: WebSocketPeer
var _state := State.IDLE
var _url: String
var _entry: Dictionary
var _duration_ms: int
var _lead_ms: int
var _id := -1
var _seats: Dictionary
var _rows: Dictionary
var _offer: Dictionary
var _loaded := false
var _locking := false
var _approving: Dictionary
var _archive: PackedByteArray
var _share := Share.NONE
var _file: RaceTransfer
var _last_pong: int
var _last_ping: int
var _pings: Array[int]
var _samples: int
var _min_rtt: int
var _offset_ms: int
var _last_report: int
var _last_song_ms: int
var _last_mm: int


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


static func valid_name(username: String) -> bool:
	return RaceWire.name_pattern.search(username) != null


func open_private(
	url: String, username: String, offer: Dictionary, archive: PackedByteArray, lead_ms: int
) -> void:
	cancel()
	_offer = offer.duplicate()
	if not RaceWire.offer(_offer) or _offer.size != archive.size():
		_fail("Invalid song offer")
		return
	_archive = archive.duplicate()
	if not _archive.is_empty():
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		if hash.update(_archive) != OK or hash.finish().hex_encode() != _offer.sha256:
			_fail("Song data does not match the offer")
			return
	_duration_ms = _offer.duration_ms
	_connect(url, {"type": "create", "name": username, "offer": _offer}, lead_ms)


func join_private(url: String, username: String, code: String, lead_ms: int) -> void:
	cancel()
	code = code.to_upper()
	if not RaceWire.code_pattern.search(code):
		_fail("Use a six-character room code (no I, O, 0 or 1)")
		return
	_connect(url, {"type": "join", "name": username, "code": code}, lead_ms)


func queue_public(
	url: String, username: String, key: String, duration_ms: int, lead_ms: int
) -> void:
	cancel()
	if not RaceWire.sha(key) or not RaceWire.integer(duration_ms, 1, RaceWire.MAX_DURATION_MS):
		_fail("Invalid race settings")
		return
	_duration_ms = duration_ms
	var entry := {"type": "queue", "name": username, "key": key, "duration_ms": duration_ms}
	_connect(url, entry, lead_ms)


func _connect(url: String, entry: Dictionary, lead_ms: int) -> void:
	if not valid_name(entry.name):
		_fail("Use 1-16 letters, digits, _ or - for your name")
		return
	if not RaceWire.integer(lead_ms, 0, 30000):
		_fail("Invalid race settings")
		return
	_url = url
	_lead_ms = lead_ms
	_entry = entry
	_socket = WebSocketPeer.new()
	_socket.inbound_buffer_size = RaceWire.MAX_PACKET * 32
	_socket.max_queued_packets = 64
	_state = State.CONNECTING
	_last_pong = Time.get_ticks_msec()
	if _socket.connect_to_url(url) != OK:
		_fail("Could not connect to race server")


func loaded(key: String, duration_ms: int) -> void:
	if _state != State.ROOM or _loaded:
		return
	if key != _offer.key or duration_ms != _duration_ms:
		_fail("Song or difficulty mismatch")
		return
	if _id != 0 and _share in [Share.REQUESTED, Share.TRANSFERRING]:
		return
	_loaded = true
	_send({"type": "loaded", "key": key, "duration_ms": duration_ms})


func request_file() -> void:
	if _state != State.ROOM or _id == 0 or _loaded or _share != Share.NONE or _offer.size == 0:
		return
	_share = Share.REQUESTED
	_send({"type": "request"})


func approve(id: int) -> void:
	if _state != State.ROOM or _id != 0 or _approving.has(id):
		return
	if _seats.has(id) and _seats[id].asking:
		_approving[id] = true
		if _share == Share.NONE:
			_share = Share.REQUESTED
		_send({"type": "approve", "id": id, "request_id": _seats[id].request_id})


func lock_room() -> void:
	if _state != State.ROOM or _id != 0 or _locking or _seats.size() < 2:
		return
	for seat: Dictionary in _seats.values():
		if not seat.loaded:
			return
	_locking = true
	_send({"type": "lock"})


func report(song_ms: int, distance_m: float, xy: Vector2) -> void:
	var now := Time.get_ticks_msec()
	if (
		_state != State.RACING
		or song_ms <= _last_song_ms
		or song_ms < SETTLE_MS
		or song_ms >= _duration_ms - FINISH_MARGIN_MS
		or now - _last_report < REPORT_INTERVAL_MS
	):
		return
	if not _valid_distance(distance_m, song_ms) or not xy.is_finite():
		_fail("Invalid race progress")
		return
	_last_song_ms = song_ms
	_last_report = now
	_last_mm = roundi(distance_m * 1000)
	var x := roundi(clampf(xy.x, -4.5, 4.5) * 1000)
	var y := roundi(clampf(xy.y, -2.0, 2.0) * 1000)
	_send({"type": "progress", "song_ms": song_ms, "mm": _last_mm, "x": x, "y": y})


func finish(distance_m: float) -> void:
	if _state == State.RACING:
		if not _valid_distance(distance_m, _duration_ms):
			_fail("Invalid finish distance")
			return
		_state = State.FINISHED
		_send({"type": "finish", "mm": roundi(distance_m * 1000)})


func _valid_distance(distance_m: float, song_ms: int) -> bool:
	return (
		is_finite(distance_m)
		and distance_m > 0
		and distance_m * 1000 <= RaceWire.MAX_SPEED_MPS * (song_ms + 1)
		and roundi(distance_m * 1000) > _last_mm
	)


func cancel() -> void:
	_state = State.IDLE
	if _socket != null:
		_socket.close()
		_socket = null
	if _file != null:
		_file.cancel()
		_file = null
	_share = Share.NONE
	_archive = PackedByteArray()
	_entry = {}
	_offer = {}
	_seats = {}
	_rows = {}
	_approving.clear()
	_id = -1
	_loaded = false
	_locking = false
	_pings.clear()


func _exit_tree() -> void:
	cancel()


func _fail(reason: String) -> void:
	cancel()
	failed.emit(reason)


func _process(_delta: float) -> void:
	var socket := _socket
	if socket == null:
		return
	socket.poll()
	var state := socket.get_ready_state()
	if _state == State.CONNECTING and state == WebSocketPeer.STATE_OPEN:
		_state = State.WAITING
		_last_ping = Time.get_ticks_msec()
		_last_pong = _last_ping
		_send(_entry)
	while _socket == socket and socket.get_available_packet_count() > 0:
		var packet := socket.get_packet()
		if not socket.was_string_packet():
			_fail("Invalid race packet")
			return
		_receive(RaceWire.decode(packet), Time.get_ticks_msec())
	if _socket != socket:
		return
	var now := Time.get_ticks_msec()
	if state == WebSocketPeer.STATE_CLOSED or state == WebSocketPeer.STATE_CLOSING:
		_fail("Race server disconnected")
	elif now - _last_pong >= _timeout():
		_fail("Race server timed out")
	elif _pings.is_empty() and state == WebSocketPeer.STATE_OPEN and now - _last_ping >= 1000:
		_ping(now)
	if _socket == socket and _file != null:
		_poll_file()


func _timeout() -> int:
	return LOBBY_TIMEOUT_MS if _state == State.ROOM else TIMEOUT_MS


func _send(message: Dictionary) -> void:
	message.v = 2
	if _socket.send_text(JSON.stringify(message)) != OK:
		_fail("Could not send to race server")


func _ping(now: int) -> void:
	_last_ping = now
	_pings.append(now)
	_send({"type": "ping", "client_ms": now})


func _receive(message: Variant, now: int) -> void:
	if not RaceWire.envelope(message):
		_fail("Invalid race protocol")
		return
	match message.type:
		"error" when RaceWire.plain(message.reason):
			_fail(message.reason)
		"waiting" when _state == State.WAITING and _entry.type == "queue":
			_state = State.QUEUED
			waiting.emit()
		"room" when _valid_room(message):
			_state = State.ROOM
			room.emit(message)
		"notice" when _state == State.ROOM and RaceWire.plain(message.reason):
			_locking = false
			notice.emit(message.reason)
		"ticket" when (
			_state == State.ROOM
			and _share == Share.REQUESTED
			and message.upload is bool
			and message.upload == (_id == 0)
			and RaceWire.sha(message.token)
		):
			_begin_file(message)
		"matched" when _valid_match(message):
			_begin_probes(message, now)
		"pong" when RaceWire.integer(message.client_ms) and RaceWire.integer(message.server_ms):
			_pong(int(message.client_ms), int(message.server_ms), now)
		"start" when _state == State.READY and RaceWire.integer(message.start_ms):
			_start(int(message.start_ms) - now - _offset_ms)
		"pack", "result" when _state in [State.RACING, State.FINISHED]:
			_standings(message)
		_:
			_fail("Unexpected race message")


func _valid_room(message: Dictionary) -> bool:
	if not (
		_state in [State.WAITING, State.ROOM]
		and _entry.type != "queue"
		and RaceWire.integer(message.host, 0, 0)
		and RaceWire.integer(message.id, 0, 15)
		and (message.id == 0) == (_entry.type == "create")
		and (_id == -1 or _id == message.id)
		and message.code is String
		and RaceWire.code_pattern.search(message.code)
		and message.code == _entry.get("code", message.code)
		and RaceWire.offer(message.offer)
		and (_offer.is_empty() or _offer == message.offer)
	):
		return false
	message.id = int(message.id)
	message.host = 0
	var seats := RaceWire.roster(message.seats, _seats, message.offer.size > 0)
	if not seats.has(0) or not seats.has(message.id):
		return false
	var mine: Dictionary = seats[message.id]
	if (
		mine.name != _entry.name
		or (mine.loaded and not _loaded)
		or (mine.asking and _share != Share.REQUESTED)
	):
		return false
	_id = message.id
	_entry.code = message.code
	_offer = message.offer.duplicate()
	_duration_ms = _offer.duration_ms
	_seats = seats.duplicate(true)
	for id: int in _approving.keys():
		if not _seats.has(id) or not _seats[id].asking:
			_approving.erase(id)
	return true


func _begin_file(ticket: Dictionary) -> void:
	_share = Share.TRANSFERRING
	_file = RaceTransfer.new()
	if _file.open(_url, ticket, _offer, _archive) != OK:
		_fail("Could not connect for song transfer")
		return
	_archive = PackedByteArray()
	transfer.emit(_file.upload, 0, _file.total)


func _poll_file() -> void:
	var file := _file
	var before := file.done
	if file.poll() != OK:
		_fail("Song transfer failed")
		return
	if file.done != before:
		transfer.emit(file.upload, file.done, file.total)
	if file == _file and file.complete:
		_file = null
		_share = Share.COMPLETE
		if not file.upload:
			received.emit(file.bytes)


func _valid_match(message: Dictionary) -> bool:
	if (
		_state not in [State.WAITING, State.QUEUED, State.ROOM]
		or not RaceWire.integer(message.id, 0, 15)
	):
		return false
	var seats := RaceWire.roster(message.seats, _seats, false)
	var id := int(message.id)
	if not seats.has(id) or seats[id].name != _entry.name:
		return false
	if _state == State.ROOM:
		if _id != id or (_id == 0 and not _locking) or seats.size() < 2 or seats != _seats:
			return false
		for seat: Dictionary in seats.values():
			if not seat.loaded:
				return false
	elif _entry.type != "queue" or seats.size() != 2:
		return false
	_id = id
	_seats = seats.duplicate(true)
	return true


func _begin_probes(message: Dictionary, now: int) -> void:
	_archive = PackedByteArray()
	if _file != null:
		_file.cancel()
		_file = null
	_state = State.PROBING
	_samples = 0
	_min_rtt = TIMEOUT_MS
	_last_pong = now
	_ping(now)
	if _state == State.PROBING:
		matched.emit(_id, message.seats)


func _pong(sent: int, server: int, now: int) -> void:
	var timeout := LOBBY_TIMEOUT_MS if _pings.size() > 1 and _entry.type != "queue" else _timeout()
	if _pings.is_empty() or _pings.pop_front() != sent or sent > now or now - sent >= timeout:
		_fail("Invalid or late race heartbeat")
		return
	_last_pong = now
	if _state != State.PROBING or not _pings.is_empty():
		return
	var rtt := now - sent
	if rtt < _min_rtt:
		_min_rtt = rtt
		_offset_ms = server - sent - roundi(rtt * 0.5)
	_samples += 1
	if _samples < 5:
		_ping(now)
	else:
		_state = State.READY
		_send({"type": "ready", "lead_ms": _lead_ms})


func _start(remaining_ms: int) -> void:
	if remaining_ms < _lead_ms or remaining_ms <= 0 or remaining_ms > 33000:
		_fail("Missed race start")
		return
	_state = State.RACING
	_last_song_ms = 0
	_last_mm = 0
	_last_report = -REPORT_INTERVAL_MS
	starting.emit(remaining_ms)


func _standings(message: Dictionary) -> void:
	var rows := RaceWire.standings(message.rows, _seats, _duration_ms, _rows)
	if rows.is_empty():
		_fail("Invalid race standings")
	elif message.type == "pack":
		_rows = rows.duplicate(true)
		pack.emit(message.rows)
	elif (
		(_state == State.FINISHED or message.outcome in ["forfeit_loss", "forfeit_win"])
		and RaceWire.result(message, rows, _id, _duration_ms)
	):
		cancel()
		result.emit(message.outcome, int(message.rank), message.rows)
	else:
		_fail("Invalid race result")
