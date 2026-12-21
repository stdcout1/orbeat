class_name LibraryZip
extends RefCounted
## ZIPReader allocates the advertised uncompressed size before returning any bytes.
## Check the exact ZIP32 directory it will read, on a private snapshot of the picker data.

const MIB := 1024 * 1024
const MAX_ZIP := 80 * MIB
const MAX_AUDIO := 64 * MIB
const MAX_JSON := 2 * MIB
const MAX_DOCUMENTS := 12 * MIB
const MAX_FILES := 96
const IGNORED := ["preview.html", "audio.wav.import"]

static var map_path := RegEx.create_from_string(
	r"^maps/(?!(?:con|prn|aux|nul|com[0-9]|lpt[0-9])\.)[a-z0-9][a-z0-9_.-]{0,79}\.json\z"
)

var _entries: Dictionary[String, int] = {}
var _prefix := ""


func extract(data: PackedByteArray, dir: String) -> String:
	var error := _index(data)
	if not error.is_empty():
		return error
	var snapshot := dir.path_join("archive.zip")
	var file := FileAccess.open(snapshot, FileAccess.WRITE)
	if not file or not file.store_buffer(data):
		return "Cannot save temporary ZIP. Check available storage."
	file.close()
	var reader := ZIPReader.new()
	if reader.open(snapshot) != OK:
		return "Cannot open ZIP."
	error = _unpack(reader, dir)
	reader.close()
	if DirAccess.remove_absolute(snapshot) != OK:
		return "Cannot remove temporary ZIP."
	return error


func _index(data: PackedByteArray) -> String:
	var end := data.size() - 22
	if end < 0 or data.size() > MAX_ZIP or data.decode_u32(end) != 0x06054b50:
		return "Expected a ZIP file without a comment (80 MiB maximum)."
	var count := data.decode_u16(end + 10)
	var start := data.decode_u32(end + 16)
	if (
		count < 1
		or count > MAX_FILES
		or count != data.decode_u16(end + 8)
		or data.decode_u32(end + 4) != 0
		or data.decode_u16(end + 20) != 0
		or start + data.decode_u32(end + 12) != end
		or _ambiguous_end(data, end)
	):
		return "Invalid or unsupported ZIP directory (single disk, ZIP32, up to 96 entries)."
	return _entries_at(data, start, count, end)


func _entries_at(data: PackedByteArray, start: int, count: int, end: int) -> String:
	var pos := start
	for i in count:
		if pos + 46 > end or data.decode_u32(pos) != 0x02014b50:
			return "Truncated ZIP directory."
		var length := data.decode_u16(pos + 28)
		var next := pos + 46 + length + data.decode_u16(pos + 30) + data.decode_u16(pos + 32)
		if length == 0 or length > 180 or next > end or not _valid_header(data, pos, start):
			return "Invalid ZIP entry, link, encryption or compression."
		var raw := data.slice(pos + 46, pos + 46 + length)
		var name := raw.get_string_from_ascii()
		if name.length() != length or _entries.has(name) or not M2mFiles.is_relative(name):
			return "Unsafe or duplicate ZIP path."
		_entries[name] = data.decode_u32(pos + 24)
		if name.get_file() == "manifest.json":
			_prefix = name.trim_suffix("manifest.json")
		pos = next
	if pos != end:
		return "Invalid ZIP directory length."
	if (
		not _prefix.is_empty()
		and not RegEx.create_from_string(r"^[A-Za-z0-9_-][A-Za-z0-9 _.-]{0,79}/\z").search(_prefix)
	):
		return "Use the package root or one enclosing folder."
	return _check_names()


# minizip searches the last 64 KiB for a ZIP64 locator before looking for the ZIP32 end.
static func _ambiguous_end(data: PackedByteArray, end: int) -> bool:
	var pos := data.find(0x50, maxi(0, data.size() - 65536))
	while pos >= 0 and pos + 4 <= data.size():
		var marker := data.decode_u32(pos)
		if marker == 0x07064b50 or (marker == 0x06054b50 and pos > end):
			return true
		pos = data.find(0x50, pos + 1)
	return false


static func _valid_header(data: PackedByteArray, pos: int, start: int) -> bool:
	var local := data.decode_u32(pos + 42)
	if local + 30 > start or data.decode_u32(local) != 0x04034b50:
		return false
	var flags := data.decode_u16(pos + 8)
	var length := data.decode_u16(pos + 28)
	var offset := local + 30 + length + data.decode_u16(local + 28)
	return (
		flags & ~0x080e == 0
		and data.decode_u16(pos + 10) in [0, 8]
		and data.decode_u32(pos + 8) == data.decode_u32(local + 6)
		and data.decode_u16(pos + 34) == 0
		and data.decode_u32(pos + 38) >> 28 in [0, 4, 8]
		and length == data.decode_u16(local + 26)
		and offset + data.decode_u32(pos + 20) <= start
		and data.slice(pos + 46, pos + 46 + length) == data.slice(local + 30, local + 30 + length)
		and (flags & 8 or data.slice(local + 14, local + 26) == data.slice(pos + 16, pos + 28))
	)


func _check_names() -> String:
	var total := 0
	for path in _entries:
		var size := _entries[path]
		var name := path.trim_prefix(_prefix)
		if not path.begins_with(_prefix):
			return "Found files outside the package."
		if name in ["", "maps/"] and size == 0:
			continue
		if name == "audio.wav":
			if size < 1 or size > MAX_AUDIO:
				return "Expected a nonempty WAV up to 64 MiB."
			continue
		if (
			name not in IGNORED
			and name not in ["manifest.json", "song.json"]
			and not map_path.search(name)
		):
			return "Unsupported ZIP entry: " + name.left(100)
		total += size
		if size < 1 or size > MAX_JSON or total > MAX_DOCUMENTS:
			return "File size limit: 64 MiB WAV, 2 MiB per document, 12 MiB documents total."
	for required in ["manifest.json", "song.json", "audio.wav"]:
		if not _entries.has(_prefix + required):
			return "Missing " + required
	return ""


func _unpack(reader: ZIPReader, dir: String) -> String:
	for path in _entries:
		var name := path.trim_prefix(_prefix)
		if name in ["", "maps/"] or name in IGNORED:
			continue
		var bytes := reader.read_file(path)
		if bytes.size() != _entries[path]:
			return "Corrupt ZIP entry: " + name
		var out := FileAccess.open(dir.path_join(name), FileAccess.WRITE)
		if not out or not out.store_buffer(bytes):
			return "Could not save " + name
	return ""
