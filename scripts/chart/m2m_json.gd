class_name M2mJson
extends RefCounted
## Godot accepts trailing commas and leading zeros, and silently keeps the last
## duplicate key. Check tokens before giving JSON.parse the object to assemble.

const MAX_BYTES := 64 * 1024 * 1024
const MAX_STRING_BYTES := 65_536
const MAX_DEPTH := 64
const MAX_INTEGER := 9_007_199_254_740_991

const TOKEN_PATTERN := (
	r"\G[\x20\t\r\n]*+(?:([\[\]{}])"
	+ r'|"((?:[^"\\\x00-\x1f]++|\\.)*+)"[\x20\t\r\n]*+(:)?'
	+ r"|(-?(?:0|[1-9][0-9]*+)(?:\.[0-9]++)?(?:[eE][+-]?[0-9]++)?(?![.0-9eE])|NaN|-?Infinity)"
	+ r"|true|false|null|:|,(?![\x20\t\r\n]*[\]}])|\z)"
)

static var _version := RegEx.create_from_string(r"^1\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\z")
static var _token := RegEx.create_from_string(TOKEN_PATTERN)


static func parse(bytes: PackedByteArray, stage: String, file: String) -> Variant:
	if not _valid_utf8(bytes):
		return ChartError.new(stage, "encoding", file + ": expected UTF-8 without BOM")
	var text := bytes.get_string_from_utf8()
	var error := _check_tokens(text, stage, file)
	if error:
		return error
	var json := JSON.new()
	if json.parse(text) != OK:
		return ChartError.new(stage, "encoding", file + ": " + json.get_error_message())
	var doc: Variant = json.data
	if (
		not doc is Dictionary
		or not doc.get("format") is String
		or doc.format != "m2m-beatmap"
		or not doc.get("document") is String
		or doc.document != stage
	):
		return ChartError.new(stage, "format", file + ": expected an m2m-beatmap " + stage)
	var version: Variant = doc.get("format_version")
	if not version is String or not _version.search(version):
		return ChartError.new(stage, "version", file + ": expected format_version 1.MINOR.PATCH")
	return doc


## get_string_from_utf8 logs an engine error and substitutes U+FFFD for malformed bytes.
## Check RFC 3629 byte ranges first so invalid input produces only a ChartError.
static func _valid_utf8(bytes: PackedByteArray) -> bool:
	if bytes.slice(0, 3) == PackedByteArray([0xef, 0xbb, 0xbf]):
		return false
	var pos := 0
	while pos < bytes.size():
		var lead := bytes[pos]
		pos += 1
		if lead > 0 and lead < 0x80:
			continue
		var tails := 1 if lead < 0xe0 else (2 if lead < 0xf0 else 3)
		if lead < 0xc2 or lead > 0xf4 or pos + tails > bytes.size():
			return false
		var second := bytes[pos]
		if (
			(lead == 0xe0 and second < 0xa0)
			or (lead == 0xed and second > 0x9f)
			or (lead == 0xf0 and second < 0x90)
			or (lead == 0xf4 and second > 0x8f)
		):
			return false
		for i in tails:
			if bytes[pos + i] < 0x80 or bytes[pos + i] > 0xbf:
				return false
		pos += tails
	return true


static func _check_tokens(text: String, stage: String, file: String) -> ChartError:
	var objects: Array[Dictionary] = []
	var pos := 0
	while pos < text.length():
		var token := _token.search(text, pos)
		if not token:
			return ChartError.new(stage, "encoding", "%s: invalid JSON at %d" % [file, pos])
		pos = token.get_end()
		if token.get_start(1) >= 0:
			if token.get_string(1) in ["[", "{"]:
				objects.append({})
				if objects.size() > MAX_DEPTH:
					return ChartError.new(stage, "limit", file + ": nesting exceeds 64 levels")
			elif not objects.is_empty():
				objects.pop_back()
		elif token.get_start(2) >= 0:
			var value := token.get_string(2)
			if "\\" in value:
				var escaped := JSON.new()
				if escaped.parse('"' + value + '"') != OK:
					return ChartError.new(stage, "encoding", file + ": invalid string escape")
				value = escaped.data
			if value.to_utf8_buffer().size() > MAX_STRING_BYTES:
				return ChartError.new(stage, "limit", file + ": string exceeds 65536 bytes")
			if token.get_start(3) >= 0 and not objects.is_empty():
				if objects[-1].has(value):
					return ChartError.new(stage, "encoding", file + ": duplicate key " + value)
				objects[-1][value] = true
		elif token.get_start(4) >= 0:
			var number := token.get_string(4)
			if not number.is_valid_float() or absf(number.to_float()) > MAX_INTEGER:
				return ChartError.new(
					stage, "number", file + ": invalid or unsafe number " + number
				)
	return null


static func is_number(value: Variant) -> bool:
	return value is float or value is int


static func is_integer(value: Variant) -> bool:
	return is_number(value) and value == floorf(value)


static func is_beat(value: Variant) -> bool:
	if not value is Array or value.size() != 3 or not value.all(is_integer):
		return false
	var n := int(value[1])
	var d := int(value[2])
	if n < 0 or n >= d:
		return false
	while n != 0:
		var remainder := d % n
		d = n
		n = remainder
	return d == 1
