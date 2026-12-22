class_name ValueNoise
extends RefCounted

const EDGE := 64
const SEED := 728503

static var _grid: ImageTexture3D


static func grid() -> ImageTexture3D:
	if _grid == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = SEED
		var layers: Array[Image] = []
		var layer := PackedByteArray()
		layer.resize(EDGE * EDGE)
		for z in EDGE:
			for offset in range(0, layer.size(), 4):
				layer.encode_u32(offset, rng.randi())
			layers.append(Image.create_from_data(EDGE, EDGE, false, Image.FORMAT_R8, layer))
		_grid = ImageTexture3D.new()
		_grid.create(Image.FORMAT_R8, EDGE, EDGE, EDGE, false, layers)
	return _grid
