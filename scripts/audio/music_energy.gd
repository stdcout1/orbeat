class_name MusicEnergy
extends Node
## Bands and the combined envelope run from 0 to 1. Targets keep a 0.3 glow in silence.

const BUS_NAME := &"OrbeatMusic"
const BAND_PEAKS := Vector3(0.22, 0.15, 0.05)
const ATTACK_S := 0.025
const RELEASE_S := 0.18
const PULSE_S := 0.085

var targets: Array[Node] = []
var low := 0.0
var mid := 0.0
var high := 0.0
var energy := 0.0

var _spectrum: AudioEffectSpectrumAnalyzerInstance
var _pulse := 0.0


func _ready() -> void:
	process_priority = -1
	var bus := AudioServer.get_bus_index(BUS_NAME)
	if bus == -1:
		bus = AudioServer.bus_count
		AudioServer.add_bus()
		AudioServer.set_bus_name(bus, BUS_NAME)
	var count := AudioServer.get_bus_effect_count(bus)
	var slot := count
	for index in count:
		if AudioServer.get_bus_effect(bus, index) is AudioEffectSpectrumAnalyzer:
			slot = index
			break
	if slot == count:
		var analyzer := AudioEffectSpectrumAnalyzer.new()
		analyzer.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_1024
		AudioServer.add_bus_effect(bus, analyzer)
	_spectrum = (
		AudioServer.get_bus_effect_instance(bus, slot) as AudioEffectSpectrumAnalyzerInstance
	)


func pulse(_beat_index: int) -> void:
	_pulse = 0.28


func _process(delta: float) -> void:
	var bands := Vector3(_magnitude(20, 200), _magnitude(200, 2000), _magnitude(2000, 12000))
	update_bands(bands, delta)


## Supply linear stereo magnitudes in low, mid, high order.
func update_bands(magnitudes: Vector3, delta: float) -> void:
	var levels := magnitudes / BAND_PEAKS
	low = _follow(low, levels.x, delta)
	mid = _follow(mid, levels.y, delta)
	high = _follow(high, levels.z, delta)
	_pulse *= exp(-delta / PULSE_S)
	energy = minf(1.0, 0.6 * low + 0.3 * mid + 0.1 * high + _pulse)
	var strength := lerpf(0.3, 1.0, energy)
	for target in targets:
		if is_instance_valid(target) and &"energy" in target:
			target.set(&"energy", strength)


func _magnitude(from_hz: float, to_hz: float) -> float:
	return _spectrum.get_magnitude_for_frequency_range(from_hz, to_hz).length()


func _follow(previous: float, level: float, delta: float) -> float:
	var value := smoothstep(0.0, 1.0, level)
	var seconds := ATTACK_S if value > previous else RELEASE_S
	return lerpf(previous, value, 1.0 - exp(-delta / seconds))
