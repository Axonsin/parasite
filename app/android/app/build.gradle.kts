import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// release signing: scripts/build_app.sh generates app/android/keystore/rdoc-release.jks and
// key.properties on first use. Without it the release build falls back to the debug key, which
// works but means the next machine's build cannot install over this one.
val keyProps = Properties()
val keyPropsFile = rootProject.file("key.properties")
if (keyPropsFile.exists()) {
    keyPropsFile.inputStream().use { keyProps.load(it) }
}

android {
    namespace = "com.renderdochider.console"
    compileSdk = flutter.compileSdkVersion
    // Pinned to the NDK actually installed in this SDK: the Flutter default (flutter.ndkVersion)
    // is not present here and AGP then tries to auto-install it via sdkmanager, which fails.
    // This app has no native code, so any installed NDK satisfies the build.
    ndkVersion = "30.0.16248370"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.renderdochider.console"
        // 26 = Android 8: foreground services and notification channels, and well below the oldest
        // device this is meant for (the module targets Android 15)
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = if (keyProps.isNotEmpty()) {
                signingConfigs.create("release") {
                    storeFile = file(keyProps.getProperty("storeFile"))
                    storePassword = keyProps.getProperty("storePassword")
                    keyAlias = keyProps.getProperty("keyAlias")
                    keyPassword = keyProps.getProperty("keyPassword")
                }
            } else {
                // no key.properties yet: build with the debug key so `flutter build apk --release`
                // still works (scripts/build_app.sh is what sets up the real key)
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
