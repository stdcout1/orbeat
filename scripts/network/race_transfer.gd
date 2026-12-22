class_name RaceTransfer
extends PackageWindow

var _url: String
var _token: String
var _legacy_token: String


func open(url: String, ticket: Dictionary, offer: Dictionary, archive: PackedByteArray) -> Error:
	_prepare(ticket.upload, offer, archive)
	_token = ticket.token
	if not upload and total > ACK_BYTES:
		_legacy_token = _token
		_token = "window8:" + _token
	_url = url + "/file"
	return _socket.connect_to_url(_url)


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
	while _socket.get_available_packet_count() > 0:
		if not _accept(_socket.get_packet()):
			return ERR_INVALID_DATA
		_deadline = Time.get_ticks_msec() + IDLE_MS
	if upload and done == total:
		_socket.close()
	return _fill_window() if upload and done < total else OK


func _closed() -> Error:
	if _socket.get_close_code() != 1000:
		return ERR_CONNECTION_ERROR
	if done == 0 and _token.is_empty() and not _legacy_token.is_empty():
		_token = _legacy_token
		_legacy_token = ""
		return _socket.connect_to_url(_url)
	complete = done == total
	return OK if complete else ERR_CONNECTION_ERROR
