extends TestCase

const HEADER := '{"format":"m2m-beatmap","format_version":"1.7.2","document":"map","ext":'


func test_json_checks_nested_keys_after_unescaping() -> void:
	var doc: Variant = _parse(r'{"a":{"a":[]},"text":"} \"key\": null"}')
	assert_true(doc is Dictionary, str(doc))
	_expect_error(_parse(r'{"nested":[{"key":0,"\u006bey":1}]}'), "encoding")


func test_strict_json_in_extensions() -> void:
	for value in ["[1,]", "[01]", "[1.]", '"line\nbreak"', r'"\ud800"']:
		_expect_error(_parse(value), "encoding")
	for value in ["NaN", "-Infinity", "1e400", "9007199254740992"]:
		_expect_error(_parse(value), "number")
	for value in ["-9007199254740991", "1e+2", r'"\ud834\udd1e"']:
		assert_true(_parse(value) is Dictionary, value)


func test_invalid_headers_return_typed_errors() -> void:
	for key in ["format", "document"]:
		var doc := {"format": "m2m-beatmap", "format_version": "1.2.0", "document": "map"}
		doc[key] = 1
		_expect_error(
			M2mJson.parse(JSON.stringify(doc).to_utf8_buffer(), "map", "map.json"), "format"
		)


func test_strict_utf8_even_in_unused_data() -> void:
	assert_true(_parse('"¢€🎵"') is Dictionary)
	for malformed in [
		[0],
		[0xc0, 0x80],
		[0xe0, 0x80, 0x80],
		[0xed, 0xa0, 0x80],
		[0xf4, 0x90, 0x80, 0x80],
		[0xf0, 0x90]
	]:
		var bytes := (HEADER + '"').to_utf8_buffer()
		bytes.append_array(PackedByteArray(malformed))
		bytes.append_array('"}'.to_utf8_buffer())
		_expect_error(M2mJson.parse(bytes, "map", "map.json"), "encoding")


func test_limits_include_member_names_and_the_root_object() -> void:
	var key := "é".repeat(32768)
	assert_true(_parse('{"%s":0}' % key) is Dictionary)
	_expect_error(_parse('{"%sa":0}' % key), "limit")
	assert_true(_parse("[".repeat(63) + "]".repeat(63)) is Dictionary)
	_expect_error(_parse("[".repeat(64) + "]".repeat(64)), "limit")


func test_files_stay_in_the_package() -> void:
	var dir := DirAccess.create_temp("orbeat-chart")
	var root := dir.get_current_dir()
	dir.make_dir("package")
	dir.make_dir("package/maps")
	var file := FileAccess.open(root.path_join("package/maps/map.json"), FileAccess.WRITE)
	file.store_string(HEADER + "null}")
	file.close()
	var files := M2mFiles.new(root.path_join("package"))
	for path in ["", "/root", "D:out", "maps/../out", "a\\b", "res://out"]:
		_expect_error(files.read_document("map", path), "path")
	assert_eq(dir.create_link("maps/map.json", root.path_join("package/inside")), OK)
	assert_eq(dir.create_link("..", root.path_join("package/outside")), OK)
	assert_true(files.read_document("map", "inside") is Dictionary)
	_expect_error(files.read_document("map", "outside/map.json"), "symlink")


func test_document_size_limit() -> void:
	var dir := DirAccess.create_temp("orbeat-chart")
	var file := FileAccess.open(dir.get_current_dir().path_join("map.json"), FileAccess.WRITE)
	assert_eq(file.resize(64 * 1024 * 1024 + 1), OK)
	file.close()
	_expect_error(M2mFiles.new(dir.get_current_dir()).read_document("map", "map.json"), "limit")


func _parse(value: String) -> Variant:
	return M2mJson.parse((HEADER + value + "}").to_utf8_buffer(), "map", "map.json")


func _expect_error(result: Variant, reason: String) -> void:
	if result is ChartError:
		assert_eq(result.stage, "map")
		assert_eq(result.reason, reason, result.detail)
	else:
		fail("expected map/%s, got %s" % [reason, result])
