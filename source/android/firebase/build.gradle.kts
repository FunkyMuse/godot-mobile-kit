plugins {
    id("com.android.library")
}

android {
    namespace = "dev.funkymuse.godot.firebase"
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

    // 34.19.0, not the newer 35.x: Analytics 24 is compiled with Kotlin 2.4, which neither this
    // build (Kotlin 2.2) nor Godot 4.7's Android template (Kotlin 2.1) can read.
    // An AAR does not carry transitive deps to the consumer, so the addon's
    // export_plugin.gd re-declares these for the game's gradle build, as explicit versions
    // (an export plugin cannot use a BoM): the ones this BoM resolves, plus crashlytics-ndk
    // for the engine's native crashes. Keep them identical.
    implementation(platform("com.google.firebase:firebase-bom:34.19.0"))
    implementation("com.google.firebase:firebase-analytics")
    implementation("com.google.firebase:firebase-crashlytics")
}
