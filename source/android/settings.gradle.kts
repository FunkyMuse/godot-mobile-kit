pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
plugins {
    id("org.gradle.toolchains.foojay-resolver-convention") version "0.10.0"
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "godot-mobile-kit"

// One gradle build, one module per helper. Adding a helper = a new folder + a
// line here; the Makefile's MODULES list and the addon's export toggles follow.
include(":app_review")
include(":app_update")
include(":local_notification")
include(":firebase")
include(":share")
