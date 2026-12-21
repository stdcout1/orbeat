class_name RaceTransfer
extends RefCounted
## One capability, one bounded group in flight, no disk writes.

const CHUNK := 32768
const GROUP := 8
const IDLE_MS := 30000

var upload: bool
var total: int
var done := 0
var complete := false
var bytes: PackedByteArray

var _socket := WebSocketPeer.new()
var _token: String
var _sha256: String
var _hash := HashingContext.new()
var _deadline: int
var _sent := 0


func open(url: String, ticket: Dictionary, offer: Dictionary, archive: PackedByteArray) -> Error:
	upload = ticket.upload
	_token = ticket.token
	_sha256 = offer.sha256
	total = offer.size
	bytes = archive
	_deadline = Time.get_ticks_msec() + IDLE_MS
	_socket.inbound_buffer_size = CHUNK * GROUP * 2
	_socket.outbound_buffer_size = CHUNK * GROUP * 2
	_socket.max_queued_packets = GROUP + 1
	if not upload:
		_hash.start(HashingContext.HASH_SHA256)
	return _socket.connect_to_url(url + "/file")


func cancel() -> void:
	_socket.close()
	bytes = PackedByteArray()
	_token = ""


func poll() -> Error:
	_socket.poll()
	var state := _socket.get_ready_state()
	if Time.get_ticks_msec() >= _deadline:
		return ERR_TIMEOUT
	if state == WebSocketPeer.STATE_CLOSED:
		complete = done == total and _socket.get_close_code() == 1000
		return OK if complete else ERR_CONNECTION_ERROR
	if state != WebSocketPeer.STATE_OPEN:
		return OK
	if not _token.is_empty():
		if _socket.get_available_packet_count() or _socket.send_text(_token) != OK:
			return ERR_CONNECTION_ERROR
		_token = ""
		if upload:
			return _send_group()
	return _read_packets()


func _read_packets() -> Error:
	while _socket.get_available_packet_count() > 0:
		var packet := _socket.get_packet()
		_deadline = Time.get_ticks_msec() + IDLE_MS
		if done == total or _socket.was_string_packet() != upload:
			return ERR_INVALID_DATA
		if upload:
			return _ack(packet)
		if not _receive_chunk(packet):
			return ERR_INVALID_DATA
	return OK


func _send_group() -> Error:
	var end := mini(total, done + CHUNK * GROUP)
	while _sent < end:
		var chunk := bytes.slice(_sent, mini(_sent + CHUNK, end))
		if chunk.is_empty() or _socket.send(chunk) != OK:
			return ERR_CONNECTION_ERROR
		_sent += chunk.size()
	return OK


func _ack(packet: PackedByteArray) -> Error:
	if packet != "ok".to_ascii_buffer() or _socket.get_available_packet_count() > 0:
		return ERR_INVALID_DATA
	done = _sent
	if done < total:
		return _send_group()
	_socket.close()
	return OK


func _receive_chunk(packet: PackedByteArray) -> bool:
	if packet.size() != mini(CHUNK, total - done) or _hash.update(packet) != OK:
		return false
	bytes.append_array(packet)
	done += packet.size()
	if done == total and _hash.finish().hex_encode() != _sha256:
		return false
	if done == total or done % (CHUNK * GROUP) == 0:
		return _socket.get_available_packet_count() == 0 and _socket.send_text("ok") == OK
	return true
