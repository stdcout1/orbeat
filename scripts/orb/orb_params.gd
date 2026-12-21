class_name OrbParams
extends Resource

const DEFAULT_TRIP := 0.35

@export_range(0.6, 1.4, 0.01, "suffix:m") var radius := 1.05:
	set(value):
		radius = value
		emit_changed()
@export_range(0.25, 2.5, 0.01) var flow_speed := 1.0:
	set(value):
		flow_speed = value
		emit_changed()
@export_range(0.0, 0.05, 0.001) var tremble := 0.016:
	set(value):
		tremble = value
		emit_changed()
@export_range(0.0, 3.0, 0.01) var glow := 1.25:
	set(value):
		glow = value
		emit_changed()
@export_range(0.16, 0.8, 0.01, "suffix:Hz") var breath_rate := 0.36:
	set(value):
		breath_rate = value
		emit_changed()
@export_range(0.0, 0.28, 0.005) var wobble := 0.17:
	set(value):
		wobble = value
		emit_changed()
@export_range(0.0, 1.0, 0.01) var lean := 0.58:
	set(value):
		lean = value
		emit_changed()
@export_range(0.0, 1.0, 0.01) var distortion := 0.55:
	set(value):
		distortion = value
		emit_changed()
@export_range(0.0, 1.0, 0.01) var blur := 0.68:
	set(value):
		blur = value
		emit_changed()
@export_range(0.0, 1.0, 0.01) var ghost := 0.58:
	set(value):
		ghost = value
		emit_changed()
@export_range(0.0, 1.0, 0.01) var wisps := 0.72:
	set(value):
		wisps = value
		emit_changed()
@export_range(0.0, 1.0, 0.01) var flares := 0.5:
	set(value):
		flares = value
		emit_changed()
@export_range(0.0, 1.0, 0.01) var trip := DEFAULT_TRIP:
	set(value):
		trip = value
		emit_changed()
@export_range(0.0, 1.0, 0.01) var space := 0.12:
	set(value):
		space = value
		emit_changed()
@export_range(0.0, 0.5, 0.01, "suffix:Hz") var hue_speed := 0.12:
	set(value):
		hue_speed = value
		emit_changed()
@export var seed := 31:
	set(value):
		seed = value
		emit_changed()
