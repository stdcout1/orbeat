class_name WebDetail
extends RefCounted

static var fast := _select()


static func _select() -> bool:
	if not OS.has_feature("web"):
		return "--fast-web" in OS.get_cmdline_user_args()
	var window := JavaScriptBridge.get_interface("window")
	var query: JavaScriptObject = JavaScriptBridge.create_object(
		"URLSearchParams", window.location.search
	)
	if query.has("quality"):
		match query.getAll("quality")[0]:
			"fast", "180p":
				return true
			"full":
				return false
	var gl: JavaScriptObject = window.document.getElementById("canvas").getContext("webgl2")
	var info: JavaScriptObject = gl.getExtension("WEBGL_debug_renderer_info") if gl else null
	if not info:
		return false
	var renderer := str(gl.getParameter(info.UNMASKED_RENDERER_WEBGL)).to_lower()
	return "swiftshader" in renderer or "llvmpipe" in renderer or "softpipe" in renderer
