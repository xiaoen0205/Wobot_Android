pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.0.1" apply false
    id("com.google.gms.google-services") version "4.6.0" apply false
    id("org.jetbrains.kotlin.android") version "2.3.20" apply false
}

include(":app")

// The pinned upstream Android plugin sends a String[] where the recognition
// service expects ArrayList<String>. Keep the focused Android fix version-bound.
val speechLock = file("../pubspec.lock").readLines()
    .dropWhile { it != "  speech_to_text:" }
    .drop(1)
    .takeWhile { it.startsWith("    ") }
val speechVersion = speechLock.firstOrNull { it.trim().startsWith("version:") }
    ?.substringAfter(":")?.trim()?.trim('"')
check(speechVersion == "7.6.0-beta.4") {
    "Review android/vendor/speech_to_text before changing speech_to_text versions."
}
project(":speech_to_text").projectDir = file("vendor/speech_to_text")
