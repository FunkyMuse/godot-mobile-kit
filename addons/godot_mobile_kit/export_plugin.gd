@tool
extends EditorPlugin

## Wires the kit into an Android export: the per-helper AARs plus the Maven
## dependencies they need (local_notification and share have none). An AAR carries no transitive
## dependencies, so the coordinates below must stay identical to the ones in each
## module's build.gradle.kts.
##
## iOS links each module through its .gdip once the plugin is ticked in the iOS export
## preset; the one thing added here is Firebase's GoogleService-Info.plist, which must
## sit in the app bundle.

const PLUGIN_NAME = "Godot Mobile Kit"

const OPT_APP_REVIEW = "mobile_kit/enable_app_review"
const OPT_APP_UPDATE = "mobile_kit/enable_app_update"
const OPT_LOCAL_NOTIFICATION = "mobile_kit/enable_local_notification"
const OPT_SHARE = "mobile_kit/enable_share"
const OPT_PLAY_REVIEW_VERSION = "mobile_kit/play_review_version"
const OPT_PLAY_UPDATE_VERSION = "mobile_kit/play_app_update_version"
const OPT_FIREBASE = "mobile_kit/enable_firebase"
const OPT_FIREBASE_CONFIG_IOS = "mobile_kit/firebase_config_ios"
const FIREBASE_IOS_PLUGIN = "plugins/GodotFirebase"
# Where Godot finds the Firebase plugin, and (under <project>/dylibs/) where it copies it.
const FIREBASE_IOS_DIR = "ios/plugins/firebase"

# Explicit versions, not the BoM: an export plugin can only add plain `implementation` lines.
# Firebase BoM 34.19.0 — the same set source/android/firebase/build.gradle.kts compiles against.
# (Not 35.x: Analytics 24 is built with Kotlin 2.4, which Godot 4.7's template cannot read.)
const FIREBASE_DEPENDENCIES: Array[String] = [
	"com.google.firebase:firebase-analytics:23.2.0",
	"com.google.firebase:firebase-crashlytics:20.1.1",
	# Catches the engine's own native crashes, not only Java/Kotlin ones.
	"com.google.firebase:firebase-crashlytics-ndk:20.1.1",
]

var android_export_plugin: AndroidExportPlugin
var ios_export_plugin: IosExportPlugin


func _enter_tree() -> void:
	MobileKitSettings.register()

	android_export_plugin = AndroidExportPlugin.new()
	add_export_plugin(android_export_plugin)
	ios_export_plugin = IosExportPlugin.new()
	add_export_plugin(ios_export_plugin)


func _exit_tree() -> void:
	if android_export_plugin:
		remove_export_plugin(android_export_plugin)
		android_export_plugin = null
	if ios_export_plugin:
		remove_export_plugin(ios_export_plugin)
		ios_export_plugin = null


# ============================================================================
# iOS Export Plugin
# ============================================================================
class IosExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return PLUGIN_NAME + " (iOS)"


	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform.get_os_name() == "iOS"


	func _get_export_options(platform: EditorExportPlatform) -> Array[Dictionary]:
		if platform.get_os_name() != "iOS":
			return []
		return [{
			"option": {"name": OPT_FIREBASE_CONFIG_IOS, "type": TYPE_STRING, "hint": PROPERTY_HINT_FILE,
				"hint_string": "*.plist"},
			"default_value": "res://GoogleService-Info.plist",
		}]


	func _firebase_on() -> bool:
		var preset := get_export_preset()
		# Null (not false) when the Firebase plugin is not installed at all: compare, never bool().
		return preset != null and preset.get_or_env(FIREBASE_IOS_PLUGIN, "") == true


	# Firebase reads its config from the app bundle under exactly this name. Without it the
	# plugin stays off (it checks before configuring, rather than crash at launch), so a
	# build that ticks GodotFirebase without the file is warned about here.
	func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
		if not features.has("ios") or not _firebase_on():
			return
		var config := String(get_option(OPT_FIREBASE_CONFIG_IOS))
		if not FileAccess.file_exists(config):
			push_warning("[MobileKit] GodotFirebase is on but %s is missing; Firebase stays off" % config)
			return
		if config.get_file() != "GoogleService-Info.plist":
			push_warning("[MobileKit] %s must be named GoogleService-Info.plist for Firebase to find it" % config)
			return
		add_apple_embedded_platform_bundle_file(config)
		print("[MobileKit] Adding %s to the app bundle" % config)


	# Godot copies plugin frameworks into the Xcode project without their symlinks (its
	# copy follows them). Firebase's xcframeworks also carry macOS and Catalyst slices,
	# whose framework layout is made of symlinks, and Google's signature covers the whole
	# xcframework. Xcode then rejects the flattened copy ("the signature cannot be
	# verified"), and the App Store requires that signature for Firebase (ITMS-91065).
	# This runs after Godot has written the project and before any xcodebuild, and puts
	# every symlink back, so the copy matches the signed original again.
	func _end_generate_apple_embedded_project(path: String, _will_build_archive: bool) -> void:
		if not _firebase_on():
			return
		var out_dir := path.get_base_dir()
		if out_dir.is_relative_path():
			out_dir = ProjectSettings.globalize_path("res://").path_join(out_dir)
		var exported := out_dir.path_join(path.get_file().get_basename()).path_join("dylibs").path_join(FIREBASE_IOS_DIR)
		var source := ProjectSettings.globalize_path("res://" + FIREBASE_IOS_DIR)
		var dir := DirAccess.open(source)
		if dir == null or not DirAccess.dir_exists_absolute(exported):
			push_warning("[MobileKit] Firebase frameworks not found at %s; nothing to fix" % exported)
			return
		var restored := 0
		for framework in dir.get_directories():
			if framework.ends_with(".xcframework") and DirAccess.dir_exists_absolute(exported.path_join(framework)):
				restored += _restore_links(source.path_join(framework), exported.path_join(framework))
		if restored == 0:
			push_warning("[MobileKit] No Firebase framework symlinks restored: if %s was flattened, reinstall it from the release zip" % source)
		print("[MobileKit] Restored %d Firebase framework symlinks" % restored)


	# Mirrors every symlink under [param src] onto [param dst], replacing what Godot copied
	# in its place. Regular files were copied byte for byte, so they are left alone.
	static func _restore_links(src: String, dst: String) -> int:
		var dir := DirAccess.open(src)
		if dir == null:
			return 0
		dir.include_hidden = true
		var count := 0
		dir.list_dir_begin()
		var entry := dir.get_next()
		while entry != "":
			var from := src.path_join(entry)
			var to := dst.path_join(entry)
			if dir.is_link(from):
				if DirAccess.dir_exists_absolute(to) and not dir.is_link(to):
					_remove_tree(to)
				elif FileAccess.file_exists(to) or dir.is_link(to):
					DirAccess.remove_absolute(to)
				if dir.create_link(dir.read_link(from), to) == OK:
					count += 1
				else:
					push_error("[MobileKit] Could not restore the symlink %s" % to)
			elif dir.current_is_dir():
				count += _restore_links(from, to)
			entry = dir.get_next()
		dir.list_dir_end()
		return count


	# Deletes a folder Godot generated in the export output (a flattened framework part).
	static func _remove_tree(path: String) -> void:
		var dir := DirAccess.open(path)
		if dir == null:
			return
		dir.include_hidden = true
		for file in dir.get_files():
			DirAccess.remove_absolute(path.path_join(file))
		for sub in dir.get_directories():
			if dir.is_link(path.path_join(sub)):
				DirAccess.remove_absolute(path.path_join(sub))   # the link only, never its target
			else:
				_remove_tree(path.path_join(sub))
		DirAccess.remove_absolute(path)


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
		# Framework APIs only, so no Maven coordinate to mirror for this one.
		options.append({
			"option": {"name": OPT_LOCAL_NOTIFICATION, "type": TYPE_BOOL},
			"default_value": true,
		})
		# Framework APIs only (the ACTION_SEND chooser): no Maven coordinate either.
		options.append({
			"option": {"name": OPT_SHARE, "type": TYPE_BOOL},
			"default_value": true,
		})
		# Off by default: Firebase also needs the game's own google-services.json and the
		# google-services + Crashlytics gradle plugins in its gradle build (see the README).
		options.append({
			"option": {"name": OPT_FIREBASE, "type": TYPE_BOOL},
			"default_value": false,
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

		if get_option(OPT_FIREBASE):
			dependencies.append_array(FIREBASE_DEPENDENCIES)
			print("[MobileKit] Adding Firebase Analytics + Crashlytics dependencies")

		return dependencies


	func _get_android_libraries(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		var libraries: PackedStringArray = []
		var build_type: String = "debug" if debug else "release"

		var modules: Array[String] = []
		if get_option(OPT_APP_REVIEW):
			modules.append("app_review")
		if get_option(OPT_APP_UPDATE):
			modules.append("app_update")
		if get_option(OPT_LOCAL_NOTIFICATION):
			modules.append("local_notification")
		if get_option(OPT_FIREBASE):
			modules.append("firebase")
		if get_option(OPT_SHARE):
			modules.append("share")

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
