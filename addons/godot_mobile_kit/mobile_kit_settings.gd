class_name MobileKitSettings
extends RefCounted

## Store identifiers the kit needs at runtime.
##
## Godot keeps the package name and bundle id in export_presets.cfg, which is not
## readable from a running game, so they are mirrored into project settings here.
## The editor plugin seeds these entries; fill them in under Project Settings →
## Mobile Kit, or set them from code before the first call.

const IOS_BUNDLE_ID := "mobile_kit/ios/bundle_id"
const IOS_APP_STORE_ID := "mobile_kit/ios/app_store_id"
const IOS_STOREFRONT := "mobile_kit/ios/storefront_country"
const ANDROID_PACKAGE := "mobile_kit/android/package_name"

const DEFAULTS := {
	IOS_BUNDLE_ID: "",
	IOS_APP_STORE_ID: "",
	IOS_STOREFRONT: "",
	ANDROID_PACKAGE: "",
}


static func get_string(key: String) -> String:
	return String(ProjectSettings.get_setting(key, DEFAULTS.get(key, "")))


## Registers the settings so they show up in the editor. Idempotent.
static func register() -> void:
	for key in DEFAULTS:
		if ProjectSettings.has_setting(key):
			continue
		ProjectSettings.set_setting(key, DEFAULTS[key])
		ProjectSettings.set_initial_value(key, DEFAULTS[key])
		ProjectSettings.add_property_info({
			"name": key,
			"type": TYPE_STRING,
		})
