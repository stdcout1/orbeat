class_name ChartPitch
extends RefCounted
## Optional microphone data. Pitch is fractional MIDI, or NAN on an unvoiced frame.


class Phrase:
	var start_ms: int
	var end_ms: int
	var sample: PackedInt64Array
	var time_ms: PackedInt64Array
	var pitch: PackedFloat64Array


var part: String
var sample_rate: int
var hop_samples: int
var phrases: Array[Phrase] = []


static func parse(doc: Dictionary, file: String) -> RefCounted:
	if (
		not doc.get("unit") is String
		or doc.unit != "midi"
		or (doc.has("time_basis") and doc.time_basis not in ["measured"])
		or not doc.get("part") is String
		or not doc.get("phrases") is Array
		or not M2mJson.is_integer(doc.get("sample_rate"))
		or doc.sample_rate < 1
		or not M2mJson.is_integer(doc.get("hop_samples"))
		or doc.hop_samples < 1
	):
		return ChartError.new("pitch", "pitch", file + ": invalid pitch metadata")
	var lines := ChartPitch.new()
	lines.part = doc.part
	lines.hop_samples = int(doc.hop_samples)
	lines.sample_rate = int(doc.sample_rate)
	for i in doc.phrases.size():
		var at := "%s phrases[%d]" % [file, i]
		var error := lines._read_phrase(doc.phrases[i], at)
		if error:
			return error
	return lines


func _read_phrase(row: Variant, at: String) -> ChartError:
	if (
		not row is Dictionary
		or not M2mJson.is_integer(row.get("start_ms"))
		or not M2mJson.is_integer(row.get("end_ms"))
		or not row.get("frames") is Dictionary
		or not row.frames.get("sample") is Array
	):
		return ChartError.new("pitch", "pitch", at + ": expected phrase times and frames")
	var frames: Dictionary = row.frames
	var size: int = frames.sample.size()
	var columns := ["time_ms", "pitch", "voiced"]
	if frames.has("confidence"):
		columns.append("confidence")
	for key in columns:
		if not frames.get(key) is Array or frames[key].size() != size:
			return ChartError.new("pitch", "pitch", at + ": frame columns differ in length")
	var phrase := Phrase.new()
	phrase.start_ms = int(row.start_ms)
	phrase.end_ms = int(row.end_ms)
	for i in size:
		if not M2mJson.is_integer(frames.sample[i]) or not M2mJson.is_integer(frames.time_ms[i]):
			return ChartError.new("pitch", "pitch", at + ": noninteger frame time")
		if i > 0 and frames.sample[i] - frames.sample[i - 1] != hop_samples:
			return ChartError.new("pitch", "pitch", at + ": incorrect frame spacing")
		var voiced: Variant = frames.voiced[i]
		var pitch: Variant = frames.pitch[i]
		if (
			not M2mJson.is_integer(voiced)
			or not ((voiced == 0 and pitch == null) or (voiced == 1 and M2mJson.is_number(pitch)))
		):
			return ChartError.new("pitch", "pitch", "%s frame %d: invalid voiced pitch" % [at, i])
		phrase.pitch.append(pitch if voiced == 1 else NAN)
	phrase.sample = PackedInt64Array(frames.sample)
	phrase.time_ms = PackedInt64Array(frames.time_ms)
	phrases.append(phrase)
	return null
