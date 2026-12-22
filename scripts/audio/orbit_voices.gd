class_name OrbitVoices
extends RefCounted
## A small PCM palette made once at race setup. No song audio or mixer effects.

const RATE := 16000
const WIND_RATE := 10000
const CROSSING_S := 0.330
const STRIKE_STEP := 6
const FUSION_STEPS := [1, 4, 7, 10]
const FUSION_SECONDS := 0.180
const CRASH_SECONDS := 0.285
const SKIM_SECONDS := 0.200
const TIME_SHEAR := 3
const PRISM_WAKE := 3
const VORTEX := 4
const MALLETS := {
	"kick": Vector4(0.5, 5.0, 1.70, 0.10),
	"bass": Vector4(0.5, 3.0, 0.23, 0.06),
	"tom": Vector4(0.75, 2.8, 0.72, 0.15),
	"snare": Vector4(1.0, 3.9, 0.32, 0.78),
	"hihat": Vector4(2.0, 4.4, 0.09, 1.10),
	"ride": Vector4(1.5, 5.4, 0.11, 0.48),
	"cymbal": Vector4(2.0, 3.6, 0.08, 0.72),
	"guitar": Vector4(1.0, 4.0, 0.10, 0.23),
	"vocals": Vector4(1.0, 2.0, 0.04, 0.06),
	"drums": Vector4(1.0, 3.0, 0.55, 0.40),
}
const PASSAGES := {
	"stone": Vector4(0.25, 0.42, 2.1, 0.65),
	"tide": Vector4(0.5, 0.57, 1.5, 0.34),
	"moons": Vector4(0.75, 0.24, 2.02, 0.48),
	"glass": Vector4(1.5, 0.17, 2.67, 0.52),
	"slit": Vector4(1.0, 0.68, 3.5, 1.12),
	"iris": Vector4(1.0, 0.31, 1.5, 0.32),
	"exit": Vector4(0.5, -0.50, 3.0, 0.42),
}

var strikes: Dictionary[String, AudioStreamWAV]
var fusions: Array[AudioStreamWAV] = []
var fall: AudioStreamWAV
var crash: AudioStreamWAV
var skim: AudioStreamWAV
var passes: Dictionary[String, Array]
var _noise := RandomNumberGenerator.new()


func _init(
	root: int, beat_s: float, seed_value: int, crash_style := TIME_SHEAR, skim_style := PRISM_WAKE
) -> void:
	_noise.seed = seed_value
	var root_hz := _hz(root)
	for piece: String in MALLETS:
		strikes[piece] = _strike(MALLETS[piece], beat_s)
	for mass in range(1, 4):
		for step in FUSION_STEPS:
			fusions.append(_fusion(_hz(step), mass))
	fall = _fall(root_hz, false, _noise_samples(0.165))
	var fracture := _noise_samples(CRASH_SECONDS)
	crash = (
		_fall(root_hz, true, fracture)
		if crash_style == 0
		else _impact(root_hz, crash_style, fracture)
	)
	for body: String in PASSAGES:
		passes[body] = _passage(root_hz, beat_s, PASSAGES[body])
	if skim_style in [PRISM_WAKE, VORTEX]:
		skim = _slipstream(root_hz, beat_s, skim_style)
	elif skim_style != 0:
		skim = _boost(root_hz, skim_style)


func _strike(mallet: Vector4, beat_s: float) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(2 * roundi(RATE * 0.115))
	var phase := 0.0
	var step := TAU * _hz(STRIKE_STEP) * mallet.x / RATE
	var partial := mallet.y
	var bend := mallet.z
	var breath := mallet.w
	var last := 0.0
	for i in data.size() >> 1:
		var t := i / float(RATE)
		var bite := exp(-t * 135.0)
		phase += step * (1.0 + bend * bite)
		var noise := _noise.randf_range(-1.0, 1.0)
		var contact := 0.46 * sin(phase * partial) + breath * (noise - last)
		last = noise
		var ring := sin(phase + bite * sin(phase * 2.0)) + 0.36 * sin(phase * 2.0)
		var envelope := minf(1.0, t * 1100.0) * (1.0 - smoothstep(0.085, 0.115, t))
		var value := ring * exp(-t * 14.0 / beat_s) + contact * exp(-t * 76.0)
		data.encode_s16(i * 2, int(4800.0 * envelope * tanh(value / 1.42)))
	return _wav(data, RATE, false)


func _fusion(hz: float, mass: int) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(4 * roundi(RATE * FUSION_SECONDS))
	for i in data.size() >> 2:
		var t := i / float(RATE)
		var phase := TAU * hz * t
		var glow := sin(phase) + 0.35 * sin(2.0 * phase)
		if mass >= 2:
			glow += 0.78 * sin(1.5 * phase)
		if mass == 3:
			glow += 0.96 * sin(0.5 * phase)
		var spread := 1.8 * pow(1.0 - t / FUSION_SECONDS, 2.0)
		var intake := smoothstep(0.060, 0.145, t)
		var gain := (0.85 * exp(-t * 17.0) + 0.39 * intake) * smoothstep(0.0, 0.004, t)
		gain *= 1650.0 * (1.0 - smoothstep(0.140, FUSION_SECONDS, t))
		data.encode_s16(i * 4, int(gain * (glow + 0.48 * sin(phase * 3.0 - spread))))
		data.encode_s16(i * 4 + 2, int(gain * (glow + 0.48 * sin(phase * 3.0 + spread))))
	return _wav(data, RATE, true)


func _noise_samples(seconds: float) -> PackedFloat64Array:
	var samples := PackedFloat64Array()
	samples.resize(roundi(RATE * seconds))
	for i in samples.size():
		samples[i] = _noise.randf_range(-1.0, 1.0)
	return samples


static func _fall(hz: float, collision: bool, noise: PackedFloat64Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(2 * noise.size())
	var rumble := 0.0
	var phase := 0.0
	for i in data.size() >> 1:
		var t := i / float(RATE)
		phase += TAU * hz / RATE * (0.20 + exp(-t * 21.0))
		rumble = lerpf(rumble, noise[i], 0.16)
		var grain := 2.8 * rumble if collision else rumble
		var value := (4000.0 if collision else 1900.0) * (sin(phase) + grain)
		var gain := smoothstep(0.0, 0.006, t) * exp(-t * (21.0 if collision else 33.0))
		data.encode_s16(2 * i, int(value * gain))
	return _wav(data, RATE, false)


static func _impact(hz: float, style: int, fracture: PackedFloat64Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(2 * roundi(RATE * CRASH_SECONDS))
	var chips := _porcelain() if style == 1 else PackedFloat32Array()
	var drop := 39.0 if style == 2 else 98.0 if style == TIME_SHEAR else 64.0
	var phase := 0.0
	var bend := 0.0
	var air := 0.0
	var low := 0.0
	for i in data.size() >> 1:
		var t := i / float(RATE)
		var noise := fracture[i]
		air = lerpf(air, noise, 0.64)
		low = lerpf(low, air, 0.14)
		phase += TAU / RATE * (0.25 * hz + 165.0 * exp(-drop * t) + 780.0 * exp(-580.0 * t))
		var thump := sin(phase) + 0.33 * sin(phase * 2.0) + 0.18 * sin(phase * 3.0)
		var value := 1.18 * thump * exp(-17.0 * t) + 1.22 * noise * exp(-125.0 * t)
		match style:
			1:
				value += chips[i] + (air - low) * 1.7 * exp(-36.0 * t)
			2:
				var vent := maxf(0.0, t - 0.058)
				var recoil := smoothstep(0.0, 0.003, vent) * exp(-22.0 * vent)
				bend += TAU / RATE * (0.48 * hz + 246.0 * exp(-23.0 * t) + 84.0 * recoil)
				var buckle := sin(bend + 2.3 * sin(bend * 1.43) + low)
				value += (0.65 * buckle + 2.1 * low) * (exp(-14.0 * t) + 0.72 * recoil)
				var dent := sin(bend * 5.6 + 1.1 * sin(bend * 2.6))
				value += (0.68 * (air - low) + 0.52 * sin(phase) + 0.36 * dent) * recoil
			TIME_SHEAR:
				var stop := 1.0 - smoothstep(0.183, 0.194, t)
				var pull := smoothstep(0.042, 0.183, t)
				bend += TAU / RATE * hz * (0.33 + 3.9 * exp(-16.0 * t))
				var drag := sin(bend + 1.3 * sin(bend * 0.51)) + 0.48 * sin(bend * 1.024)
				value += drag * (0.61 * exp(-24.0 * t) + 0.48 * pull)
				value += (air - low) * (0.45 + 0.32 * sin(bend * 0.18)) * pull
				value *= stop
		var gain := smoothstep(0.0, 0.0008, t) * (1.0 - smoothstep(0.22, CRASH_SECONDS, t))
		data.encode_s16(i * 2, int(8520.0 * gain * tanh(value)))
	return _wav(data, RATE, false)


static func _porcelain() -> PackedFloat32Array:
	var chips := PackedFloat32Array()
	chips.resize(roundi(RATE * CRASH_SECONDS))
	for chip: Vector3 in [
		Vector3(0.000, 1325, 0.56),
		Vector3(0.003, 2940, 0.38),
		Vector3(0.011, 2162, 0.29),
		Vector3(0.026, 875, 0.49),
		Vector3(0.027, 3540, 0.34),
		Vector3(0.046, 1687, 0.28),
		Vector3(0.069, 2439, 0.25),
		Vector3(0.102, 1390, 0.18),
		Vector3(0.145, 3050, 0.11),
	]:
		var start := roundi(chip.x * RATE)
		for i in range(start, chips.size()):
			var t := (i - start) / float(RATE)
			var p := TAU * chip.y * t
			var gain := chip.z * smoothstep(0.0, 0.0005, t) * exp(-48.0 * t)
			chips[i] += gain * (sin(p) + 0.41 * sin(1.71 * p))
	return chips


func _boost(hz: float, style: int) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(4 * roundi(RATE * SKIM_SECONDS))
	var phase := 0.0
	var breeze := 0.0
	var low := 0.0
	for i in data.size() >> 2:
		var t := i / float(RATE)
		var lift := smoothstep(0.0, 0.095, t)
		breeze = lerpf(breeze, _noise.randf_range(-1.0, 1.0), 0.27 + 0.40 * lift)
		low = lerpf(low, breeze, 0.13)
		var air := (breeze - low) * exp(-16.0 * t)
		var mid := 0.0
		var side := 0.0
		if style == 1:
			phase += TAU * hz / RATE * (0.75 + 1.25 * lift)
			var release := (1.0 - 0.26 * lift) * exp(-7.0 * t)
			mid = (sin(phase) + 0.27 * sin(2.0 * phase)) * release + 1.45 * air
			side = 0.36 * lift * sin(phase * 1.503) * release
		else:
			var second := maxf(0.0, t - 0.044)
			var hop := smoothstep(0.0, 0.003, second) * exp(-21.0 * second)
			phase = TAU * hz * t * 1.5
			var first := (sin(phase) + 0.32 * sin(phase * 3.0)) * exp(-42.0 * t)
			var ping := TAU * hz * second * 2.0
			var answer := (sin(ping) + 0.23 * sin(2.0 * ping)) * hop
			mid = first + answer + 0.64 * air
			side = 0.24 * (answer - first)
		var gain := smoothstep(0.0, 0.003, t) * (1.0 - smoothstep(0.110, SKIM_SECONDS, t))
		data.encode_s16(i * 4, int(8160.0 * gain * tanh(mid - side)))
		data.encode_s16(i * 4 + 2, int(8160.0 * gain * tanh(mid + side)))
	return _wav(data, RATE, true)


func _slipstream(hz: float, beat_s: float, style: int) -> AudioStreamWAV:
	var data := PackedByteArray()
	var wake := PackedFloat32Array()
	wake.resize(roundi(RATE * SKIM_SECONDS))
	data.resize(4 * wake.size())
	var vortex := style == VORTEX
	var delay_cycles := 0.5 if vortex else 1.0
	var feedback := -0.74 if vortex else 0.74
	var partial := 2.0 if vortex else 1.5
	var phase := 0.0
	var air := 0.0
	var low := 0.0
	for i in wake.size():
		var t := i / float(RATE)
		var turn := PI * t * 8.0 / beat_s
		var rise := smoothstep(0.0, PI, turn)
		var pitch := hz * (1.0 + sin(PI * rise) if vortex else 0.75 + 1.25 * rise)
		phase += TAU * pitch / RATE
		air = lerpf(air, _noise.randf_range(-1.0, 1.0), 0.46)
		low = lerpf(low, air, 0.14)
		var tap := i - RATE / pitch * delay_cycles
		var echo := 0.0
		if tap >= 0.0:
			var a := floori(tap)
			echo = lerpf(wake[a], wake[a + 1], tap - a)
		wake[i] = air - low + echo * feedback
		var twist := phase + 1.2 * sin(phase * partial + turn)
		var flash := 0.94 * exp(-27.0 * t)
		var trail := 1.48 * exp(-14.0 * t)
		var mid := flash * sin(twist) + trail * wake[i]
		var side := sin(turn) * (0.62 * flash * cos(twist) + 0.72 * trail * echo)
		var gain := smoothstep(0.0, 0.002, t) * (1.0 - smoothstep(0.11, SKIM_SECONDS, t))
		data.encode_s16(i * 4, int(8160.0 * gain * tanh(mid - side)))
		data.encode_s16(i * 4 + 2, int(8160.0 * gain * tanh(mid + side)))
	return _wav(data, RATE, true)


func _passage(hz: float, beat_s: float, body: Vector4) -> Array[AudioStreamWAV]:
	var left := PackedByteArray()
	var right := PackedByteArray()
	left.resize(4 * roundi(WIND_RATE * 0.730))
	right.resize(left.size())
	var phase := 0.0
	var air := 0.0
	var base_step := TAU * hz * body.x / WIND_RATE
	var sweep := body.y
	var overtone := body.z
	var wind_gain := body.w
	for i in left.size() >> 2:
		var t := i / float(WIND_RATE) - CROSSING_S
		var proximity := 1.0 - smoothstep(0.0, CROSSING_S if t < 0.0 else 0.40, absf(t))
		var motion := t / sqrt(t * t + 0.004)
		phase += base_step * (1.0 - sweep * motion)
		air = lerpf(air, _noise.randf_range(-1.0, 1.0), 0.12 + 0.42 * proximity)
		var wind := wind_gain * air + 0.55 * sin(phase + 0.5 * sin(phase * overtone))
		wind += 0.28 * sin(phase * overtone + sin(TAU * t / beat_s))
		var pressure := proximity * (0.55 + 0.45 * exp(-absf(t) * 22.0))
		var value := wind * pressure * 3900.0
		var near := int(value * (1.0 - 0.22 * motion))
		var far := int(value * (0.50 + 0.37 * motion))
		left.encode_s16(i * 4, near)
		left.encode_s16(i * 4 + 2, far)
		right.encode_s16(i * 4, far)
		right.encode_s16(i * 4 + 2, near)
	return [_wav(left, WIND_RATE, true), _wav(right, WIND_RATE, true)]


static func _hz(step: int) -> float:
	return 220.0 * pow(2.0, step / 12.0)


static func _wav(data: PackedByteArray, rate: int, stereo: bool) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = stereo
	stream.data = data
	return stream
