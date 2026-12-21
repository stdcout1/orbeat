extends SceneTree
## Headless test runner.
##   godot --headless --path . -s res://tests/run_tests.gd
## Runs every `test_*` method in res://tests/unit/test_*.gd.
## Exits non-zero if any test fails.

const TEST_DIR := "res://tests/unit"


class TestErrors:
	extends Logger

	var count := 0

	func _log_error(
		_function: String,
		_file: String,
		_line: int,
		_code: String,
		_rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type != ERROR_TYPE_WARNING:
			count += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var passed := 0
	var failed := 0
	var errors := TestErrors.new()
	OS.add_logger(errors)

	for file in _test_files():
		var script: GDScript = load(TEST_DIR.path_join(file))
		if script == null:
			printerr("FAIL %s: could not load script" % file)
			failed += 1
			continue
		for method in script.get_script_method_list():
			var name: String = method["name"]
			if not name.begins_with("test_"):
				continue
			var before := errors.count
			var test: TestCase = script.new()
			test.before_each()
			await test.call(name)
			test.after_each()
			if errors.count > before:
				test.fail("Godot reported an error during the test")
			if test.failures.is_empty():
				passed += 1
				print("  ok   %s::%s" % [file, name])
			else:
				failed += 1
				for failure in test.failures:
					printerr("  FAIL %s::%s: %s" % [file, name, failure])

	OS.remove_logger(errors)
	print("\n%d passed, %d failed, %d engine errors" % [passed, failed, errors.count])
	quit(1 if failed > 0 or passed == 0 or errors.count > 0 else 0)


func _test_files() -> PackedStringArray:
	var files: PackedStringArray = []
	for file in DirAccess.get_files_at(TEST_DIR):
		if file.begins_with("test_") and file.ends_with(".gd"):
			files.append(file)
	files.sort()
	return files
