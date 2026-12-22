class_name LibraryRequest
extends PackageWindow

enum Phase { OPENING, WAITING, RECEIVING, SENDING, CONFIRMING, FINISHED }

const PAGE_BYTES := 32768
const CAP := 512
const PAGE_SIZE := 12

var reply: Dictionary
var offer: Dictionary
var _phase := Phase.OPENING
var _command: Dictionary


func browse(url: String, offset: int) -> Error:
	_command = {"type": "list", "offset": offset}
	return _open(url, {}, PackedByteArray())


func download(url: String, item: Dictionary) -> Error:
	_command = {"type": "get", "digest": item.digest}
	return _open(url, item, PackedByteArray())


func publish(url: String, item: Dictionary, archive: PackedByteArray) -> Error:
	_command = {"type": "put", "permission": true, "offer": item}
	return _open(url, item, archive)


func _open(url: String, item: Dictionary, archive: PackedByteArray) -> Error:
	offer = item
	_prepare(_command.type == "put", item, archive)
	if total == 0:
		_socket.inbound_buffer_size = PAGE_BYTES + CHUNK
	return _socket.connect_to_url(url + "/library")


func poll() -> Error:
	_socket.poll()
	if Time.get_ticks_msec() >= _deadline:
		return ERR_TIMEOUT
	var state := _socket.get_ready_state()
	if state == WebSocketPeer.STATE_CLOSED:
		return ERR_CONNECTION_ERROR
	if state != WebSocketPeer.STATE_OPEN:
		return OK
	if _phase == Phase.OPENING:
		if _socket.send_text(JSON.stringify(_command)) != OK:
			return ERR_CONNECTION_ERROR
		_phase = Phase.WAITING
	while _socket.get_available_packet_count() > 0:
		var packet := _socket.get_packet()
		_deadline = Time.get_ticks_msec() + IDLE_MS
		if not _packet(packet):
			return ERR_INVALID_DATA
	if _phase == Phase.FINISHED:
		complete = true
		_socket.close()
	return _fill_window() if _phase == Phase.SENDING else OK


func _packet(packet: PackedByteArray) -> bool:
	if _phase == Phase.RECEIVING or _phase == Phase.SENDING:
		if not _accept(packet):
			return false
		if done == total:
			_phase = Phase.CONFIRMING if upload else Phase.FINISHED
		return true
	if not _socket.was_string_packet() or _phase == Phase.FINISHED:
		return false
	var data: Variant = RaceWire.decode(packet, PAGE_BYTES)
	if not data is Dictionary or not _response(data):
		return false
	if _phase == Phase.FINISHED:
		reply = data
	return true


func _response(data: Dictionary) -> bool:
	var kind: Variant = data.get("type")
	if kind == "error" and data.size() == 2 and RaceWire.plain(data.get("reason")):
		_phase = Phase.FINISHED
		return data.reason.length() <= 160
	match _command.type:
		"list":
			if kind != "page" or not _page(data):
				return false
			_phase = Phase.FINISHED
		"get":
			if kind != "file" or not _item(data) or data.offer != offer:
				return false
			_phase = Phase.RECEIVING
			reply = data
		"put":
			return _publication(data, kind)
	return true


func _publication(data: Dictionary, kind: Variant) -> bool:
	if _phase == Phase.WAITING and kind == "send" and data.size() == 1:
		_phase = Phase.SENDING
		return true
	if not _item(data):
		return false
	if kind == "published" and _phase == Phase.CONFIRMING and data.offer == offer:
		_phase = Phase.FINISHED
	elif kind == "duplicate" and (_phase == Phase.CONFIRMING or data.offer.digest == offer.digest):
		_phase = Phase.FINISHED
	return _phase == Phase.FINISHED


func _item(data: Dictionary) -> bool:
	return data.size() == 2 and RaceWire.offer(data.get("offer")) and data.offer.size > 0


func _page(data: Dictionary) -> bool:
	if not (
		data.size() == 4
		and RaceWire.integer(data.get("offset"), _command.offset, _command.offset)
		and RaceWire.integer(data.get("total"), _command.offset, CAP)
		and data.get("items") is Array
		and data.items.size() == mini(PAGE_SIZE, int(data.total) - _command.offset)
	):
		return false
	var seen := {}
	for item: Variant in data.items:
		if not RaceWire.offer(item) or item.size <= 0 or seen.has(item.digest):
			return false
		seen[item.digest] = true
	return true
