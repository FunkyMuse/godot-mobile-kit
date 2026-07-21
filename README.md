# Godot Mobile Kit

Native **in-app review** and **in-app update** for Godot 4.7 on Android and iOS,
behind one GDScript API that behaves the same on both platforms.

| Module | Android | iOS |
|---|---|---|
| `app_review` | Play In-App Review | StoreKit review prompt |
| `app_update` | Play In-App Update (flexible + immediate) | App Store version check |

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
ios/plugins/app_review/      # .xcframework + .gdip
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
4. iOS: tick the plugin in the iOS export preset.

Add the two nodes as autoloads (`app_review.gd`, `app_update.gd`), or instance
them yourself as the [sample](scripts/Main.gd) does.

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
report `GodotAppUpdate.Status.DOWNLOADED`, then call `complete_flexible_update()`
to restart and install. **Immediate** hands the screen to Play, which installs
and restarts the app itself. On iOS both open the store listing.

Check **at most once a day and cache the result**: Apple's lookup endpoint is
rate limited (~20 requests/minute, then HTTP 429) and edge-cached for hours, so a
freshly published version can take a while to appear. Do not treat it as
instantly authoritative after a release, and keep the nudge dismissible — you
cannot install the update for the player, so a hard blocking wall on iOS is both
user-hostile and a review risk.

## Building from source

Requires macOS, Xcode, `xcodegen`, `scons`, and JDK 17.

```bash
make build-android        # -> android/<module>/<module>.{debug,release}.aar
make build-apple          # -> ios/plugins/<module>/*.xcframework + .gdip
make build-all
make package              # -> godot_mobile_kit.zip
```

The iOS plugins compile against Godot's engine headers, so the first Apple build
clones Godot and runs `scons platform=ios` to generate them — slow, and cached in
CI on the `Makefile` hash. Local Android builds need `source/android/local.properties`
containing `sdk.dir=/path/to/Android/sdk`.

Pushing a tag builds everything and attaches the zip to a GitHub release.

### Adding a module

1. A folder under `source/android/<name>` and/or `source/ios/<name>`.
2. `include(":<name>")` in `source/android/settings.gradle.kts`.
3. `<name>` in the Makefile's `ANDROID_MODULES` / `APPLE_MODULES` (Apple modules
   also need `APPLE_PRODUCT_<name>`).
4. A toggle in `addons/godot_mobile_kit/export_plugin.gd`.

Two things are deliberately duplicated and must be changed in pairs: Play Core
dependency coordinates (an AAR carries no transitive dependencies, so they appear
in both `build.gradle.kts` and `export_plugin.gd`), and the update status ints
(`STATUS_*` in `AppUpdatePlugin.kt`, `Status` in `app_update.gd`).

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
