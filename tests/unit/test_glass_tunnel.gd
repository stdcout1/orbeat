extends TestCase


func test_glass_flares_toward_the_pilot_from_the_authored_throat() -> void:
	var mesh := FlightGate.Banks.glass
	var length := mesh.get_aabb().end.z
	var duration_ms := length / FlightPath.DEPTH_PER_MS
	assert_true(duration_ms >= 1000.0 and duration_ms <= 1500.0)
	var shell := TriangleMesh.new()
	assert_true(shell.create_from_faces(mesh.get_faces()))
	for side in 3:
		var a: Vector2 = Crossing.PRISM[side]
		var b: Vector2 = Crossing.PRISM[(side + 1) % 3]
		for cut in 12:
			var edge := a.lerp(b, (cut + 0.5) / 12.0)
			var direction := Vector3(edge.x, edge.y, 0).normalized()
			var previous := edge.length()
			for step in 24:
				var center := Vector3.BACK * length * (step + 0.5) / 24.0
				var hit := shell.intersect_ray(center, direction)
				if hit.is_empty():
					fail("missing wall at %s toward %s" % [center, direction])
					break
				var radius := center.distance_to(hit.position)
				assert_true(radius > previous, "wall narrows before contact at %s" % hit.position)
				previous = radius
