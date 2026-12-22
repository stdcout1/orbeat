class_name CommunityLibrary
extends Node

signal installed(course: SongLibrary.Course)

var shelf := CommunityShelf.new()
var _menu: LaunchMenu
var _songs: SongLibrary
var _server: Callable
var _pending: SongLibrary.Course
var _request: LibraryRequest


func _ready() -> void:
	add_child(shelf)
	shelf.page_requested.connect(_browse)
	shelf.download_requested.connect(_download)
	shelf.publish_requested.connect(_publish)
	shelf.back.connect(_return)
	set_process(false)


func connect_menu(menu: LaunchMenu, songs: SongLibrary, server: Callable) -> void:
	_menu = menu
	_songs = songs
	_server = server
	menu.community_requested.connect(_browse.bind(0))


func imported(course: SongLibrary.Course) -> void:
	_menu.hide()
	_pending = course
	shelf.show_permission(course.title)


func _browse(offset: int) -> void:
	_menu.hide()
	_request = LibraryRequest.new()
	_start(_request.browse(_server.call(), offset), "Loading maps…")


func _download(item: Dictionary) -> void:
	var local := _songs.locate(item)
	if local:
		_return(local)
		return
	_request = LibraryRequest.new()
	_start(_request.download(_server.call(), item), "Downloading…")


func _publish() -> void:
	if not _pending:
		return
	var course := _pending
	_pending = null
	var bytes := _songs.share(course)
	if bytes.is_empty():
		shelf.show_notice(_songs.last_error + "\nImport the ZIP again to retry.")
		return
	var offer := _songs.offer(course, bytes)
	if offer.is_empty():
		shelf.show_notice(_songs.last_error + "\nImport the ZIP again to retry.")
		return
	_request = LibraryRequest.new()
	_start(_request.publish(_server.call(), offer, bytes), "Uploading…")


func _start(result: Error, message: String) -> void:
	if result != OK:
		_failed()
		return
	shelf.show_busy(message)
	set_process(true)


func _process(_delta: float) -> void:
	var before := _request.done
	if _request.poll() != OK:
		_failed()
	elif _request.complete:
		var finished := _request
		_request = null
		set_process(false)
		_show_result(finished)
	elif _request.done != before:
		var action := "Uploading" if _request.upload else "Downloading"
		if _request.done == _request.total:
			shelf.show_busy("Upload sent. Waiting for the library to confirm…")
		else:
			shelf.show_busy("%s   %d%%" % [action, 100.0 * _request.done / _request.total])


func _show_result(request: LibraryRequest) -> void:
	var data := request.reply
	match data.type:
		"page":
			shelf.show_page(data.items, int(data.offset), int(data.total))
		"published":
			shelf.show_notice("Published. Anyone can now download this map and its audio.")
		"duplicate":
			shelf.show_notice(
				"Already in the library as “%s”. No new copy added." % data.offer.title
			)
		"file":
			var course := _songs.accept_shared(request.bytes, request.offer)
			if course:
				_return(course)
			else:
				shelf.show_notice(_songs.last_error)
		"error":
			shelf.show_notice(data.reason)


func _failed() -> void:
	var sent := _request.upload and _request.done == _request.total
	_cancel()
	shelf.show_notice(
		(
			"Publication not confirmed. Check the library before importing again to retry."
			if sent
			else "Could not reach the library or verify its response. Your local maps are safe."
		)
	)


func _cancel() -> void:
	if _request:
		_request.cancel()
		_request = null
	set_process(false)
	_pending = null


func _return(course: SongLibrary.Course = null) -> void:
	_cancel()
	shelf.hide()
	if course:
		installed.emit(course)
		_menu.show_setup()
	else:
		_menu.return_from_community()


func _exit_tree() -> void:
	_cancel()
