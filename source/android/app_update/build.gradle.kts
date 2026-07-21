plugins {
    id("com.android.library")
}

android {
    namespace = "dev.funkymuse.godot.appupdate"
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

    // Mirrored in the addon's export_plugin.gd — see the note in app_review.
    implementation("com.google.android.play:app-update:2.1.0")
}
