class_name MobileKitAppUpdate
extends Node

## In-app update, uniform across platforms.
##
## Android uses Play In-App Update and can install without leaving the game.
## [b]iOS has no equivalent API[/b], so there the check is an App Store lookup
## (the same iTunes endpoint k-kmp's IosUpdateManager queries) and the "start"
## calls fall back to opening the store listing. Everywhere else the check
## reports "no update" so editor and headless runs stay offline.
##
## Both platforms emit the same [signal update_check_completed] payload:
## [codeblock]
## {
##     "available":         bool,   # the only field worth branching on
##     "version_name":      String, # "" on Android — Play exposes no name
##     "version_code":      int,    # 0 on iOS — no build numbers in the lookup
##     "release_notes":     String, # "" on Android — Play exposes none
##     "store_url":         String,
##     "priority":          int,    # 0..5, Android only
##     "staleness_days":    int,    # -1 when unknown
##     "total_bytes":       int,    # 0 on iOS
##     "immediate_allowed": bool,
##     "flexible_allowed":  bool,
## }
## [/codeblock]

## Check finished. Read [code]available[/code] — the signal alone means nothing.
signal update_check_completed(info: Dictionary)
## The check could not run (offline, Play error, unknown bundle id).
signal update_check_failed(reason: String)
## Flexible-download progress. Android only; never fires on iOS.
signal update_state_changed(state: Dictionary)
## The Play update activity returned. 0 = OK, 1 = failed, otherwise cancelled.
signal update_flow_result(result_code: int)
## A start/complete call could not run.
signal update_flow_failed(reason: String)

## Mirrors the STATUS_* ints in AppUpdatePlugin.kt — change one, change both.
enum Status {
	UNKNOWN = 0,
	PENDING = 1,
	DOWNLOADING = 2,
	DOWNLOADED = 3,
	INSTALLING = 4,
	INSTALLED = 5,
	FAILED = 6,
	CANCELED = 7,
}

const SINGLETON := "GodotAppUpdate"
const LOOKUP_HOST := "https://itunes.apple.com/lookup"

## Version this build reports as its own. Defaults to the value CI stamps into
## project.godot; override before calling if your build numbers live elsewhere.
var current_version: String = String(ProjectSettings.get_setting("application/config/version", ""))

var _bridge: Object = null
var _http: HTTPRequest = null
var _check_in_flight := false


func _ready() -> void:
	if Engine.has_singleton(SINGLETON):
		_bridge = Engine.get_singleton(SINGLETON)
		_bridge.connect("update_check_completed", _on_native_check_completed)
		_bridge.connect("update_check_failed", _on_native_check_failed)
		_bridge.connect("update_state_changed", _on_native_state_changed)
		_bridge.connect("update_flow_result", _on_native_flow_result)
		_bridge.connect("update_flow_failed", _on_native_flow_failed)
		return

	# No native bridge: iOS (and desktop, for testing) go over HTTP instead.
	_http = HTTPRequest.new()
	_http.name = "MobileKitLookup"
	add_child(_http)
	_http.request_completed.connect(_on_lookup_completed)


## True when the Play bridge is present, i.e. an in-app install is possible.
func is_native_available() -> bool:
	return _bridge != null


## Asks whether a newer build is live. Result arrives on
## [signal update_check_completed] / [signal update_check_failed].
func check_for_update() -> void:
	if _bridge != null:
		_bridge.check_for_update()
		return

	if OS.get_name() != "iOS":
		# Desktop/web: nothing to check against, report "up to date" rather than
		# failing, so callers need no platform branch of their own.
		update_check_completed.emit(_empty_info())
		return

	_begin_lookup()


## Blocking fullscreen Play flow; Play installs and restarts the app.
## On iOS there is no in-app install — this opens the store listing instead.
func start_immediate_update() -> void:
	if _bridge == null:
		_fallback_to_store()
		return
	_bridge.start_immediate_update()


## Background download; wait for [signal update_state_changed] to report
## [constant Status.DOWNLOADED], then call [method complete_flexible_update].
## On iOS this opens the store listing instead.
func start_flexible_update() -> void:
	if _bridge == null:
		_fallback_to_store()
		return
	_bridge.start_flexible_update()


## Restarts the app to install a finished flexible download. Android only.
func complete_flexible_update() -> void:
	if _bridge == null:
		update_flow_failed.emit("no_native_bridge")
		return
	_bridge.complete_flexible_update()


## Opens the store listing for this app.
func open_store_page(store_url := "") -> int:
	var url := store_url if not store_url.is_empty() else _default_store_url()
	if url.is_empty():
		return ERR_UNCONFIGURED
	return OS.shell_open(url)


# ── iOS: App Store lookup ────────────────────────────────────────────────────

func _begin_lookup() -> void:
	if _check_in_flight:
		return

	var bundle_id := MobileKitSettings.get_string(MobileKitSettings.IOS_BUNDLE_ID)
	if bundle_id.is_empty():
		update_check_failed.emit("missing_bundle_id")
		return

	var url := "%s?bundleId=%s" % [LOOKUP_HOST, bundle_id.uri_encode()]

	# Without a storefront Apple answers for the US store, which returns nothing
	# when the app is not sold there and can lag during a phased rollout.
	var country := MobileKitSettings.get_string(MobileKitSettings.IOS_STOREFRONT)
	if not country.is_empty():
		url += "&country=%s" % country.uri_encode()

	# Apple's edge caches the response for hours; the timestamp busts it so a
	# fresh release is not hidden behind a stale CDN copy.
	url += "&_t=%d" % int(Time.get_unix_time_from_system())

	var headers := PackedStringArray([
		"Cache-Control: no-cache, no-store, must-revalidate",
		"Pragma: no-cache",
	])

	var err := _http.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		update_check_failed.emit("request_failed_%d" % err)
		return

	_check_in_flight = true


func _on_lookup_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_check_in_flight = false

	if result != HTTPRequest.RESULT_SUCCESS:
		update_check_failed.emit("http_result_%d" % result)
		return

	if response_code != 200:
		# 429 here means the lookup quota is exhausted — back off, do not retry.
		update_check_failed.emit("http_status_%d" % response_code)
		return

	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		update_check_failed.emit("malformed_response")
		return

	var results: Array = (parsed as Dictionary).get("results", [])
	if results.is_empty():
		# An empty result set is almost always a wrong bundle id or a storefront
		# the app is not sold in — surfaced instead of silently reading as
		# "up to date", which would hide the misconfiguration forever.
		update_check_failed.emit("app_not_found")
		return

	var entry: Dictionary = results[0]
	var store_version := String(entry.get("version", ""))
	var store_url := String(entry.get("trackViewUrl", _default_store_url()))

	var info := _empty_info()
	info["available"] = MobileKitVersion.is_newer(current_version, store_version)
	info["version_name"] = store_version
	info["release_notes"] = String(entry.get("releaseNotes", ""))
	info["store_url"] = store_url
	update_check_completed.emit(info)


# ── Android bridge relays ────────────────────────────────────────────────────

func _on_native_check_completed(info: Dictionary) -> void:
	# The Kotlin side cannot know the store URL, so fill it in here to keep the
	# payload identical on both platforms.
	var merged := _empty_info()
	merged.merge(info, true)
	merged["store_url"] = _default_store_url()
	update_check_completed.emit(merged)


func _on_native_check_failed(reason: String) -> void:
	update_check_failed.emit(reason)


func _on_native_state_changed(state: Dictionary) -> void:
	update_state_changed.emit(state)


func _on_native_flow_result(result_code: int) -> void:
	update_flow_result.emit(result_code)


func _on_native_flow_failed(reason: String) -> void:
	update_flow_failed.emit(reason)


# ── Helpers ──────────────────────────────────────────────────────────────────

func _fallback_to_store() -> void:
	if open_store_page() != OK:
		update_flow_failed.emit("no_store_url")


func _default_store_url() -> String:
	if OS.get_name() == "iOS":
		var app_id := MobileKitSettings.get_string(MobileKitSettings.IOS_APP_STORE_ID)
		return "" if app_id.is_empty() else "https://apps.apple.com/app/id%s" % app_id

	if OS.get_name() == "Android":
		var package := MobileKitSettings.get_string(MobileKitSettings.ANDROID_PACKAGE)
		return "" if package.is_empty() else "https://play.google.com/store/apps/details?id=%s" % package

	return ""


func _empty_info() -> Dictionary:
	return {
		"available": false,
		"version_name": "",
		"version_code": 0,
		"release_notes": "",
		"store_url": _default_store_url(),
		"priority": 0,
		"staleness_days": -1,
		"total_bytes": 0,
		"immediate_allowed": false,
		"flexible_allowed": false,
	}
