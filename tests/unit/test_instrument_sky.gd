extends TestCase

const SONG := "res://songs/dawnline/package"

var _material := ShaderMaterial.new()


func test_held_breath_crosses_the_rest_and_refills_on_the_next_kick() -> void:
	var sky := _song_sky()
	sky.apply_to(_material, 6875)
	assert_eq(sky.breath, 1.0)
	sky.apply_to(_material, 7100)
	assert_true(sky.breath > 0.0 and sky.breath < 1.0)
	sky.apply_to(_material, 7600)
	assert_eq(sky.breath, 0.0)
	sky.apply_to(_material, 8124)
	assert_eq(sky.breath, 0.0)
	sky.apply_to(_material, 8160)
	assert_true(sky.kick > 0.9 and sky.breath > 0.0)
	sky.apply_to(_material, 8520)
	assert_eq(sky.breath, 1.0)
	assert_true(sky.kick < 0.1)


func test_kick_thrust_is_continuous_and_replays_after_seeking() -> void:
	var sky := _song_sky()
	sky.apply_to(_material, 130125.0)
	var before := sky.travel
	sky.apply_to(_material, 130125.1)
	assert_true(sky.travel > before and sky.travel - before < 0.001)
	sky.apply_to(_material, 130235)
	var thrust := sky.kick
	var distance := sky.travel
	var orbits := _voices(&"sky_orbits")
	assert_true(thrust > 0.7 and thrust <= 1.0)
	assert_true(distance - before > 0.4)
	sky.apply_to(_material, -400)
	assert_eq(sky.kick, 0.0)
	assert_almost_eq(sky.travel, -0.4)
	assert_eq(_voices(&"sky_orbits")[0], Vector4.ZERO)
	sky.apply_to(_material, 130235)
	assert_eq(sky.travel, distance)
	assert_eq(sky.kick, thrust)
	assert_eq(_voices(&"sky_orbits"), orbits)


func test_chord_and_octave_links_have_separate_voices_at_the_authored_pitch() -> void:
	var sky := _song_sky()
	sky.apply_to(_material, 8312)
	var strings := _voices(&"sky_strings")
	assert_almost_eq(strings[0].x, 0.187)
	assert_almost_eq(strings[1].x, 0.187)
	assert_eq([strings[0].z, strings[1].z], [64.0, 50.0])
	assert_true(strings[0].y > 0.5 and strings[1].y > 0.5)
	sky.apply_to(_material, 15874)
	assert_eq(_voices(&"sky_braids")[0], Vector4.ZERO)
	sky.apply_to(_material, 16699)
	var braids := _voices(&"sky_braids")
	assert_almost_eq(braids[0].x, 0.574)
	assert_almost_eq(braids[1].x, 0.824)
	for braid in braids:
		assert_true(braid.y > 0.45)
	assert_true(_voices(&"sky_well")[0].y > 0.8)
	sky.apply_to(_material, 19625)
	assert_true(_voices(&"sky_well")[0].y > 0.8)
	sky.apply_to(_material, 7500)
	assert_eq(_voices(&"sky_well")[0], Vector4.ZERO)


func test_bass_sweep_crosses_once_and_seeks_to_the_same_place() -> void:
	var sky := _song_sky()
	sky.apply_to(_material, 17875.0)
	var halfway := _voices(&"sky_well")[0]
	assert_almost_eq(halfway.x, 0.5)
	assert_almost_eq(halfway.z, 7.0)
	sky.apply_to(_material, 19625)
	assert_eq(_voices(&"sky_well")[0].x, 1.0)
	sky.apply_to(_material, 19800)
	var fading := _voices(&"sky_well")[0]
	assert_eq(fading.x, 1.0)
	assert_true(fading.y > 0.0 and fading.y < halfway.y)
	sky.apply_to(_material, 10500)
	assert_almost_eq(_voices(&"sky_well")[0].z, 1.5)
	sky.apply_to(_material, 17875.0)
	assert_eq(_voices(&"sky_well")[0], halfway)


func test_bridge_orbits_build_then_eclipse_and_veil_follow_different_holds() -> void:
	var sky := _song_sky()
	sky.apply_to(_material, 130610)
	assert_true(_voices(&"sky_orbits")[6].y > 0.2)
	assert_eq(_voices(&"sky_eclipse")[0], Vector4.ZERO)
	sky.apply_to(_material, 81400)
	assert_true(_voices(&"sky_eclipse")[0].y > 0.8)
	assert_eq(_voices(&"sky_veils")[0], Vector4.ZERO)
	sky.apply_to(_material, 85300)
	assert_eq(_voices(&"sky_eclipse")[0], Vector4.ZERO)
	assert_true(_voices(&"sky_veils")[0].y > 0.9)
	sky.apply_to(_material, 43300)
	assert_true(_voices(&"sky_copies")[0].y > 0.6)
	assert_eq(_voices(&"sky_silk")[0], Vector4.ZERO)
	sky.apply_to(_material, 74500)
	assert_true(_voices(&"sky_silk")[1].y > 0.5)


func test_empty_tracks_clear_uniforms_and_unpitched_notes_do_not_invent_octaves() -> void:
	var guitar := ChartMap.new()
	guitar.notes = [ChartNote.new()]
	var bass := ChartMap.new()
	var note := ChartNote.new()
	note.pitch = 48.0
	bass.notes = [note]
	var timing := (M2mPackage.load(SONG) as M2mPackage).timing as SongTiming
	var sky := InstrumentSky.build({"guitar": guitar, "bass": bass}, timing)
	sky.apply_to(_material, 110)
	assert_true(_voices(&"sky_strings")[0].is_finite())
	assert_true(_voices(&"sky_strings")[0].y > 0.0)
	assert_eq(_voices(&"sky_braids")[0], Vector4.ZERO)
	assert_eq(_voices(&"sky_well")[0], Vector4.ZERO)
	sky = InstrumentSky.build({}, timing)
	sky.apply_to(_material, 1234)
	assert_eq(_voices(&"sky_strings")[0], Vector4.ZERO)
	assert_eq(sky.kick, 0.0)
	assert_eq(sky.breath, 1.0)
	assert_almost_eq(sky.travel, 1.234)


func _voices(param: StringName) -> PackedVector4Array:
	return _material.get_shader_parameter(param)


func _song_sky() -> InstrumentSky:
	var package := M2mPackage.load(SONG) as M2mPackage
	var tracks: Dictionary[String, ChartMap] = {}
	for part in ["bass", "guitar", "vocals"]:
		tracks[part] = package.load_map(package.find_map(part, "normal").id)
	for piece in ["kick", "snare", "hihat", "ride", "cymbal"]:
		tracks[piece] = package.load_map(package.find_map("drums", "normal", piece, 1).id)
	return InstrumentSky.build(tracks, package.timing)
