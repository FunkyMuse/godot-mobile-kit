class_name MobileKitFirebase
extends Node

## Firebase Analytics + Crashlytics, uniform across platforms.
##
## Firebase itself starts from the app's config file: [code]google-services.json[/code] on
## Android (applied by the google-services and Crashlytics gradle plugins in the game's gradle
## build) and [code]GoogleService-Info.plist[/code] on iOS (copied into the app bundle by this
## addon's export plugin). Crashlytics then catches native crashes on its own; this bridge adds
## what the game has to say: its events, its own errors as non-fatal reports, breadcrumbs and
## keys for those reports, and when each service may collect.
##
## Both services ship OFF: nothing is collected or sent until the game calls
## [method set_analytics_enabled] / [method set_crash_reporting_enabled] with true, once it
## knows the player allows it (and false when the player says no). Each SDK remembers the
## last answer across launches.
##
## Everywhere else (editor, desktop, headless), and on a phone built without the config, every
## call no-ops and [method is_configured] is false.
##
## Analytics here measures the game, never ads: Android never reads the advertising id, iOS
## leaves out the framework that would, and the ad consent signals start denied on both.

const SINGLETON := "GodotFirebase"

var _bridge: Object = null


func _ready() -> void:
	if Engine.has_singleton(SINGLETON):
		_bridge = Engine.get_singleton(SINGLETON)


## True when a native bridge is present (a real Android/iOS build with the plugin linked).
func is_native_available() -> bool:
	return _bridge != null


## True when Firebase actually started (the build carried its config file).
func is_configured() -> bool:
	return _bridge != null and bool(_bridge.is_configured())


## Turns Analytics on or off (with its storage consent). Off also resets this install's
## Analytics id and data, so turning it back on starts a stranger.
func set_analytics_enabled(enabled: bool) -> void:
	if _bridge == null:
		return
	_bridge.set_analytics_enabled(enabled)


## Turns crash reporting on or off. Off stops the game's own reports at once and drops what
## Crashlytics kept; on sends what was kept while it was off.
func set_crash_reporting_enabled(enabled: bool) -> void:
	if _bridge == null:
		return
	_bridge.set_crash_reporting_enabled(enabled)


## The player's answer for IAB TCF purpose [param purpose] (1 = store or read information on
## the device) in a consent form such as Google's UMP: 1 granted, 0 refused, -1 when the
## device holds no GDPR answer (GDPR does not apply, or no form has run yet).
func get_tcf_purpose_consent(purpose: int) -> int:
	if _bridge == null:
		return -1
	return int(_bridge.get_tcf_purpose_consent(purpose))


## Logs Analytics event [param event_name] (letters, digits, underscores; at most 40 chars).
## [param params] values: String (cut at 100 chars), int, float, or bool (sent as 0/1).
func log_event(event_name: String, params := {}) -> void:
	if _bridge == null:
		return
	_bridge.log_event(event_name, params)


## Sets Analytics user property [param property_name] (an audience / filter in the console).
func set_user_property(property_name: String, value: String) -> void:
	if _bridge == null:
		return
	_bridge.set_user_property(property_name, value)


## Records a game error as a Crashlytics non-fatal. [param stack] holds script frames as
## [code]"file:line in function"[/code], innermost first; they become the report's stack, so
## the console groups the same error from every player into one issue.
func record_error(where: String, message: String, stack := PackedStringArray()) -> void:
	if _bridge == null:
		return
	_bridge.record_error(where, message, stack)


## Adds a Crashlytics breadcrumb: the last lines logged ride along in the next report.
func log(message: String) -> void:
	if _bridge == null:
		return
	_bridge.log(message)


## Sets a key shown on every later crash or error report (e.g. the level being played).
func set_custom_key(key: String, value: String) -> void:
	if _bridge == null:
		return
	_bridge.set_custom_key(key, value)
