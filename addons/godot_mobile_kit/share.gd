class_name MobileKitShare
extends Node

## Share text, or an image with a caption, through the system share sheet,
## uniform across platforms.
##
## Android opens the ACTION_SEND chooser, iOS a UIActivityViewController. Where
## there is no native bridge (editor, desktop, web, headless) the text is copied
## to the clipboard instead, so a SHARE button always does something: check the
## returned [enum Result] to tell the player which happened.
##
## Neither platform reports whether anything was actually sent (Android's chooser
## says nothing back; iOS would only name the activity picked), so there is no
## "shared" signal. [signal share_failed] means the sheet could not open at all.

## The share sheet could not open: [code]no_activity[/code] / [code]no_view_controller[/code],
## [code]no_file[/code] (share_image could not read the picture), [code]busy[/code] (iOS: the
## screen was still closing something), or a platform error. A second call while a sheet is
## already opening is ignored on both platforms, so a double tap never stacks two sheets.
signal share_failed(reason: String)

## What [method share_text] did.
enum Result {
	SHEET,      ## the system share sheet was asked to open
	CLIPBOARD,  ## no native bridge here: the text was copied to the clipboard
	NONE,       ## nothing happened: no bridge and no clipboard, or (Android) a sheet is already open or opening
}

const SINGLETON := "GodotShare"

var _bridge: Object = null


func _ready() -> void:
	if not Engine.has_singleton(SINGLETON):
		return

	_bridge = Engine.get_singleton(SINGLETON)
	_bridge.connect("share_failed", _on_failed)


## True when a native share bridge is present (a real Android/iOS build).
func is_native_available() -> bool:
	return _bridge != null


## Opens the share sheet with [param text]; [param subject] is the email subject
## (and the sheet's preview title on Android) where the target app uses one.
## Without a native bridge the text goes to the clipboard instead.
func share_text(text: String, subject := "") -> Result:
	if _bridge != null:
		return _sheet_result(_bridge.share_text(text, subject))
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(text)
		return Result.CLIPBOARD
	return Result.NONE


## Opens the share sheet with the picture at [param image_path] (a [code]user://[/code]
## or absolute path; PNG reads everywhere) and [param text] as its caption where the
## target app takes one. Picture apps such as Instagram drop the caption, so anything
## that must travel with the share (your game's name) belongs in the picture itself.
## Without a native bridge only the text can go, to the clipboard.
## On iOS, "Save Image" in the sheet needs a Photos purpose string: the plugin adds one
## (export option [code]plugins_plist/NSPhotoLibraryAddUsageDescription[/code]).
func share_image(image_path: String, text := "", subject := "") -> Result:
	if _bridge != null:
		return _sheet_result(_bridge.share_image(ProjectSettings.globalize_path(image_path), text, subject))
	if not text.is_empty() and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(text)
		return Result.CLIPBOARD
	return Result.NONE


## The app's store listing on this device, for a link inside shared text: the App
## Store page on iOS, the Play page on Android, empty elsewhere or when unconfigured
## (Project Settings → Mobile Kit). Unlike [method MobileKitAppReview.store_page_url]
## this is the plain listing, not the write-a-review page.
func store_listing_url() -> String:
	if OS.get_name() == "iOS":
		var app_id := MobileKitSettings.get_string(MobileKitSettings.IOS_APP_STORE_ID)
		return "" if app_id.is_empty() else "https://apps.apple.com/app/id%s" % app_id

	if OS.get_name() == "Android":
		var package := MobileKitSettings.get_string(MobileKitSettings.ANDROID_PACKAGE)
		return "" if package.is_empty() else "https://play.google.com/store/apps/details?id=%s" % package

	return ""


## Android answers false when it ignored the call as a second tap on a sheet still open or
## opening (a JNI boolean reaches GDScript as an int, 0 or 1); iOS returns nothing (it ignores
## that tap on its own, with no sheet to report either way).
func _sheet_result(taken: Variant) -> Result:
	return Result.NONE if taken != null and not taken else Result.SHEET


func _on_failed(reason: String) -> void:
	share_failed.emit(reason)
