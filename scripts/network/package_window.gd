class_name PackageWindow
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
var _sha256: String
var _hash := HashingContext.new()
var _deadline: int
var _sent := 0


func _prepare(sending: bool, offer: Dictionary, archive: PackedByteArray) -> void:
	upload = sending
	_sha256 = offer.get("sha256", "")
	total = offer.get("size", 0)
	bytes = archive
	_deadline = Time.get_ticks_msec() + IDLE_MS
	_socket.max_queued_packets = WINDOW_GROUPS * GROUP + 2
	if upload:
		_socket.outbound_buffer_size = WINDOW_BYTES + CHUNK
	elif total > 0:
		_socket.inbound_buffer_size = WINDOW_BYTES + CHUNK
		_hash.start(HashingContext.HASH_SHA256)


func cancel() -> void:
	_socket.close()
	bytes = PackedByteArray()


func _accept(packet: PackedByteArray) -> bool:
	if done == total or _socket.was_string_packet() != upload:
		return false
	if not upload:
		return _receive_chunk(packet)
	if packet != "ok".to_ascii_buffer() or done >= _sent:
		return false
	done = mini(total, done + ACK_BYTES)
	return true


func _fill_window() -> Error:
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
