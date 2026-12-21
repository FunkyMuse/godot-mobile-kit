.PHONY: help clean clean-godot setup-godot build-godot-headers build-apple build-android build-all package fetch-firebase-ios bundle-firebase-ios

# ============================================================================
# Directory Configuration (based on ROOT_DIR)
# ============================================================================
ROOT_DIR := $(shell pwd)

GODOT_DIR          = $(ROOT_DIR)/godot
SOURCE_DIR         = $(ROOT_DIR)/source
IOS_SOURCE_DIR     = $(SOURCE_DIR)/ios
ANDROID_SOURCE_DIR = $(SOURCE_DIR)/android

IOS_PLUGINS_DIR    = $(ROOT_DIR)/ios/plugins
ANDROID_OUTPUT_DIR = $(ROOT_DIR)/android

# ============================================================================
# Module Configuration
#
# Adding a helper means: a folder under source/, a line in
# source/android/settings.gradle.kts, and an entry below. Apple modules also
# need their product name (the `name:` in project.yml) because xcodegen and
# xcodebuild key off it.
# ============================================================================
ANDROID_MODULES = app_review app_update local_notification firebase share

APPLE_MODULES   = app_review local_notification firebase share
APPLE_PRODUCT_app_review = GodotAppReview
APPLE_PRODUCT_local_notification = GodotLocalNotification
APPLE_PRODUCT_firebase = GodotFirebase
APPLE_PRODUCT_share = GodotShare

# Firebase's iOS SDK ships as one zip of static xcframeworks. The firebase module compiles
# against its headers and the game links the frameworks below, copied beside the plugin.
# Keep the version in step with the Android BoM in source/android/firebase/build.gradle.kts.
# Exported: source/ios/firebase/project.yml reads it (xcodegen expands environment variables).
export FIREBASE_IOS_VERSION = 13.3.0
FIREBASE_SDK_DIR = $(ROOT_DIR)/build/firebase-ios/$(FIREBASE_IOS_VERSION)
# Analytics + Crashlytics, per the zip's METADATA.md, minus GoogleAppMeasurementIdentitySupport
# (the advertising id). Must match the `embedded` list in source/ios/firebase/firebase.gdip.
FIREBASE_IOS_FRAMEWORKS = \
	FirebaseAnalytics/FBLPromises FirebaseAnalytics/FirebaseAnalytics FirebaseAnalytics/FirebaseCore \
	FirebaseAnalytics/FirebaseCoreInternal FirebaseAnalytics/FirebaseInstallations \
	FirebaseAnalytics/GoogleAdsOnDeviceConversion FirebaseAnalytics/GoogleAppMeasurement \
	FirebaseAnalytics/GoogleUtilities FirebaseAnalytics/nanopb \
	FirebaseCrashlytics/FirebaseCoreExtension FirebaseCrashlytics/FirebaseCrashlytics \
	FirebaseCrashlytics/FirebaseRemoteConfigInterop FirebaseCrashlytics/FirebaseSessions \
	FirebaseCrashlytics/GoogleDataTransport

# ============================================================================
# Build Configuration
# ============================================================================
BUILD_CONFIGS   = Debug Release
APPLE_SDK_ARCHS = iphoneos/arm64 iphonesimulator/arm64 iphonesimulator/x86_64

GODOT_VERSION = 4.7-stable
GODOT_REPO    = https://github.com/godotengine/godot.git

PACKAGE_NAME  = godot_mobile_kit

# ============================================================================
# Help
# ============================================================================

help:
	@echo "Godot Mobile Kit Build System"
	@echo "============================="
	@echo ""
	@echo "Android modules: $(ANDROID_MODULES)"
	@echo "Apple modules:   $(APPLE_MODULES)"
	@echo ""
	@echo "Available targets:"
	@echo "  setup-godot         - Clone/update Godot source (needed for iOS headers)"
	@echo "  build-godot-headers - Generate Godot headers (needed to compile iOS plugins)"
	@echo "  build-apple         - Build all iOS plugins (xcframework + .gdip)"
	@echo "  build-android       - Build all Android plugins (.aar)"
	@echo "  build-all           - Build everything"
	@echo "  package             - Create distribution package ($(PACKAGE_NAME).zip)"
	@echo "  clean               - Clean build artifacts"
	@echo "  clean-godot         - Remove Godot source"

# ============================================================================
# Godot Setup
# ============================================================================

setup-godot:
	@echo "====================================================================="
	@echo "Setting up Godot source code ($(GODOT_VERSION))..."
	@echo "====================================================================="
	@if [ -d "$(GODOT_DIR)" ]; then \
		echo "→ Godot directory already exists"; \
		cd $(GODOT_DIR) && \
		git fetch origin && \
		git checkout $(GODOT_VERSION) && \
		git pull origin $(GODOT_VERSION); \
		echo "  ✓ Godot updated to $(GODOT_VERSION)"; \
	else \
		echo "→ Cloning Godot repository..."; \
		git clone --depth 1 --branch $(GODOT_VERSION) $(GODOT_REPO) $(GODOT_DIR) && \
		echo "  ✓ Godot $(GODOT_VERSION) cloned"; \
	fi

# The iOS plugins compile against Godot's engine headers, so the engine has to
# be built once to generate them. This is the slow step — cache godot/ in CI.
build-godot-headers: setup-godot
	@echo "====================================================================="
	@echo "Building Godot headers..."
	@echo "====================================================================="
	@cd $(GODOT_DIR) && scons platform=ios target=template_release
	@echo "  ✓ Godot headers generated"

# ============================================================================
# Apple (iOS)
# ============================================================================

# One set of rules per Apple module. $(1) = module dir, $(2) = product name.
define APPLE_MODULE_RULES

.PHONY: setup-apple-$(1) build-apple-$(1)

setup-apple-$(1): setup-godot
	@echo "→ Generating Xcode project for $(1) ($(2))..."
	@(cd $(IOS_SOURCE_DIR)/$(1) && \
		rm -rf build && mkdir -p build && \
		touch build/.gdignore && \
		xcodegen generate -s project.yml -p build/)

build-apple-$(1): setup-apple-$(1)
	@echo "→ Building $(1) ($(2))..."
	@(cd $(IOS_SOURCE_DIR)/$(1) && \
		rm -rf $(IOS_PLUGINS_DIR)/$(1) && \
		mkdir -p $(IOS_PLUGINS_DIR)/$(1) && \
		for config in $(BUILD_CONFIGS); do \
			config_lower=$$$$(echo $$$$config | tr '[:upper:]' '[:lower:]'); \
			echo "  • Building $$$$config configuration..."; \
			xcodebuild clean -project build/$(2).xcodeproj -scheme $(2) -configuration $$$$config && \
			for sdk_arch in $(APPLE_SDK_ARCHS); do \
				sdk=$$$$(echo $$$$sdk_arch | cut -d/ -f1); \
				arch=$$$$(echo $$$$sdk_arch | cut -d/ -f2); \
				echo "    - $$$$config for $$$$sdk ($$$$arch)..." && \
				xcodebuild \
					-project build/$(2).xcodeproj \
					-scheme $(2) \
					-sdk $$$$sdk \
					-arch $$$$arch \
					-configuration $$$$config \
					SKIP_INSTALL=NO \
					BUILD_LIBRARY_FOR_DISTRIBUTION=YES \
					CODE_SIGNING_ALLOWED=NO \
					CODE_SIGNING_REQUIRED=NO || exit 1; \
			done && \
			echo "    - Creating universal simulator library..." && \
			mkdir -p build/bin/$$$$config_lower-simulator && \
			lipo -create \
				build/bin/$$$$config_lower-iphonesimulator-arm64/lib$(2).a \
				build/bin/$$$$config_lower-iphonesimulator-x86_64/lib$(2).a \
				-output build/bin/$$$$config_lower-simulator/lib$(2).a && \
			cp -r build/bin/$$$$config_lower-iphonesimulator-arm64/include build/bin/$$$$config_lower-simulator && \
			echo "    - Creating $$$$config XCFramework..." && \
			xcodebuild -create-xcframework \
				-library build/bin/$$$$config_lower-iphoneos-arm64/lib$(2).a \
				-headers build/bin/$$$$config_lower-iphoneos-arm64/include \
				-library build/bin/$$$$config_lower-simulator/lib$(2).a \
				-headers build/bin/$$$$config_lower-simulator/include \
				-output $(IOS_PLUGINS_DIR)/$(1)/$(2).$$$$config_lower.xcframework; \
		done && \
		rm -rf bin build && \
		cp $(1).gdip $(IOS_PLUGINS_DIR)/$(1)/ && \
		echo "  ✓ $(1) built (Debug + Release)")

endef

$(foreach mod,$(APPLE_MODULES),$(eval $(call APPLE_MODULE_RULES,$(mod),$(APPLE_PRODUCT_$(mod)))))

# Download the pinned Firebase iOS SDK once per version, into its own folder, and unpack only
# the two products the module uses (~120 MB of the ~1.6 GB unpacked zip, which CI caches).
fetch-firebase-ios:
	@if [ ! -f $(FIREBASE_SDK_DIR)/Firebase/METADATA.md ]; then \
		echo "→ Fetching Firebase iOS SDK $(FIREBASE_IOS_VERSION)..." && \
		mkdir -p $(FIREBASE_SDK_DIR) && \
		curl -fsSL -o $(FIREBASE_SDK_DIR)/Firebase.zip \
			https://github.com/firebase/firebase-ios-sdk/releases/download/$(FIREBASE_IOS_VERSION)/Firebase.zip && \
		unzip -q -o $(FIREBASE_SDK_DIR)/Firebase.zip 'Firebase/FirebaseAnalytics/*' \
			'Firebase/FirebaseCrashlytics/*' 'Firebase/METADATA.md' -d $(FIREBASE_SDK_DIR) && \
		rm -f $(FIREBASE_SDK_DIR)/Firebase.zip; \
	fi
	@echo "  ✓ Firebase iOS SDK $(FIREBASE_IOS_VERSION)"

setup-apple-firebase: fetch-firebase-ios

# The game links these, so they ship beside the plugin. cp -RP keeps the frameworks' symlinks,
# which their code signature covers. upload-symbols is Crashlytics' dSYM uploader for game CI.
bundle-firebase-ios: build-apple-firebase
	@for fw in $(FIREBASE_IOS_FRAMEWORKS); do \
		cp -RP $(FIREBASE_SDK_DIR)/Firebase/$$fw.xcframework $(IOS_PLUGINS_DIR)/firebase/ || exit 1; \
	done
	@cp $(FIREBASE_SDK_DIR)/Firebase/FirebaseCrashlytics/upload-symbols $(IOS_PLUGINS_DIR)/firebase/
	@echo "  ✓ Firebase frameworks bundled with the firebase plugin"

build-apple: $(addprefix build-apple-,$(APPLE_MODULES)) bundle-firebase-ios
	@echo "====================================================================="
	@echo "✓ All Apple modules built!"
	@echo "====================================================================="

# ============================================================================
# Android
# ============================================================================

build-android:
	@echo "====================================================================="
	@echo "Building Android modules: $(ANDROID_MODULES)"
	@echo "====================================================================="
	@(cd $(ANDROID_SOURCE_DIR) && \
		./gradlew $(foreach mod,$(ANDROID_MODULES),:$(mod):assembleDebug :$(mod):assembleRelease))
	@for mod in $(ANDROID_MODULES); do \
		echo "  • Collecting $$mod AARs..."; \
		rm -rf $(ANDROID_OUTPUT_DIR)/$$mod; \
		mkdir -p $(ANDROID_OUTPUT_DIR)/$$mod; \
		cp $(ANDROID_SOURCE_DIR)/$$mod/build/outputs/aar/*-debug.aar   $(ANDROID_OUTPUT_DIR)/$$mod/$$mod.debug.aar; \
		cp $(ANDROID_SOURCE_DIR)/$$mod/build/outputs/aar/*-release.aar $(ANDROID_OUTPUT_DIR)/$$mod/$$mod.release.aar; \
		touch $(ANDROID_OUTPUT_DIR)/$$mod/.gdignore; \
	done
	@echo "====================================================================="
	@echo "✓ Android modules built!"
	@echo "====================================================================="
	@ls -lh $(ANDROID_OUTPUT_DIR)/*/*.aar 2>/dev/null || echo "  (No AARs found)"

# ============================================================================
# Combined
# ============================================================================

build-all: build-android build-apple
	@echo "✓✓✓ ALL MODULES BUILT ✓✓✓"

package:
	@echo "→ Creating package..."
	@rm -rf $(PACKAGE_NAME) $(PACKAGE_NAME).zip
	@mkdir -p $(PACKAGE_NAME)
	@cp -a addons $(PACKAGE_NAME)/
	@if [ -d ios ]; then cp -a ios $(PACKAGE_NAME)/; fi
	@if [ -d android ]; then mkdir -p $(PACKAGE_NAME)/android && cp -a android/* $(PACKAGE_NAME)/android/; fi
	@zip -ry $(PACKAGE_NAME).zip $(PACKAGE_NAME) > /dev/null
	@rm -rf $(PACKAGE_NAME)
	@echo "✓ Package created: $(PACKAGE_NAME).zip"

# ============================================================================
# Clean
# ============================================================================

clean:
	@echo "→ Cleaning build artifacts..."
	@rm -rf $(IOS_PLUGINS_DIR)
	@for mod in $(APPLE_MODULES); do rm -rf $(IOS_SOURCE_DIR)/$$mod/build $(IOS_SOURCE_DIR)/$$mod/bin; done
	@rm -rf $(ANDROID_OUTPUT_DIR)
	@if [ -d "$(ANDROID_SOURCE_DIR)" ]; then (cd $(ANDROID_SOURCE_DIR) && ./gradlew clean); fi
	@echo "✓ Clean complete"

clean-godot:
	@rm -rf $(GODOT_DIR)
	@echo "✓ Godot source removed"
