class_name SongLibrary
extends Node
## Add to the scene before calling pick_import() from a button press.

signal reading_zip
signal imported(entry: Entry)
signal import_failed(reason: String)
signal import_canceled

const BUILTIN := LibraryPackage.BUILTIN


class Entry:
	var title: String
	var package_dir: String
	var map_ids: PackedStringArray

	func _init(dir: String, source: LibraryPackage) -> void:
		title = source.package.title
		package_dir = dir
		map_ids = source.map_ids


class Course:
	var title: String
	var package_dir: String
	var map_id: String
	var digest: String
	var key: String
	var chart: ChartMap
	var package: M2mPackage
	var stream: AudioStream


var reading := false
var last_error := "":
	set(value):
		last_error = value.strip_escapes().left(200)

var _root := "user://songs"
var _input: JavaScriptObject
var _on_file: JavaScriptObject
var _on_bytes: JavaScriptObject
var _on_error: JavaScriptObject


func list_songs() -> Array[Entry]:
	last_error = ""
	var directories := PackedStringArray([BUILTIN])
	var root := _open_library()
	if root:
		for folder in root.get_directories():
			if not folder.begins_with("."):
				directories.append(_root.path_join(folder))
	var entries: Array[Entry] = []
	for dir in directories:
		var source := _read(dir)
		if source:
			entries.append(Entry.new(dir, source))
	return entries


func load_course(package_dir: String, map_id: String, current: Course = null) -> Course:
	last_error = ""
	var source := _read(package_dir)
	if not source:
		return null
	if map_id.is_empty():
		last_error = "Choose a difficulty."
	elif (
		current
		and current.package_dir == package_dir
		and current.digest == source.digest
		and current.stream
	):
		last_error = source.validate_charts(map_id)
		source.stream = current.stream
	else:
		last_error = source.validate(map_id)
	if not last_error.is_empty():
		return null
	return _course(package_dir, map_id, source)


static func _course(package_dir: String, map_id: String, source: LibraryPackage) -> Course:
	var course := Course.new()
	course.title = source.package.title
	course.package_dir = package_dir
	course.map_id = map_id
	course.digest = source.digest
	course.key = LibraryShare.course_key(source.digest, map_id)
	course.chart = source.chart
	course.package = source.package
	course.stream = source.stream
	return course


func offer(course: Course, archive: PackedByteArray) -> Dictionary:
	last_error = "Choose a valid song to host."
	if (
		not course
		or not course.package
		or not course.chart
		or course.chart.id != course.map_id
		or course.package.title != course.title
		or archive.size() > LibraryZip.MAX_ZIP
	):
		return {}
	if course.package_dir == BUILTIN and not archive.is_empty():
		last_error = "The built-in song cannot be shared."
		return {}
	var info := {
		"title": course.title,
		"map_id": course.map_id,
		"digest": course.digest,
		"key": course.key,
		"duration_ms": course.package.duration_ms,
		"size": archive.size(),
		"sha256": "" if archive.is_empty() else LibraryShare.sha256(archive),
	}
	if not LibraryShare.valid_offer(info):
		return {}
	last_error = ""
	return info


func share(course: Course) -> PackedByteArray:
	var info := offer(course, PackedByteArray())
	if info.is_empty():
		return PackedByteArray()
	if course.package_dir == BUILTIN:
		last_error = "The built-in song cannot be shared."
		return PackedByteArray()
	var source := _read(course.package_dir)
	if not source:
		return PackedByteArray()
	if not LibraryShare.matches(source, info):
		last_error = "The saved song changed. Choose it again."
		return PackedByteArray()
	last_error = source.validate()
	if not last_error.is_empty():
		return PackedByteArray()
	source.stream = null
	var bytes := LibraryShare.pack(course.package_dir, source)
	if bytes.is_empty():
		last_error = "Cannot pack this song. Check its files and available storage."
	return bytes


func locate(info: Dictionary) -> Course:
	if not LibraryShare.valid_offer(info):
		last_error = "Invalid song offer."
		return null
	var dir := _root.path_join(info.digest)
	var manifest := BUILTIN.path_join("manifest.json")
	if FileAccess.file_exists(manifest) and FileAccess.get_sha256(manifest) == info.digest:
		dir = BUILTIN
	var source := _read(dir)
	if not source or not LibraryShare.matches(source, info):
		last_error = "This song is not in your library."
		return null
	last_error = source.validate(info.map_id, true)
	if not last_error.is_empty():
		return null
	return _course(dir, info.map_id, source)


func accept_shared(bytes: PackedByteArray, info: Dictionary) -> Course:
	if (
		not LibraryShare.valid_offer(info)
		or bytes.is_empty()
		or bytes.size() != info.size
		or LibraryShare.sha256(bytes) != info.sha256
	):
		last_error = "The download does not match the offered song."
		return null
	var entry := _import_bytes(bytes, info)
	return load_course(entry.package_dir, info.map_id) if entry else null


func _open_library() -> DirAccess:
	if DirAccess.open("user://").is_link(_root.get_file()):
		return null
	return DirAccess.open(_root)


func _read(dir: String) -> LibraryPackage:
	if dir != BUILTIN:
		var root := _open_library()
		var folder := dir.get_file()
		if (
			not root
			or folder.length() != 64
			or not folder.is_valid_hex_number(false)
			or dir != _root.path_join(folder)
			or root.is_link(folder)
			or not root.dir_exists(folder)
		):
			last_error = "Unknown song directory."
			return null
	var source := LibraryPackage.new()
	var error := source.read(dir)
	if not error.is_empty() or (dir != BUILTIN and source.digest != dir.get_file()):
		last_error = error if not error.is_empty() else "The saved manifest changed."
		return null
	return source


func import_zip(path: String) -> Entry:
	var file := FileAccess.open(path, FileAccess.READ)
	var size := file.get_length() if file else 0
	if size <= 0 or size > LibraryZip.MAX_ZIP:
		last_error = "Cannot read ZIP (80 MiB maximum)."
		return null
	return _import_bytes(file.get_buffer(size))


func _import_bytes(bytes: PackedByteArray, info := {}) -> Entry:
	var dir := _root.path_join(".pending-" + Crypto.new().generate_random_bytes(16).hex_encode())
	if (
		DirAccess.make_dir_recursive_absolute(_root) != OK
		or not _open_library()
		or DirAccess.make_dir_absolute(dir) != OK
	):
		last_error = "Cannot create song folder. Check available storage."
		return null
	if DirAccess.make_dir_absolute(dir.path_join("maps")) != OK:
		DirAccess.remove_absolute(dir)
		last_error = "Cannot create maps folder. Check available storage."
		return null
	var source := LibraryPackage.new()
	last_error = LibraryZip.new().extract(bytes, dir)
	if last_error.is_empty():
		last_error = source.read(dir)
	if last_error.is_empty() and not info.is_empty() and not LibraryShare.matches(source, info):
		last_error = "The package does not match the offered song."
	if last_error.is_empty():
		last_error = source.validate()
	if last_error.is_empty():
		var target := _root.path_join(source.digest)
		var root := _open_library()
		if not root or root.is_link(source.digest) or root.file_exists(source.digest):
			last_error = "Invalid song directory."
		elif not DirAccess.dir_exists_absolute(target):
			if DirAccess.rename_absolute(dir, target) == OK:
				return Entry.new(target, source)
			last_error = "Cannot save song. Check available storage."
		else:
			_discard(dir)
			var existing := _read(target)
			if existing:
				last_error = existing.validate()
			return Entry.new(target, existing) if last_error.is_empty() else null
	_discard(dir)
	return null


static func _discard(dir: String) -> void:
	for folder in [dir.path_join("maps"), dir]:
		for file in DirAccess.get_files_at(folder):
			DirAccess.remove_absolute(folder.path_join(file))
		DirAccess.remove_absolute(folder)


func pick_import() -> void:
	last_error = ""
	if OS.has_feature("web"):
		_pick_web()
		return
	var dialog := FileDialog.new()
	dialog.title = "Import m2m ZIP"
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.add_filter("*.zip", "m2m song package")
	add_child(dialog)
	dialog.file_selected.connect(func(path: String) -> void: _finish(import_zip(path)))
	dialog.canceled.connect(import_canceled.emit)
	dialog.visibility_changed.connect(
		func() -> void:
			if not dialog.visible:
				dialog.queue_free()
	)
	dialog.popup_centered_ratio(0.75)


func _pick_web() -> void:
	var document := JavaScriptBridge.get_interface("document")
	if not document:
		last_error = "The browser file picker is unavailable."
		_finish(null)
		return
	_input = document.createElement("input")
	_input.type = "file"
	_input.accept = ".zip"
	_on_file = JavaScriptBridge.create_callback(_web_file)
	_on_bytes = JavaScriptBridge.create_callback(_web_bytes)
	_on_error = JavaScriptBridge.create_callback(_web_error)
	_input.onchange = _on_file
	_input.oncancel = _on_file
	_input.click()


func _web_file(_args: Array) -> void:
	var file: JavaScriptObject = _input.files.item(0)
	if not file:
		import_canceled.emit()
	elif file.size > LibraryZip.MAX_ZIP:
		last_error = "ZIP is larger than 80 MiB."
		_finish(null)
	else:
		reading = true
		reading_zip.emit()
		file.arrayBuffer().then(_on_bytes, _on_error)


func _web_bytes(args: Array) -> void:
	var bytes := JavaScriptBridge.js_buffer_to_packed_byte_array(args[0])
	_finish(_import_bytes(bytes))


func _web_error(_args: Array) -> void:
	last_error = "The browser could not read the ZIP."
	_finish(null)


func _finish(entry: Entry) -> void:
	reading = false
	if entry:
		imported.emit(entry)
	else:
		import_failed.emit(last_error)
