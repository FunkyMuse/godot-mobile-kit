extends Control

## Sample harness for Godot Mobile Kit.
##
## The UI is built in code so the scene file stays a bare Control — nothing here
## is required by the kit itself, it is just a place to poke each call and watch
## the signals come back on a device.

var _review: MobileKitAppReview
var _update: MobileKitAppUpdate
var _share: MobileKitShare
var _log: RichTextLabel


func _ready() -> void:
	_review = MobileKitAppReview.new()
	_review.name = "AppReview"
	add_child(_review)
	_review.review_flow_completed.connect(_on_review_completed)
	_review.review_flow_failed.connect(_on_review_failed)

	_update = MobileKitAppUpdate.new()
	_update.name = "AppUpdate"
	add_child(_update)
	_update.update_check_completed.connect(_on_update_check_completed)
	_update.update_check_failed.connect(_on_update_check_failed)
	_update.update_state_changed.connect(_on_update_state_changed)
	_update.update_flow_result.connect(_on_update_flow_result)
	_update.update_flow_failed.connect(_on_update_flow_failed)

	_share = MobileKitShare.new()
	_share.name = "Share"
	add_child(_share)
	_share.share_failed.connect(func(reason: String): _write("share_failed: %s" % reason))

	_build_ui()

	_write("Platform: %s" % OS.get_name())
	_write("Version: %s" % ProjectSettings.get_setting("application/config/version", "?"))
	_write("Review bridge: %s" % ("native" if _review.is_native_available() else "none"))
	_write("Update bridge: %s" % ("native" if _update.is_native_available() else "none (store lookup)"))
	_write("Share bridge: %s" % ("native" if _share.is_native_available() else "none (clipboard)"))


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	var buttons := {
		"prepare_review()": func(): _review.prepare_review(),
		"request_review()": func(): _review.request_review(),
		"open review page": func(): _write("shell_open -> %d" % _review.open_store_page()),
		"check_for_update()": func(): _update.check_for_update(),
		"start_flexible_update()": func(): _update.start_flexible_update(),
		"start_immediate_update()": func(): _update.start_immediate_update(),
		"complete_flexible_update()": func(): _update.complete_flexible_update(),
		"share_text()": func(): _write("share_text -> %s" % MobileKitShare.Result.keys()[
			_share.share_text("Godot Mobile Kit sample %s" % _share.store_listing_url(), "Godot Mobile Kit")]),
		"share_image()": func(): _share_screenshot(),
		"clear log": func(): _log.text = "",
	}

	for label in buttons:
		var button := Button.new()
		button.text = label
		button.custom_minimum_size = Vector2(0, 48)
		button.pressed.connect(buttons[label])
		root.add_child(button)

	_log = RichTextLabel.new()
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.scroll_following = true
	root.add_child(_log)


func _share_screenshot() -> void:
	const PATH := "user://sample_share.png"
	get_viewport().get_texture().get_image().save_png(PATH)
	_write("share_image -> %s" % MobileKitShare.Result.keys()[
		_share.share_image(PATH, "Godot Mobile Kit sample", "Godot Mobile Kit")])


func _write(message: String) -> void:
	_log.append_text(message + "\n")
	print(message)


func _dump(dict: Dictionary) -> String:
	var lines: PackedStringArray = []
	for key in dict:
		lines.append("    %s: %s" % [key, dict[key]])
	return "\n".join(lines)


func _on_review_completed() -> void:
	_write("review_flow_completed (asked the OS — may not have been shown)")


func _on_review_failed(reason: String) -> void:
	_write("review_flow_failed: %s" % reason)


func _on_update_check_completed(info: Dictionary) -> void:
	_write("update_check_completed:\n%s" % _dump(info))
	if info["available"]:
		_write("  -> update available: %s" % info["version_name"])


func _on_update_check_failed(reason: String) -> void:
	_write("update_check_failed: %s" % reason)


func _on_update_state_changed(state: Dictionary) -> void:
	_write("update_state_changed:\n%s" % _dump(state))
	if state["status"] == MobileKitAppUpdate.Status.DOWNLOADED:
		_write("  -> ready, call complete_flexible_update()")


func _on_update_flow_result(result_code: int) -> void:
	_write("update_flow_result: %d" % result_code)


func _on_update_flow_failed(reason: String) -> void:
	_write("update_flow_failed: %s" % reason)
