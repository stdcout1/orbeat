class_name LibraryShare
extends RefCounted
## Private race packages use the manifest digest for identity, not the ZIP digest.

static var _sha := RegEx.create_from_string(r"^[0-9a-f]{64}\z")
static var _control := RegEx.create_from_string(r"[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]")


static func course_key(digest: String, map_id: String) -> String:
	return ("race2:" + digest + ":" + map_id).sha256_text()


static func sha256(bytes: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return hash.finish().hex_encode()


static func valid_offer(info: Dictionary) -> bool:
	return (
		info.size() == 7
		and info.get("title") is String
		and not info.title.strip_edges().is_empty()
		and info.title.length() <= 160
		and not _control.search(info.title)
		and info.get("map_id") is String
		and info.map_id in ["full.easy", "full.normal", "full.hard", "full.expert"]
		and info.get("digest") is String
		and _sha.search(info.digest)
		and info.get("key") is String
		and info.key == course_key(info.digest, info.map_id)
		and M2mJson.is_integer(info.get("duration_ms"))
		and info.duration_ms >= 1
		and info.duration_ms <= LibraryPackage.MAX_DURATION_MS
		and M2mJson.is_integer(info.get("size"))
		and info.size >= 0
		and info.size <= LibraryZip.MAX_ZIP
		and info.get("sha256") is String
		and (info.sha256 == "" if info.size == 0 else _sha.search(info.sha256) != null)
	)


static func matches(source: LibraryPackage, info: Dictionary) -> bool:
	return (
		source.digest == info.digest
		and info.map_id in source.map_ids
		and source.package.title == info.title
		and source.package.duration_ms == info.duration_ms
	)


static func _shareable_layout(folder: DirAccess, maps: DirAccess, count: int) -> bool:
	if not folder or not maps:
		return false
	folder.include_hidden = true
	maps.include_hidden = true
	return (
		folder.get_files() == PackedStringArray(["audio.wav", "manifest.json", "song.json"])
		and folder.get_directories() == PackedStringArray(["maps"])
		and maps.get_directories().is_empty()
		and maps.get_files().size() == count
	)


static func pack(dir: String, source: LibraryPackage) -> PackedByteArray:
	var folder := DirAccess.open(dir)
	var maps := DirAccess.open(dir.path_join("maps"))
	if not _shareable_layout(folder, maps, source.package.maps.size()):
		return PackedByteArray()
	var name := ".share-" + Crypto.new().generate_random_bytes(16).hex_encode() + ".zip"
	var path := dir.get_base_dir().path_join(name)
	var archive := ZIPPacker.new()
	if archive.open(path) != OK:
		return PackedByteArray()
	archive.compression_level = 6
	var ok := _write(archive, folder, "manifest.json", source.digest)
	for row in source.package.manifest.files:
		if not ok:
			break
		ok = _write(archive, folder, row.file, row.sha256)
	var bytes := PackedByteArray()
	if archive.close() == OK and ok and FileAccess.get_size(path) <= LibraryZip.MAX_ZIP:
		bytes = FileAccess.get_file_as_bytes(path)
	# ZIPPacker adds a maps/ entry. Recheck counts, sizes and ZIP32 layout as received.
	if DirAccess.remove_absolute(path) != OK or not LibraryZip.new()._index(bytes).is_empty():
		return PackedByteArray()
	return bytes


static func _write(archive: ZIPPacker, folder: DirAccess, name: String, digest: String) -> bool:
	if folder.is_link(name):
		return false
	var file := FileAccess.open(folder.get_current_dir().path_join(name), FileAccess.READ)
	var limit := LibraryZip.MAX_AUDIO if name == "audio.wav" else LibraryZip.MAX_JSON
	var size := file.get_length() if file else 0
	if size < 1 or size > limit:
		return false
	var bytes := file.get_buffer(size)
	if bytes.size() != size or sha256(bytes) != digest or archive.start_file(name) != OK:
		return false
	var ok := archive.write_file(bytes) == OK
	return archive.close_file() == OK and ok
