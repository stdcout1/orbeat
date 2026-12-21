class_name ChartError
extends RefCounted
## A refusal of one package operation. Stage and reason follow m2m conformance.json.

var stage: String
var reason: String
var detail: String


func _init(at_stage: String, for_reason: String, description: String) -> void:
	stage = at_stage
	reason = for_reason
	detail = description


func _to_string() -> String:
	return "%s/%s: %s" % [stage, reason, detail]
