// Root build file. Versions live here so every helper module stays in lockstep
// with the Godot release the xcframework/AAR pair is built against.
plugins {
    id("com.android.library") version "9.2.1" apply false
}

extra["godotVersion"] = "4.7.0.stable"
extra["compileSdkVersion"] = 36
extra["minSdkVersion"] = 24
