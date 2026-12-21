class_name MobileKitLocalNotification
extends Node

## Local (on-device) notifications, uniform across platforms.
##
## Android goes through AlarmManager + NotificationManager, iOS through
## UserNotifications. Everywhere else the calls no-op so editor and headless runs
## stay silent; [method check_permission] then reports DENIED, so a caller never
## offers a reminder that can't arrive.
##
## Each notification is a one-shot keyed by an int id: scheduling an id again
## replaces it. For a daily reminder, re-schedule the next few days on every
## launch, which also lets the reminders stop once the player stops coming back.
##
## [b]Ask at a moment that explains itself.[/b] iOS shows its permission prompt once
## per install, Android 13+ at most twice; after that only the system settings
## ([method open_settings]) can turn notifications back on.

## The answer to [method request_permission] (true also when it was already granted).
signal permission_result(granted: bool)
## The answer to [method check_permission], one of [enum Status].
signal permission_status(status: int)

## Mirrors STATUS_* in LocalNotificationPlugin.kt and godot_local_notification.mm.
enum Status {
	UNKNOWN = 0,  ## Never decided: [method request_permission] can still show the prompt.
	GRANTED = 1,
	DENIED = 2,   ## Only the system settings can turn it back on.
}

const SINGLETON := "GodotLocalNotification"

var _bridge: Object = null


func _ready() -> void:
	if not Engine.has_singleton(SINGLETON):
		return

	_bridge = Engine.get_singleton(SINGLETON)
	_bridge.connect("permission_result", _on_permission_result)
	_bridge.connect("permission_status", _on_permission_status)


## True when a native bridge is present (a real Android/iOS build).
func is_native_available() -> bool:
	return _bridge != null


## Names the Android channel users see in system settings; no-op on iOS. Call it
## before the first [method schedule], and again after a language change.
func configure_channel(channel_name: String, description: String) -> void:
	if _bridge == null:
		return
	_bridge.configure_channel(channel_name, description)


## Emits [signal permission_status]. Never shows a prompt.
func check_permission() -> void:
	if _bridge == null:
		permission_status.emit.call_deferred(Status.DENIED)
		return
	_bridge.check_permission()


## Shows the system prompt if it still can, then emits [signal permission_result].
func request_permission() -> void:
	if _bridge == null:
		permission_result.emit.call_deferred(false)
		return
	_bridge.request_permission()


## Schedules notification [param id] to appear in [param delay_seconds] (at least 1),
## replacing any pending one with the same id.
func schedule(id: int, title: String, body: String, delay_seconds: int) -> void:
	if _bridge == null:
		return
	_bridge.schedule(id, title, body, maxi(1, delay_seconds))


## Schedules notification [param id] for a wall-clock time on the phone: [param when] holds
## [code]year, month, day, hour, minute[/code] as in [method Time.get_datetime_dict_from_system].
## Use it for "every day at 9": unlike a seconds delay, a daylight-saving change in between still
## lands it at that hour. A time already past is ignored. Replaces any pending one with the same id.
func schedule_at_local(id: int, title: String, body: String, when: Dictionary) -> void:
	if _bridge == null:
		return
	_bridge.schedule_at_local(id, title, body, int(when.year), int(when.month), int(when.day),
		int(when.hour), int(when.get("minute", 0)))


## Cancels pending notification [param id] and clears it from the shade if delivered.
func cancel(id: int) -> void:
	if _bridge == null:
		return
	_bridge.cancel(id)


## Cancels every notification this kit scheduled and clears its delivered ones. On iOS it finishes
## later (it looks the pending ones up first) and spares any id scheduled after this call; to
## re-plan a known set of ids, cancel(id) each instead, which takes effect at once.
func cancel_all() -> void:
	if _bridge == null:
		return
	_bridge.cancel_all()


## Opens this app's notification settings: the way back after a firm "no".
func open_settings() -> void:
	if _bridge == null:
		return
	_bridge.open_settings()


func _on_permission_result(granted: bool) -> void:
	permission_result.emit(granted)


func _on_permission_status(status: int) -> void:
	permission_status.emit(status)
