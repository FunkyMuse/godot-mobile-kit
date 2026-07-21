plugins {
    id("com.android.library")
}

android {
    namespace = "dev.funkymuse.godot.appreview"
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

    // An AAR does not carry transitive deps to the consumer, so the addon's
    // export_plugin.gd re-declares this coordinate for the game's gradle build.
    // Keep the version here and there identical.
    implementation("com.google.android.play:review:2.0.2")
}
