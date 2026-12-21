# Godot Mobile Kit

Native **in-app review**, **in-app update**, **local notifications**, the **share sheet**
and **Firebase Analytics + Crashlytics** for Godot 4.7 on Android and iOS, behind one GDScript API that
behaves the same on both platforms.

| Module | Android | iOS |
|---|---|---|
| `app_review` | Play In-App Review | StoreKit review prompt |
| `app_update` | Play In-App Update (flexible + immediate) | App Store version check |
| `local_notification` | AlarmManager + NotificationManager | UserNotifications |
| `firebase` | Firebase Analytics + Crashlytics (BoM 34.19.0) | Firebase 13.3.0 (static xcframeworks) |
| `share` | `ACTION_SEND` chooser | `UIActivityViewController` |

iOS has no in-app update API — nothing on the platform can install an update
from inside your app. There, `app_update` queries the App Store lookup endpoint
for the live version, compares it against the running build, and routes the
player to the store. Android gets the real Play flow and can install in place.

Every call degrades safely: in the editor, on desktop and in headless runs there
is no native bridge, so checks report "up to date" and prompts no-op instead of
erroring. You never need a platform branch in your game code.

## Install

Grab `godot_mobile_kit.zip` from the [latest release](https://github.com/FunkyMuse/godot-mobile-kit/releases)
and copy its contents into your project root:

```
addons/godot_mobile_kit/     # the GDScript API + export plugin
android/app_review/          # .aar (debug + release)
android/app_update/
android/local_notification/
android/firebase/
android/share/
ios/plugins/app_review/      # .xcframework + .gdip
ios/plugins/local_notification/
ios/plugins/firebase/        # the bridge + the Firebase xcframeworks it links
ios/plugins/share/
```

Then:

1. **Project → Project Settings → Plugins** → enable *Godot Mobile Kit*.
2. Fill in **Project Settings → Mobile Kit** — these mirror values that live in
   `export_presets.cfg`, which a running game cannot read:
   - `mobile_kit/ios/bundle_id` — required for the iOS update check
   - `mobile_kit/ios/app_store_id` — the numeric App Store id, for store links
   - `mobile_kit/ios/storefront_country` — optional; **set it if you do not ship
     in the US**, or the lookup returns nothing
   - `mobile_kit/android/package_name`
3. Android needs the **gradle custom build** (Project → Install Android Build
   Template). Per-module toggles live in the Android export preset options.
4. iOS: tick each plugin in the iOS export preset (`plugins/GodotAppReview`,
   `plugins/GodotLocalNotification`, `plugins/GodotFirebase`, `plugins/GodotShare` in
   `export_presets.cfg`). An unticked plugin is
   not linked and its calls silently no-op — the export does not fail.

Add the nodes as autoloads (`app_review.gd`, `app_update.gd`, `local_notification.gd`,
`firebase.gd`, `share.gd`), or instance
them yourself as the [sample](scripts/Main.gd) does.

The GDScript classes are `MobileKitAppReview`, `MobileKitAppUpdate`,
`MobileKitLocalNotification`, `MobileKitFirebase` and `MobileKitShare`. The native plugins
keep their `Godot…` names (the iOS preset ticks above, the Android plugin names). The two
must differ: on a device each native plugin registers an engine singleton under its name,
and that singleton hides a GDScript class of the same name, so `GodotShare.new()` would
call the singleton and fail. Before 0.3.0 the classes had the `Godot…` names too; rename
them in your code when you upgrade.

## In-app review

```gdscript
AppReview.request_review()
```

That is the whole API. Read this before you call it:

> **Both stores forbid putting this behind a button**, and forbid asking a
> question first. Apple's guideline 1.1.7 disallows custom review prompts; Play's
> design rules disallow a CTA that triggers the API, because the quota may
> swallow it and leave you with a dead button. Call it silently at a natural high
> point — after a win, a milestone, a good session.

Neither platform tells you whether the prompt appeared. Apple shows it at most 3
times per year per user; Play has its own quota. `review_flow_completed` means
*the OS was asked*, not *the user saw it*. Never gate UI on it.

For a user-facing entry point use `AppReview.open_store_page()`, a plain store
link — that is always allowed.

```gdscript
AppReview.review_flow_completed.connect(func(): print("asked"))
AppReview.review_flow_failed.connect(func(reason): print("failed: ", reason))
```

## In-app update

```gdscript
AppUpdate.update_check_completed.connect(_on_update)
AppUpdate.check_for_update()

func _on_update(info: Dictionary) -> void:
	if not info["available"]:
		return
	# Android: installs in-app. iOS: opens the store listing.
	AppUpdate.start_flexible_update()
```

The check always reports through `update_check_completed` — branch on
`available`, not on the signal firing. The payload is identical on both
platforms; fields a platform cannot supply are zero/empty rather than missing:

| Key | Notes |
|---|---|
| `available` | the only field worth branching on |
| `version_name` | `""` on Android — Play exposes no version name |
| `version_code` | `0` on iOS — the lookup has no build numbers |
| `release_notes` | `""` on Android — Play exposes none |
| `store_url` | |
| `priority` | `0..5`, Android only |
| `staleness_days` | `-1` when unknown |
| `total_bytes` | `0` on iOS |
| `immediate_allowed` / `flexible_allowed` | Android only |

**Flexible** downloads in the background; wait for `update_state_changed` to
report `MobileKitAppUpdate.Status.DOWNLOADED`, then call `complete_flexible_update()`
to restart and install. **Immediate** hands the screen to Play, which installs
and restarts the app itself. On iOS both open the store listing.

Check **at most once a day and cache the result**: Apple's lookup endpoint is
rate limited (~20 requests/minute, then HTTP 429) and edge-cached for hours, so a
freshly published version can take a while to appear. Do not treat it as
instantly authoritative after a release, and keep the nudge dismissible — you
cannot install the update for the player, so a hard blocking wall on iOS is both
user-hostile and a review risk.

## Local notifications

One-shot notifications the phone delivers even when the game is closed; no server,
no push token. Each is keyed by an int id, and scheduling an id again replaces it.

```gdscript
var notes := MobileKitLocalNotification.new()
add_child(notes)
notes.configure_channel("Reminders", "Daily challenge reminders")  # Android only
notes.permission_result.connect(func(granted): print("allowed: ", granted))
notes.request_permission()
notes.schedule(1, "Today's challenge is ready", "Come back and play.", 24 * 3600)
# or at a wall-clock time, which a daylight-saving change does not shift:
notes.schedule_at_local(2, "Today's challenge is ready", "Come back and play.",
		{year = 2027, month = 3, day = 28, hour = 9, minute = 0})
notes.cancel(1)
```

- **A repeating reminder is the game re-scheduling.** Schedule the next few days on
  every launch and cancel the rest; once the player stops opening the game the
  reminders run out on their own instead of nagging forever.
- **Ask at a moment that explains itself.** iOS shows its prompt once per install,
  Android 13+ at most twice. After that, `check_permission()` reports `DENIED` and only
  `open_settings()` helps. On Android a first "no", or a prompt closed with Back, still
  reads `UNKNOWN`: the prompt can show again.
- **Re-check on resume.** Neither OS restarts the game when the player allows
  notifications in Settings. Call `check_permission()` on
  `NOTIFICATION_APPLICATION_RESUMED`, or a player sent there comes back to a stale answer.
- **To re-plan, cancel your ids one by one** (`cancel(id)`), then schedule. On iOS
  `cancel_all()` must look up what is pending first, so it finishes later. It skips any id
  scheduled after it was called, but `cancel(id)` takes effect at once.
- Android delivery is inexact (`setAndAllowWhileIdle`): a few minutes late is normal,
  and it needs no exact-alarm permission. A reboot wipes alarms; a boot receiver
  re-arms the ones still ahead and drops any that came due while the phone was off.
- Android's status-bar icon is the AAR's `godot_kit_notification` drawable (a white
  mask — a full-colour icon would show as a white square).
- A notification that comes due while the game is in the foreground is not shown on
  iOS (no presentation delegate). That is deliberate for reminders.

## Share sheet

Hands text, or a picture with a caption, to the system share sheet (Instagram, Messages,
WhatsApp, mail…). No runtime permissions, no store-console setup.

```gdscript
var share := MobileKitShare.new()
add_child(share)
share.share_failed.connect(func(reason): print("sheet failed: ", reason))

var text := "I reached floor 12! %s" % share.store_listing_url()
match share.share_text(text, "My game"):
    MobileKitShare.Result.SHEET:     pass                       # the sheet is opening
    MobileKitShare.Result.CLIPBOARD: show_toast("Copied")       # editor / desktop / web
    MobileKitShare.Result.NONE:      pass                       # nothing could take it, or a sheet is already up
```

- Neither platform says whether anything was sent: Android's chooser reports nothing, and
  iOS would only name the activity picked. So there is no "shared" signal, and
  `share_failed` means the sheet could not open at all: `no_activity` / `no_view_controller`,
  `no_file` (`share_image` could not read the picture), `busy` (iOS: the screen was still
  closing something), or a platform error. Copy the text there if you want a fallback.
- `share_image(path, text, subject)` sends a picture (a `user://` or absolute path; PNG reads
  everywhere) with `text` as its caption. Picture apps such as Instagram drop the caption, so
  put anything that must travel (your game's name) in the picture. Android copies the file into
  the app's cache and hands it over through the plugin's own FileProvider (authority
  `<package>.godotshare.fileprovider`). iOS offers "Save Image", which needs a Photos purpose
  string: the plugin adds `NSPhotoLibraryAddUsageDescription`, worded by the export option
  `plugins_plist/NSPhotoLibraryAddUsageDescription`.
- A second call while a sheet is opening or open is ignored, so a double tap never stacks two
  sheets. On Android the guard lifts when the game is back from the chooser (or 5 s after a
  launch that never showed one), and the ignored call returns `NONE`; on iOS it holds while the
  sheet is on screen.
- Android hands over a fresh copy of the picture per share and keeps copies for an hour, so an
  app still reading an earlier share (a draft, a slow upload) finds its file.
- `subject` is the email subject where the target app uses one, and the sheet's title on
  Android.
- `store_listing_url()` is this device's store page (App Store on iOS, Play on Android)
  from the Mobile Kit settings, or `""` elsewhere or when unset.
- On iPad the sheet is a popover anchored to the middle of the screen.

## Firebase (Analytics + Crashlytics)

Your game's events go to Firebase Analytics. Its own errors become Crashlytics non-fatal
reports, with script frames as the stack. Native crashes are caught by the SDK itself,
including the engine's C++ ones on Android (`firebase-crashlytics-ndk`).

```gdscript
var fb := MobileKitFirebase.new()
add_child(fb)
if fb.is_configured():
	fb.log_event("level_end", {level = 3, won = true})
	fb.set_user_property("skin", "ink")
	fb.set_custom_key("level", "3")           # shown on later crash reports
	fb.log("boss spawned")                    # breadcrumb
	fb.record_error("player.gd:42", "health went negative",
			PackedStringArray(["res://player.gd:42 in take_hit"]))
```

**Both services ship off.** Nothing is collected or sent until your game turns each one on,
once it knows the player allows it (and off when they say no). Each SDK remembers the answer:

```gdscript
fb.set_crash_reporting_enabled(not player_opted_out)
# Where GDPR applies, gate Analytics on the player's consent. Once Google's UMP form has
# finished (or reported that no consent is needed), get_tcf_purpose_consent(1) (store
# information on the device) reads their answer: 1 granted, 0 refused, -1 no GDPR answer on
# the device. Read it only then: before the form runs, an EEA device also reads -1.
fb.set_analytics_enabled(not player_opted_out and fb.get_tcf_purpose_consent(1) != 0)
```

Firebase starts from **your** project's config file, so it takes three steps the kit
cannot do for you:

1. **iOS:** put `GoogleService-Info.plist` in the project and point the iOS preset's
   `mobile_kit/firebase_config_ios` option at it (default `res://GoogleService-Info.plist`).
   The export plugin copies it into the app bundle. Tick `plugins/GodotFirebase`.
2. **Android:** set `mobile_kit/enable_firebase` in the Android preset (it is off by default).
   Then, in the gradle build (`android/build`), apply the `com.google.gms.google-services`
   (4.6.0) and `com.google.firebase.crashlytics` (3.0.8) gradle plugins and put
   `google-services.json` beside `build.gradle`. `android/build` is regenerated whenever
   the build template is reinstalled, so script this step rather than edit it by hand.
3. Upload dSYMs on iOS (`ios/plugins/firebase/upload-symbols`, or fastlane's
   `upload_symbols_to_crashlytics`), or iOS crash stacks stay as addresses.

Without the config file, `is_configured()` is false and every call no-ops; on iOS a malformed
`GoogleService-Info.plist` also leaves Firebase off rather than crashing. A half setup can
still crash at launch: on Android, applying google-services without the Crashlytics gradle
plugin makes Crashlytics throw "The Crashlytics build ID is missing". Apply both or neither.

- **No ads involved.** Android never collects the advertising id
  (`google_analytics_adid_collection_enabled=false`). iOS leaves out
  `GoogleAppMeasurementIdentitySupport`, so no tracking prompt is needed. The three ad
  consent signals (`ad_storage`, `ad_user_data`, `ad_personalization`) start denied on both.
  If your game shows ads, run your ads SDK's consent flow; it does not touch this.
- Firebase Analytics' Android library still merges the `AD_ID` (and Ad Services) permissions
  into your manifest. A game without ads that wants to declare "no advertising id" on Play
  removes them in its own manifest with `tools:node="remove"`.
- Crashlytics applies a collection change only at the next launch. The bridge therefore stops
  the game's own reports (`record_error`, `log`, `set_custom_key`) the moment it is turned
  off, and drops what Crashlytics kept at the next launch.
- **Why BoM 34.19.0, not 35.x:** Analytics 24 (BoM 35) is compiled with Kotlin 2.4 metadata,
  which Godot 4.7's gradle template (Kotlin 2.1) cannot read.
- `log_event` follows Firebase's rules: names are letters, digits and underscores, at most 40
  characters; string values are cut at 100 characters; bools are sent as 0/1.
- On iOS the Firebase xcframeworks are static. The `.gdip` links them with `-ObjC` and embeds them, so
  their privacy manifests reach the app.
- Godot copies plugin frameworks into the exported Xcode project without their symlinks, which
  breaks Google's signature on them ("The signature cannot be verified"). The export plugin puts
  the symlinks back before Xcode builds. That hook runs only in a macOS editor, so export iOS
  projects from a Mac.

## Building from source

Requires macOS, Xcode, `xcodegen`, `scons`, and JDK 17. The first Apple build also downloads
the Firebase iOS SDK (`make fetch-firebase-ios`, a ~370 MB zip; only Analytics and Crashlytics,
~120 MB, are kept) into `build/firebase-ios/`.

```bash
make build-android        # -> android/<module>/<module>.{debug,release}.aar
make build-apple          # -> ios/plugins/<module>/*.xcframework + .gdip
make build-all
make package              # -> godot_mobile_kit.zip
```

The iOS plugins compile against Godot's engine headers, so the first Apple build
clones Godot and runs `scons platform=ios` to generate them — slow, and cached in
CI per Godot version. Local Android builds need `source/android/local.properties`
containing `sdk.dir=/path/to/Android/sdk`.

Pushing a tag builds everything and attaches the zip to a GitHub release.

### Adding a module

1. A folder under `source/android/<name>` and/or `source/ios/<name>`.
2. `include(":<name>")` in `source/android/settings.gradle.kts`.
3. `<name>` in the Makefile's `ANDROID_MODULES` / `APPLE_MODULES` (Apple modules
   also need `APPLE_PRODUCT_<name>`).
4. A toggle in `addons/godot_mobile_kit/export_plugin.gd`.

Some values are deliberately duplicated and must be changed in pairs: Play Core
dependency coordinates (an AAR carries no transitive dependencies, so they appear
in both `build.gradle.kts` and `export_plugin.gd`), and the update status ints
(`STATUS_*` in `AppUpdatePlugin.kt`, `Status` in `app_update.gd`), and the
notification permission ints (`STATUS_*` in `LocalNotificationPlugin.kt` and
`godot_local_notification.mm`, `Status` in `local_notification.gd`), and the Firebase
library versions (`source/android/firebase/build.gradle.kts` and `FIREBASE_DEPENDENCIES` in
`export_plugin.gd`).

## Known limitations

- `AppStore.requestReview(in:)` is Swift-only and unreachable from Objective-C++,
  so the iOS plugin uses `SKStoreReviewController.requestReviewInScene:`,
  deprecated as of iOS 18 but still functional. Replacing it means adding a Swift
  target and bridging via the generated `-Swift.h`.
- Godot iOS plugins are built against a specific engine version; a Godot upgrade
  means rebuilding the xcframework.
- `OS.shell_open` on iOS has an [open upstream bug](https://github.com/godotengine/godot/issues/87544) —
  verify store links on a real device.

## License

MIT
