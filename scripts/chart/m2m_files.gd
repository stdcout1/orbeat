class_name M2mFiles
extends RefCounted
## The only point where a name in a manifest becomes a path to open.

var checksums: Dictionary[String, String] = {}
var _root: String


func _init(dir: String) -> void:
	var directory := DirAccess.open(dir)
	if directory:
		var path := directory.get_current_dir()
		if path.begins_with("res://") and not OS.has_feature("editor"):
			_root = path
		else:
			_root = _real_path(ProjectSettings.globalize_path(path))


static func is_relative(path: Variant) -> bool:
	return (
		path is String
		and not path.is_empty()
		and not path.is_absolute_path()
		and not (
			path.length() > 1
			and path[1] == ":"
			and path[0].to_lower() in "abcdefghijklmnopqrstuvwxyz"
		)
		and not "\\" in path
		and not ".." in path.split("/")
	)


func read_document(stage: String, file: String, sha256 := "") -> Variant:
	var path: Variant = _path(stage, file)
	if path is ChartError:
		return path
	var handle := FileAccess.open(path, FileAccess.READ)
	if not handle:
		return ChartError.new(stage, "path", file + ": cannot open file")
	var size := handle.get_length()
	if size > M2mJson.MAX_BYTES:
		return ChartError.new(stage, "limit", file + ": document exceeds 64 MiB")
	var bytes := handle.get_buffer(size)
	if bytes.size() != size:
		return ChartError.new(stage, "path", file + ": incomplete read")
	var expected: String = checksums.get(file, "") if sha256.is_empty() else sha256
	if not expected.is_empty():
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		if size > 0:
			hash.update(bytes)
		if hash.finish().hex_encode() != expected:
			return ChartError.new(stage, "checksum", file + ": SHA-256 mismatch")
	return M2mJson.parse(bytes, stage, file)


func verified_audio_path(file: String, sha256: String) -> Variant:
	var path: Variant = _path("audio", file)
	if path is ChartError:
		return path
	var expected: String = checksums.get(file, "") if sha256.is_empty() else sha256
	if not FileAccess.file_exists(path):
		return ChartError.new("audio", "path", file + ": missing audio")
	if not expected.is_empty() and FileAccess.get_sha256(path) != expected:
		return ChartError.new("audio", "checksum", file + ": SHA-256 mismatch")
	return path


func _path(stage: String, file: String) -> Variant:
	if _root.is_empty() or not is_relative(file):
		return ChartError.new(stage, "path", file + ": missing package or invalid relative path")
	var path := _root.path_join(file)
	if _root.begins_with("res://"):
		return path
	var real := _real_path(path)
	if not real.begins_with(_root.trim_suffix("/") + "/"):
		return ChartError.new(stage, "symlink", file + ": link leaves the package")
	return real


## Resolve each link before the next component, including .. inside a link target.
static func _real_path(path: String) -> String:
	var current := path.get_slice("/", 0) + "/"
	var directory := DirAccess.open(current)
	var pending := Array(path.trim_prefix(current).split("/", false))
	pending.reverse()
	var links := 0
	while not pending.is_empty():
		var segment: String = pending.pop_back()
		if segment == ".":
			continue
		if segment == "..":
			current = current.get_base_dir()
			continue
		var next := current.path_join(segment)
		if not directory.is_link(next):
			current = next
			continue
		var target := directory.read_link(next)
		links += 1
		if target.is_empty() or links > 40:
			return ""
		if target.is_absolute_path():
			current = target.get_slice("/", 0) + "/"
			target = target.trim_prefix(current)
		var parts := target.split("/", false)
		parts.reverse()
		pending.append_array(parts)
	return current
