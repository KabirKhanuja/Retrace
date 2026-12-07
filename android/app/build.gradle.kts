import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val localProps = Properties().apply {
    val f = rootProject.file("local.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

android {
    namespace = "in.kabirkhanuja.lifecache"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "in.kabirkhanuja.lifecache"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Google Maps key stays out of git: put MAPS_API_KEY=... in android/local.properties.
        // The submitted build uses a separate key (pass -PdemoKey) so testing never spends the judges' quota.
        val geminiVar = if (project.hasProperty("demoKey")) "GEMINI_API_KEY_DEMO" else "GEMINI_API_KEY"
        manifestPlaceholders["geminiApiKey"] = localProps.getProperty(geminiVar) ?: (System.getenv(geminiVar) ?: "")
        manifestPlaceholders["mapsApiKey"] = localProps.getProperty("MAPS_API_KEY") ?: (System.getenv("MAPS_API_KEY") ?: "")
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
