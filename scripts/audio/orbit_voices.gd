class_name OrbitVoices
extends RefCounted
## A small PCM palette made once at race setup. No song audio or mixer effects.

const RATE := 16000
const WIND_RATE := 10000
const CROSSING_S := 0.330
const STRIKE_STEP := 6
const FUSION_STEPS := [1, 4, 7, 10]
const FUSION_SECONDS := 0.180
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
var passes: Dictionary[String, Array]
var _noise := RandomNumberGenerator.new()


func _init(root: int, beat_s: float, seed_value: int) -> void:
	_noise.seed = seed_value
	var root_hz := _hz(root)
	for piece: String in MALLETS:
		strikes[piece] = _strike(MALLETS[piece], beat_s)
	for mass in range(1, 4):
		for step in FUSION_STEPS:
			fusions.append(_fusion(_hz(step), mass))
	fall = _fall(root_hz, false)
	crash = _fall(root_hz, true)
	for body: String in PASSAGES:
		passes[body] = _passage(root_hz, beat_s, PASSAGES[body])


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


func _fall(hz: float, collision: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(2 * roundi(RATE * (0.285 if collision else 0.165)))
	var rumble := 0.0
	var phase := 0.0
	for i in data.size() >> 1:
		var t := i / float(RATE)
		phase += TAU * hz / RATE * (0.20 + exp(-t * 21.0))
		rumble = lerpf(rumble, _noise.randf_range(-1.0, 1.0), 0.16)
		var grain := 2.8 * rumble if collision else rumble
		var value := (4000.0 if collision else 1900.0) * (sin(phase) + grain)
		var gain := smoothstep(0.0, 0.006, t) * exp(-t * (21.0 if collision else 33.0))
		data.encode_s16(2 * i, int(value * gain))
	return _wav(data, RATE, false)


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
