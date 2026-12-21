plugins {
    id("com.android.library")
}

android {
    namespace = "dev.funkymuse.godot.share"
    compileSdk = rootProject.extra["compileSdkVersion"] as Int

    defaultConfig {
        minSdk = rootProject.extra["minSdkVersion"] as Int
        consumerProguardFiles("consumer-rules.pro")
    }

    buildTypes {
        getByName("release") {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlin {
        compilerOptions {
            jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        }
    }
}

dependencies {
    // Provided by the Godot Android template at runtime — never bundled.
    compileOnly("org.godotengine:godot:${rootProject.extra["godotVersion"]}")

    // FileProvider, for shared images. Compile-only: Godot's Android template already ships
    // androidx.core (through androidx.fragment), so there is no Maven coordinate to mirror in
    // export_plugin.gd.
    compileOnly("androidx.core:core:1.13.1")
}
