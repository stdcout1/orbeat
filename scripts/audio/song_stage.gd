class_name SongStage
extends Node
## Add to the tree before calling start. For charted play, use the package's audio file.

var clock := SongClock.new()
var music_energy := MusicEnergy.new()


func _init() -> void:
	clock.name = &"SongClock"
	music_energy.name = &"MusicEnergy"
	add_child(clock)
	add_child(music_energy)
	clock.beat.connect(music_energy.pulse)


func start(stream_path: String, orbs: Array, tempo_source: Object = null) -> void:
	var stream := load(stream_path) as AudioStream
	if stream == null:
		push_error("Not a song stream: %s" % stream_path)
		return
	start_stream(stream, orbs, tempo_source)


func start_stream(stream: AudioStream, orbs: Array, tempo_source: Object = null) -> void:
	music_energy.targets.assign(orbs)
	clock.player.bus = MusicEnergy.BUS_NAME
	clock.load_stream(stream)
	clock.tempo_source = tempo_source
	clock.play()
