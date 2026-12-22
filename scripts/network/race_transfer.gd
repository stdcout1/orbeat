class_name RaceTransfer
extends RefCounted

const CHUNK := 32768
const GROUP := 8
const ACK_BYTES := CHUNK * GROUP
const WINDOW_GROUPS := 8
const WINDOW_BYTES := ACK_BYTES * WINDOW_GROUPS
const IDLE_MS := 30000

var upload: bool
var total: int
var done := 0
var complete := false
var bytes: PackedByteArray

var _socket := WebSocketPeer.new()
var _url: String
var _token: String
var _legacy_token: String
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
	_socket.max_queued_packets = WINDOW_GROUPS * GROUP + 2
	if upload:
		_socket.outbound_buffer_size = WINDOW_BYTES + CHUNK
	else:
		_socket.inbound_buffer_size = WINDOW_BYTES + CHUNK
		_hash.start(HashingContext.HASH_SHA256)
		if total > ACK_BYTES:
			_legacy_token = _token
			_token = "window8:" + _token
	_url = url + "/file"
	return _socket.connect_to_url(_url)


func cancel() -> void:
	_socket.close()
	bytes = PackedByteArray()
	_token = ""
	_legacy_token = ""


func poll() -> Error:
	_socket.poll()
	var state := _socket.get_ready_state()
	if Time.get_ticks_msec() >= _deadline:
		return ERR_TIMEOUT
	if state == WebSocketPeer.STATE_CLOSED:
		return _closed()
	if state != WebSocketPeer.STATE_OPEN:
		return OK
	if not _token.is_empty():
		if _socket.get_available_packet_count() or _socket.send_text(_token) != OK:
			return ERR_CONNECTION_ERROR
		_token = ""
	var error := _read_packets()
	if error != OK or not upload:
		return error
	return _fill_window()


func _closed() -> Error:
	if _socket.get_close_code() != 1000:
		return ERR_CONNECTION_ERROR
	if done == 0 and _token.is_empty() and not _legacy_token.is_empty():
		_token = _legacy_token
		_legacy_token = ""
		return _socket.connect_to_url(_url)
	complete = done == total
	return OK if complete else ERR_CONNECTION_ERROR


func _read_packets() -> Error:
	while _socket.get_available_packet_count() > 0:
		var packet := _socket.get_packet()
		_deadline = Time.get_ticks_msec() + IDLE_MS
		if done == total or _socket.was_string_packet() != upload:
			return ERR_INVALID_DATA
		if upload:
			if packet != "ok".to_ascii_buffer() or done >= _sent:
				return ERR_INVALID_DATA
			done = mini(total, done + ACK_BYTES)
		elif not _receive_chunk(packet):
			return ERR_INVALID_DATA
	return OK


func _fill_window() -> Error:
	if done == total:
		_socket.close()
		return OK
	var end := mini(total, done + WINDOW_BYTES)
	while _sent < end:
		var chunk := bytes.slice(_sent, mini(_sent + CHUNK, end))
		if chunk.is_empty() or _socket.send(chunk) != OK:
			return ERR_CONNECTION_ERROR
		_sent += chunk.size()
	return OK


func _receive_chunk(packet: PackedByteArray) -> bool:
	if packet.size() != mini(CHUNK, total - done) or _hash.update(packet) != OK:
		return false
	_legacy_token = ""
	bytes.append_array(packet)
	done += packet.size()
	if (
		done == total
		and (_hash.finish().hex_encode() != _sha256 or _socket.get_available_packet_count())
	):
		return false
	if done == total or done % ACK_BYTES == 0:
		return _socket.send_text("ok") == OK
	return true
