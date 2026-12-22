extends TestCase

const CODE := "23ABCD"
const DURATION := 5000


class RecordingLink:
	extends RaceLink
	var sent: Array[Dictionary] = []

	func _send(message: Dictionary) -> void:
		sent.append(message)


var _link: RecordingLink
var _failures: Array[String]
var _downloads: Array[PackedByteArray]
var _listener := TCPServer.new()
var _peer: WebSocketPeer


func before_each() -> void:
	_link = RecordingLink.new()
	_link.failed.connect(func(reason: String) -> void: _failures.append(reason))
	_link.received.connect(func(bytes: PackedByteArray) -> void: _downloads.append(bytes))


func after_each() -> void:
	_link.cancel()
	_link.free()
	if _peer:
		_peer.close()
	_listener.stop()


func _offer(bytes := PackedByteArray()) -> Dictionary:
	var digest := "a".repeat(64)
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty():
		hash.update(bytes)
	return {
		"title": "Test: 1.0",
		"map_id": "full.normal",
		"digest": digest,
		"key": ("race5:" + digest + ":full.normal").sha256_text(),
		"duration_ms": DURATION,
		"size": bytes.size(),
		"sha256": "" if bytes.is_empty() else hash.finish().hex_encode(),
	}


func _seats(count := 2, loaded := true) -> Array:
	var seats := []
	for id in count:
		seats.append({"id": id, "name": "A", "hue": 20 * id, "loaded": loaded, "asking": false})
	return seats


func _room(id: int, offer: Dictionary, seats: Array) -> Dictionary:
	return {"type": "room", "id": id, "code": CODE, "offer": offer, "host": 0, "seats": seats}


func _enter(mode: String) -> void:
	_link._state = RaceLink.State.WAITING
	_link._entry = {"type": mode, "name": "A"}
	_link._duration_ms = DURATION
	if mode == "join":
		_link._entry.code = CODE


func _receive(message: Dictionary, now := 100) -> void:
	message.v = 2
	_link._receive(RaceWire.decode(JSON.stringify(message).to_utf8_buffer()), now)


func test_public_match_uses_five_fresh_probes_and_lowest_round_trip() -> void:
	var events := []
	_link.waiting.connect(func() -> void: events.append("waiting"))
	_link.matched.connect(func(id: int, seats: Array) -> void: events.append([id, seats.size()]))
	_link.starting.connect(func(ms: int) -> void: events.append(ms))
	_link._lead_ms = 900
	_enter("queue")
	_receive({"type": "waiting"})
	_link._ping(90)
	_receive({"type": "matched", "id": 1, "seats": _seats()})
	_receive({"type": "pong", "client_ms": 90, "server_ms": 0})
	# Only the 10 ms round trip has a midpoint offset of 1000 ms.
	var now := 100
	for rtt: int in [20, 50, 10, 30, 80]:
		assert_eq(_link.sent.back(), {"type": "ping", "client_ms": now})
		var server := now + (1005 if rtt == 10 else 800)
		_receive({"type": "pong", "client_ms": now, "server_ms": server}, now + rtt)
		now += rtt
	assert_eq(_link.sent.size(), 7)
	assert_eq(_link.sent.back(), {"type": "ready", "lead_ms": 900})
	_receive({"type": "start", "start_ms": 5500}, 1500)
	assert_eq(events, ["waiting", [1, 2], 3000])
	assert_true(_failures.is_empty())


func test_stalled_countdown_cancels_instead_of_starting_late() -> void:
	_link._state = RaceLink.State.READY
	_link._lead_ms = 900
	_receive({"type": "start", "start_ms": 1399}, 500)
	assert_eq(_failures, ["Missed race start"])
	assert_eq(_link._state, RaceLink.State.IDLE)


func test_frame_reports_skip_lead_throttle_clamp_and_finish_once() -> void:
	_link._duration_ms = DURATION
	_link._start(2000)
	_link.report(-1000, 0.0, Vector2.ZERO)
	_link.report(0, 0.0, Vector2.ZERO)
	_link.report(400, 12.1234, Vector2(-1.234, 1.2))
	_link.report(401, 12.1534, Vector2.ZERO)
	_link._last_report -= 125
	_link.report(400, 12.1234, Vector2.ZERO)
	_link.report(600, 18.0, Vector2(9, -3))
	_link.report(5000, 150.0, Vector2.ZERO)
	_link.finish(150.0)
	_link.finish(150.0)
	_link.report(800, 24.0, Vector2.ZERO)
	assert_eq(
		_link.sent,
		[
			{"type": "progress", "song_ms": 400, "mm": 12123, "x": -1234, "y": 1200},
			{"type": "progress", "song_ms": 600, "mm": 18000, "x": 4500, "y": -2000},
			{"type": "finish", "mm": 150000},
		]
	)


func test_invalid_inputs_do_not_connect() -> void:
	var key := "a".repeat(64)
	for username: String in ["", "a".repeat(17), "bad name", "end\n", "π"]:
		_link.queue_public("", username, key, 500, 100)
	_link.join_private("", "A", "01ABCD", 100)
	_link.queue_public("", "A", key.to_upper(), 500, 100)
	_link.queue_public("", "A", key, 600001, 100)
	_link.open_private("", "A", _offer(), PackedByteArray([1]), 100)
	_link.open_private("", "A", _offer(PackedByteArray([2])), PackedByteArray([1]), 100)
	assert_eq(_failures.size(), 10)
	assert_true(_link._archive.is_empty())
	assert_eq(_link._state, RaceLink.State.IDLE)
	assert_true(_link._socket == null)


func test_malformed_and_out_of_order_messages_fail_closed() -> void:
	var cases := [
		null,
		{"v": 1, "type": "waiting"},
		{"v": 2, "type": "waiting", "code": CODE},
		{"v": 2, "type": "start", "start_ms": 5000},
		{"v": 2, "type": "pack", "rows": []},
		{"v": 2, "type": "matched", "id": 0, "seats": _seats(3)},
		{"v": 2, "type": "pong", "client_ms": 5.5, "server_ms": 400},
		{"v": 2, "type": "pong", "client_ms": 5, "server_ms": 400},
		{"v": 2, "type": "error", "reason": true},
	]
	for message: Variant in cases:
		_enter("queue")
		_link._receive(message, 100)
		assert_eq(_link._state, RaceLink.State.IDLE)
	assert_eq(_failures.size(), cases.size())
	for raw: String in [
		'{"v":2.0,"type":"waiting"}',
		'{"v":2e0,"type":"waiting"}',
		'{"v":2,"v":2,"type":"waiting"}',
		'{"v":2,"type":"waiting",}',
		" ".repeat(8192) + '{"v":2,"type":"waiting"}',
	]:
		assert_eq(RaceWire.decode(raw.to_utf8_buffer()), null)


func test_private_room_checks_offer_and_stable_roster() -> void:
	var previous := _offer()
	previous.key = ("race4:" + previous.digest + ":" + previous.map_id).sha256_text()
	_enter("join")
	_receive(_room(1, previous, _seats(2, false)))
	assert_eq(_link._state, RaceLink.State.IDLE)
	assert_eq(_failures.size(), 1)
	for change: Dictionary in [
		{"title": "A\nB"},
		{"title": "x".repeat(161)},
		{"title": 5},
		{"map_id": "full.other"},
		{"key": "b".repeat(64)},
		{"size": 83886081},
		{"size": 1},
		{"sha256": "b".repeat(64)},
		{"extra": true},
		{"duration_ms": false},
	]:
		var info := _offer()
		info.merge(change, true)
		assert_false(RaceWire.offer(info))
	for change: Dictionary in [
		{"name": "bad name"},
		{"hue": 0},
		{"id": 0},
		{"loaded": 1},
		{"asking": true},
		{"hue": 360},
		{"id": 16},
		{"name": "B"},
		{"hue": 45},
	]:
		_enter("create")
		var seats := _seats(2, false)
		_receive(_room(0, _offer(), seats))
		assert_eq(_link._state, RaceLink.State.ROOM)
		seats[1].merge(change, true)
		_receive(_room(0, _offer(), seats))
		assert_eq(_link._state, RaceLink.State.IDLE)
	_enter("join")
	_receive(_room(1, _offer(), _seats(2, false)))
	var changed := _offer()
	changed.title = "Other"
	_receive(_room(1, changed, _seats(2, false)))
	assert_eq(_link._state, RaceLink.State.IDLE)


func test_private_host_loads_once_and_retries_lock_after_notice() -> void:
	var events := []
	_link.room.connect(func(data: Dictionary) -> void: events.append(data.seats.size()))
	_link.notice.connect(func(reason: String) -> void: events.append(reason))
	_link.matched.connect(func(id: int, seats: Array) -> void: events.append([id, seats.size()]))
	_enter("create")
	var info := _offer()
	_receive(_room(0, info, _seats(1, false)))
	_link.loaded(info.key, DURATION)
	_link.loaded(info.key, DURATION)
	_link.lock_room()
	_receive(_room(0, info, _seats(2)))
	_link.lock_room()
	_link.lock_room()
	_receive({"type": "notice", "reason": "New guest"})
	_receive(_room(0, info, _seats(16)))
	_link.lock_room()
	_receive({"type": "matched", "id": 0, "seats": _seats(16)})
	assert_eq(events, [1, 2, "New guest", 16, [0, 16]])
	assert_eq(
		_link.sent,
		[
			{"type": "loaded", "key": info.key, "duration_ms": DURATION},
			{"type": "lock"},
			{"type": "lock"},
			{"type": "ping", "client_ms": 100},
		]
	)
	assert_true(_failures.is_empty())


func test_private_guest_needs_consent_and_cannot_lock_or_approve() -> void:
	_enter("join")
	_receive(_room(1, _offer(PackedByteArray([2])), _seats(2, false)))
	_link.lock_room()
	_link.approve(1)
	_receive({"type": "ticket", "upload": false, "token": "b".repeat(64)})
	assert_eq(_link.sent, [])
	assert_eq(_link._state, RaceLink.State.IDLE)
	_enter("join")
	_receive(_room(1, _offer(), _seats(2, false)))
	_link.request_file()
	_link.loaded("wrong", DURATION)
	assert_eq(_link.sent, [])
	assert_eq(_failures.size(), 2)


func _race() -> Array:
	var seats := _seats(4)
	_enter("join")
	seats[1].loaded = false
	_receive(_room(1, _offer(), seats))
	_link.loaded(_offer().key, DURATION)
	seats[1].loaded = true
	_receive(_room(1, _offer(), seats))
	_receive({"type": "matched", "id": 1, "seats": seats})
	_link._start(2000)
	var rows := []
	for id in 4:
		rows.append(
			{"id": id, "mm": 100000, "song_ms": DURATION, "x": -4500, "y": 2000, "dnf": false}
		)
	return rows


func test_pack_rows_and_tied_rank_skip_dnf() -> void:
	var events := []
	_link.pack.connect(func(rows: Array) -> void: events.append(rows[1].x is int))
	_link.result.connect(
		func(outcome: String, rank: int, rows: Array) -> void:
			events.append([outcome, rank, rows.size()])
	)
	var rows := _race()
	rows[3].dnf = true
	rows[3].mm = 130000
	_receive({"type": "pack", "rows": rows})
	_link.finish(100.0)
	_receive({"type": "result", "rows": rows, "outcome": "draw", "rank": 1})
	rows = _race()
	rows[1].mm = 90000
	rows[3].dnf = true
	_link.finish(90.0)
	_receive({"type": "result", "rows": rows, "outcome": "loss", "rank": 3})
	rows = _race()
	for row: Dictionary in rows:
		row.dnf = row.id != 1
	_receive({"type": "result", "rows": rows, "outcome": "forfeit_win", "rank": 1})
	assert_eq(events, [true, ["draw", 1, 4], ["loss", 3, 4], ["forfeit_win", 1, 4]])
	assert_true(_failures.is_empty())
	assert_eq(_link._state, RaceLink.State.IDLE)


func test_invalid_pack_and_result_fail_closed() -> void:
	for change: Dictionary in [
		{"song_ms": -1},
		{"song_ms": 5001},
		{"mm": 375076},
		{"mm": -1},
		{"dnf": 0},
		{"id": 1},
		{"id": 15},
		{"x": -4501},
		{"y": 2001},
		{"x": 0.5},
		{"name": "B"},
	]:
		var rows := _race()
		rows[0].merge(change, true)
		_receive({"type": "pack", "rows": rows})
		assert_eq(_link._state, RaceLink.State.IDLE)
	var stale := _race()
	_receive({"type": "pack", "rows": stale})
	stale[2].mm -= 1
	_receive({"type": "pack", "rows": stale})
	assert_eq(_link._state, RaceLink.State.IDLE)
	var tied := _race()
	_link.finish(100.0)
	_receive({"type": "result", "rows": tied, "outcome": "win", "rank": 1})
	assert_eq(_link._state, RaceLink.State.IDLE)


func _file_ticket(upload: bool, bytes: PackedByteArray) -> void:
	assert_eq(_listener.listen(0, "127.0.0.1"), OK)
	_link._url = "ws://127.0.0.1:%d/race" % _listener.get_local_port()
	var seats := _seats(2, false)
	if upload:
		_enter("create")
		_link._archive = bytes
		seats[1].asking = true
		seats[1].request_id = 46
		_receive(_room(0, _offer(bytes), seats))
		_link.approve(1)
		_link.approve(1)
		assert_eq(_link.sent, [{"type": "approve", "id": 1, "request_id": 46}])
	else:
		_enter("join")
		_receive(_room(1, _offer(bytes), seats))
		_link.request_file()
		_link.request_file()
		_link.loaded(_offer().key, DURATION)
		assert_eq(_link.sent, [{"type": "request"}])
	var token := "b".repeat(64)
	_receive({"type": "ticket", "upload": upload, "token": token})
	_pump(1)
	if not upload and bytes.size() > RaceTransfer.ACK_BYTES:
		token = "window8:" + token
	assert_eq(_peer.get_packet().get_string_from_utf8(), token)
	assert_true(_peer.was_string_packet())


func _pump(packets: int) -> void:
	var until := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < until:
		if _link._file:
			_link._poll_file()
		if _listener.is_connection_available():
			_peer = WebSocketPeer.new()
			_peer.inbound_buffer_size = RaceTransfer.WINDOW_BYTES + RaceTransfer.CHUNK
			_peer.max_queued_packets = RaceTransfer.WINDOW_GROUPS * RaceTransfer.GROUP + 2
			_peer.outbound_buffer_size = RaceTransfer.WINDOW_BYTES + RaceTransfer.CHUNK
			assert_eq(_peer.accept_stream(_listener.take_connection()), OK)
		if _peer:
			_peer.poll()
			if packets == 0 and not _link._file:
				return
			if packets > 0 and _peer.get_available_packet_count() >= packets:
				return
		OS.delay_msec(1)
	fail("Timed out waiting for file peer: %s" % str(_failures))


func test_upload_bounds_outstanding_groups_and_closes_only_after_final_ack() -> void:
	var bytes := "z".repeat(64 * 32768 + 1).to_ascii_buffer()
	_file_ticket(true, bytes)
	_pump(64)
	assert_eq(_peer.get_available_packet_count(), 64)
	for i in 64:
		assert_eq(_peer.get_packet().size(), 32768)
		assert_false(_peer.was_string_packet())
	assert_eq(_link._file.done, 0)
	_peer.send_text("ok")
	_pump(1)
	assert_eq(_peer.get_packet(), PackedByteArray([122]))
	assert_eq(_link._file.done, 262144)
	for i in 8:
		_peer.send_text("ok")
	_pump(0)
	assert_true(_failures.is_empty())
	assert_true(_downloads.is_empty())
	assert_eq(_link._share, RaceLink.Share.COMPLETE)
	assert_true(_link._archive.is_empty())


func test_legacy_download_retries_unspent_ticket_and_only_publishes_after_close() -> void:
	var chunk := "g".repeat(32768).to_ascii_buffer()
	var bytes := "g".repeat(8 * 32768 + 3).to_ascii_buffer()
	_file_ticket(false, bytes)
	_peer.close()
	_pump(1)
	assert_eq(_peer.get_packet().get_string_from_utf8(), "b".repeat(64))
	for i in 8:
		assert_eq(_peer.send(chunk), OK)
	_pump(1)
	assert_eq(_peer.get_packet().get_string_from_utf8(), "ok")
	assert_true(_peer.was_string_packet())
	_peer.send(chunk.slice(0, 3))
	_pump(1)
	assert_eq(_peer.get_packet().get_string_from_utf8(), "ok")
	assert_true(_downloads.is_empty())
	_peer.close()
	_pump(0)
	assert_true(_failures.is_empty())
	assert_eq(_downloads, [bytes])
	_link.request_file()
	_link.loaded(_offer().key, DURATION)
	assert_eq(_link.sent.size(), 2)
	assert_eq(_link.sent.back().type, "loaded")


func test_batched_download_acks_every_group_and_rejects_a_truncated_tail() -> void:
	var bytes := "g".repeat(64 * 32768 + 3).to_ascii_buffer()
	_file_ticket(false, bytes)
	for i in 64:
		assert_eq(_peer.send(bytes.slice(0, 32768)), OK)
	_pump(8)
	for i in 8:
		assert_eq(_peer.get_packet().get_string_from_utf8(), "ok")
	_peer.close()
	_pump(0)
	assert_true(_downloads.is_empty())
	assert_eq(_failures, ["Song transfer failed"])


func test_terminal_error_discards_open_file_connection() -> void:
	_file_ticket(false, PackedByteArray([1]))
	_receive({"type": "error", "reason": "Host left"})
	assert_eq(_failures, ["Host left"])
	assert_true(_downloads.is_empty())
	assert_eq(_link._file, null)


func test_upload_rejects_binary_ack() -> void:
	_file_ticket(true, PackedByteArray([3]))
	_pump(1)
	assert_eq(_peer.get_packet(), PackedByteArray([3]))
	_peer.send("ok".to_ascii_buffer())
	_pump(0)
	assert_eq(_failures, ["Song transfer failed"])


func test_download_rejects_early_short_chunk() -> void:
	_file_ticket(false, PackedByteArray([1, 2]))
	_peer.send(PackedByteArray([1]))
	_pump(0)
	assert_true(_downloads.is_empty())
	assert_eq(_failures, ["Song transfer failed"])


func test_download_tamper_does_not_publish() -> void:
	_file_ticket(false, PackedByteArray([1, 2]))
	_peer.send(PackedByteArray([1, 3]))
	_pump(0)
	assert_true(_downloads.is_empty())
	assert_eq(_failures, ["Song transfer failed"])
	assert_eq(_link._state, RaceLink.State.IDLE)


func test_cancel_from_transfer_signal_discards_bytes_and_both_sockets() -> void:
	_file_ticket(false, PackedByteArray([1, 2]))
	_link.transfer.connect(func(_upload: bool, _done: int, _total: int) -> void: _link.cancel())
	_peer.send(PackedByteArray([1, 2]))
	_pump(0)
	assert_true(_downloads.is_empty())
	assert_true(_failures.is_empty())
	assert_eq(_link._state, RaceLink.State.IDLE)
	assert_eq(_link._file, null)
