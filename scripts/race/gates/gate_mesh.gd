extends RefCounted

const PETALS := 17
const ARC_STEPS := 10
const PETAL_INNER_RADIUS := Crossing.EYE_RADIUS / cos(PI / (PETALS * ARC_STEPS))
const GLASS_LENGTH := 34.0
const GLASS_STEPS := 18
const GLASS_CUTS := 12
const CONTACT_ROW := GLASS_STEPS
const OUTLET_ROW := CONTACT_ROW + 1

static var glass := _build_glass()
static var upper := _build_cliff(0.0)
static var lower := _build_cliff(3.7)
static var eye := _build_eye()


static func _build_glass() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_grid(surface, 3 * GLASS_CUTS, OUTLET_ROW, _tunnel)
	return surface.commit()


static func _tunnel(u: float, v: float) -> Vector3:
	var cut := roundi(u * 3 * GLASS_CUTS)
	var side := floori(cut / float(GLASS_CUTS)) % 3
	var across := (cut % GLASS_CUTS) / float(GLASS_CUTS)
	var a: Vector2 = Crossing.PRISM[side]
	var edge := a.lerp(Crossing.PRISM[(side + 1) % 3], across)
	var row := roundi(v * OUTLET_ROW)
	if row == OUTLET_ROW:
		return Vector3(edge.x * 1.45, edge.y * 1.45, -1.4)
	if row == CONTACT_ROW:
		return Vector3(edge.x, edge.y, 0.0)
	var approach := (CONTACT_ROW - row) / float(GLASS_STEPS)
	var z := GLASS_LENGTH * pow(approach, 1.6)
	var flare := 0.58 * sqrt(z) + 0.046 * z
	var flute := sin(PI * across) * (0.16 + 0.055 * cos(3.0 * TAU * across - 0.29 * z))
	var wall := edge * (1.0 + flare * (1.0 + flute))
	return Vector3(wall.x, wall.y, z)


static func _build_cliff(phase: float) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_grid(surface, 272, 64, _cliff.bind(phase))
	surface.generate_normals()
	return surface.commit()


static func _cliff(u: float, v: float, phase: float) -> Vector3:
	var across := u * 2.0 - 1.0
	var x := across * (15.0 + 23.0 * across * across)
	var swell := sin(0.48 * x + phase) + 0.38 * cos(1.24 * x - phase)
	var height := 20.0 + 4.6 * swell + 2.2 * sin(0.93 * x)
	var y := v * (1.6 + v * height)
	var spine := x + 0.26 * y * sin(0.36 * x + phase)
	var fold := sin(1.73 * spine + 0.42 * y) + 0.41 * sin(3.3 * spine - 1.7 * y)
	var shelf := 2.8 + 1.46 * swell + 1.04 * fold + 0.62 * sin(3.1 * y + swell)
	var ridge := smoothstep(2.0, 10.0, absf(x)) * (13.0 + 4.0 * swell + 2.7 * fold)
	var z := shelf * (1.0 - exp(-1.15 * y)) + ridge * smoothstep(0.4, 3.7, y)
	z *= 1.0 - smoothstep(3.7, 5.5, y)
	z -= 1.7 * y * smoothstep(2.0, 16.0, y)
	z -= 27.0 * smoothstep(13.0, 38.0, absf(x)) * smoothstep(0.0, 8.0, y)
	return Vector3(x, Crossing.SLIT_HALF_HEIGHT + y, z)


static func _build_eye() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for petal in PETALS:
		_grid(surface, ARC_STEPS, 24, _petal.bind(PETALS - 1 - petal), petal)
	surface.generate_normals()
	return surface.commit()


static func _petal(u: float, v: float, petal: int) -> Vector3:
	var curl := sin(petal * 3.58)
	var side := 2.0 * u - 1.0
	var width := 1.0 + 0.54 * sin(v * PI) - 0.99 * pow(v, 4)
	var reach := v * (6.5 + 1.62 * curl)
	var angle := TAU * (petal + 0.5 + 0.5 * side * width) / PETALS
	angle += 0.108 * reach + 0.08 * v * curl
	var radius := PETAL_INNER_RADIUS + reach
	var z := 0.87 * sin(1.4 * reach + 0.18 * curl) + 0.86 * side + 0.15 * curl
	z += (2.6 + 1.8 * curl) * v * v
	var xy := Vector2.from_angle(angle) * radius
	return Vector3(xy.x, xy.y, z * smoothstep(0.0, 1.1, reach))


static func _grid(
	surface: SurfaceTool, columns: int, rows: int, sample: Callable, patch := 0
) -> void:
	var start := patch * (columns + 1) * (rows + 1)
	for y in rows + 1:
		for x in columns + 1:
			var uv := Vector2(float(x) / columns, float(y) / rows)
			surface.set_uv(uv)
			surface.add_vertex(sample.call(uv.x, uv.y))
	var skirt_to_lip := range(rows, 0, -1)
	for y: int in skirt_to_lip:
		for x in range(1, columns + 1):
			var i := start + y * (columns + 1) + x
			var above := i - columns - 1
			var triangles := [above - 1, above, i, i, i - 1, above - 1]
			for index in triangles:
				surface.add_index(index)
