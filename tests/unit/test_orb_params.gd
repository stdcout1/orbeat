extends TestCase


func test_presets_have_distinct_looks() -> void:
	var left := load("res://scenes/orb/orb_a.tres") as OrbParams
	var right := load("res://scenes/orb/orb_b.tres") as OrbParams
	assert_true(left != null and right != null, "both presets should load as OrbParams")
	if left == null or right == null:
		return
	for property in [&"seed", &"breath_rate", &"wobble"]:
		assert_true(left.get(property) != right.get(property), "%s should differ" % property)


func test_editing_each_param_notifies_listeners() -> void:
	var params := OrbParams.new()
	var edits := {
		&"radius": 1.34,
		&"flow_speed": 1.2,
		&"tremble": 0.021,
		&"glow": 2.4,
		&"breath_rate": 0.44,
		&"wobble": 0.17,
		&"seed": 158,
		&"lean": 0.79,
		&"distortion": 0.42,
		&"blur": 0.21,
		&"ghost": 0.32,
		&"wisps": 0.89,
		&"hue_speed": 0.25,
	}
	var notifications: Array[Dictionary] = []
	var record := func() -> void:
		var snapshot := {}
		for property: StringName in edits:
			snapshot[property] = params.get(property)
		notifications.append(snapshot)
	params.changed.connect(record)
	for property: StringName in edits:
		notifications.clear()
		params.set(property, edits[property])
		assert_eq(notifications.size(), 1, "%s should emit changed once" % property)
		if not notifications.is_empty():
			assert_eq(
				notifications[0][property], edits[property], "%s should be set first" % property
			)
	params.changed.disconnect(record)
