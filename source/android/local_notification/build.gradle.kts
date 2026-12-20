plugins {
    id("com.android.library")
}

android {
    namespace = "dev.funkymuse.godot.localnotification"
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

    // Nothing else on purpose: notifications, alarms and the permission prompt are all
    // framework APIs, so the addon has no extra Maven coordinate to mirror for this module.
}
