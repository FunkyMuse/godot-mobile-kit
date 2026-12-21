class_name MobileKitAppReview
extends Node

## In-app review, uniform across platforms.
##
## Android goes through Play In-App Review, iOS through StoreKit. Everywhere
## else the calls no-op so editor and headless runs stay silent.
##
## [b]Both stores forbid triggering this from a "Rate us" button[/b] (Apple
## guideline 1.1.7; Play's in-app review design rules) and forbid asking a
## question first. Call [method request_review] silently at a natural high point
## in the session. For a user-facing entry point use [method open_store_page],
## which is a plain store link and always allowed.
##
## Neither platform reports whether the prompt was actually shown — both rate
## limit it and swallow the request. [signal review_flow_completed] means "the OS
## was asked", never "the user saw it". Never gate UI on it.

## The OS finished handling the request, whether or not a prompt appeared.
signal review_flow_completed
## The flow could not run at all (no activity, no scene, Play error).
signal review_flow_failed(reason: String)

const SINGLETON := "GodotAppReview"

var _bridge: Object = null


func _ready() -> void:
	if not Engine.has_singleton(SINGLETON):
		return

	_bridge = Engine.get_singleton(SINGLETON)
	_bridge.connect("review_flow_completed", _on_completed)
	_bridge.connect("review_flow_failed", _on_failed)


## True when a native review bridge is present (a real Android/iOS build).
func is_native_available() -> bool:
	return _bridge != null


## Optional warm-up so the card can open without a network wait. No-op on iOS.
func prepare_review() -> void:
	if _bridge == null:
		return
	_bridge.prepare_review()


## Asks the OS to show the review prompt. See the class note before calling.
func request_review() -> void:
	if _bridge == null:
		review_flow_failed.emit("no_native_bridge")
		return
	_bridge.request_review()


## Opens the store listing's review page. Safe to put behind a button.
func open_store_page() -> int:
	var url := store_page_url()
	if url.is_empty():
		return ERR_UNCONFIGURED
	return OS.shell_open(url)


## Where a "rate" button should point on this device; empty when unconfigured,
## so callers can hide the button rather than ship a dead link.
func store_page_url() -> String:
	if OS.get_name() == "iOS":
		var app_id := MobileKitSettings.get_string(MobileKitSettings.IOS_APP_STORE_ID)
		if app_id.is_empty():
			return ""
		return "https://apps.apple.com/app/id%s?action=write-review" % app_id

	if OS.get_name() == "Android":
		var package := MobileKitSettings.get_string(MobileKitSettings.ANDROID_PACKAGE)
		if package.is_empty():
			return ""
		return "https://play.google.com/store/apps/details?id=%s" % package

	return ""


func _on_completed() -> void:
	review_flow_completed.emit()


func _on_failed(reason: String) -> void:
	review_flow_failed.emit(reason)
