class_name TestCase
extends RefCounted
## Minimal base class for headless unit tests.
## Methods starting with `test_` are run by tests/run_tests.gd.

var failures: PackedStringArray = []


func before_each() -> void:
	pass


func after_each() -> void:
	pass


func fail(message: String) -> void:
	failures.append(message)


func assert_true(value: bool, message := "expected true") -> void:
	if not value:
		fail(message)


func assert_false(value: bool, message := "expected false") -> void:
	if value:
		fail(message)


func assert_eq(actual: Variant, expected: Variant, message := "") -> void:
	if actual != expected:
		fail("%sexpected %s, got %s" % [_prefix(message), var_to_str(expected), var_to_str(actual)])


func assert_almost_eq(actual: float, expected: float, epsilon := 0.0001, message := "") -> void:
	if absf(actual - expected) > epsilon:
		fail("%sexpected %s ± %s, got %s" % [_prefix(message), expected, epsilon, actual])


func _prefix(message: String) -> String:
	return "" if message.is_empty() else message + ": "
