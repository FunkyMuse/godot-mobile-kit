@tool
extends EditorPlugin

## Wires the kit into an Android export: the per-helper AARs plus the Play Core
## dependencies they need. An AAR carries no transitive dependencies, so the
## coordinates below must stay identical to the ones in each module's
## build.gradle.kts.
##
## iOS needs nothing here — Godot picks up ios/plugins/<module>/*.gdip on its own
## once the plugin is ticked in the iOS export preset.

const PLUGIN_NAME = "Godot Mobile Kit"

const OPT_APP_REVIEW = "mobile_kit/enable_app_review"
const OPT_APP_UPDATE = "mobile_kit/enable_app_update"
const OPT_PLAY_REVIEW_VERSION = "mobile_kit/play_review_version"
const OPT_PLAY_UPDATE_VERSION = "mobile_kit/play_app_update_version"

var android_export_plugin: AndroidExportPlugin


func _enter_tree() -> void:
	MobileKitSettings.register()

	android_export_plugin = AndroidExportPlugin.new()
	add_export_plugin(android_export_plugin)


func _exit_tree() -> void:
	if android_export_plugin:
		remove_export_plugin(android_export_plugin)
		android_export_plugin = null


# ============================================================================
# Android Export Plugin
# ============================================================================
class AndroidExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return PLUGIN_NAME


	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid


	func _get_export_options(platform: EditorExportPlatform) -> Array[Dictionary]:
		var options: Array[Dictionary] = []

		if platform.get_os_name() != "Android":
			return options

		options.append({
			"option": {"name": OPT_APP_REVIEW, "type": TYPE_BOOL},
			"default_value": true,
		})
		options.append({
			"option": {"name": OPT_PLAY_REVIEW_VERSION, "type": TYPE_STRING},
			"default_value": "2.0.2",
		})
		options.append({
			"option": {"name": OPT_APP_UPDATE, "type": TYPE_BOOL},
			"default_value": true,
		})
		options.append({
			"option": {"name": OPT_PLAY_UPDATE_VERSION, "type": TYPE_STRING},
			"default_value": "2.1.0",
		})

		return options


	func _get_android_dependencies(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		var dependencies: PackedStringArray = []

		if get_option(OPT_APP_REVIEW):
			var review_version = get_option(OPT_PLAY_REVIEW_VERSION)
			dependencies.append("com.google.android.play:review:" + review_version)
			print("[MobileKit] Adding Play review dependency (v%s)" % review_version)

		if get_option(OPT_APP_UPDATE):
			var update_version = get_option(OPT_PLAY_UPDATE_VERSION)
			dependencies.append("com.google.android.play:app-update:" + update_version)
			print("[MobileKit] Adding Play app-update dependency (v%s)" % update_version)

		return dependencies


	func _get_android_libraries(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		var libraries: PackedStringArray = []
		var build_type: String = "debug" if debug else "release"

		var modules: Array[String] = []
		if get_option(OPT_APP_REVIEW):
			modules.append("app_review")
		if get_option(OPT_APP_UPDATE):
			modules.append("app_update")

		for module in modules:
			var aar_file_name: String = module + "." + build_type + ".aar"
			var aar_full_path: String = "res://android/" + module + "/" + aar_file_name

			if FileAccess.file_exists(aar_full_path):
				libraries.append("../android/" + module + "/" + aar_file_name)
				print("[MobileKit] Adding Android library (%s): %s" % [build_type, aar_file_name])
			else:
				push_warning("[MobileKit] AAR not found: " + aar_full_path)

		if libraries.is_empty():
			push_warning("[MobileKit] No Android libraries found")

		return libraries
