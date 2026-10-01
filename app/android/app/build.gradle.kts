import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The private repository includes the original release key and relative-path configuration.
// Direct Gradle / Flutter release builds must also refuse missing signing files.
val keyProps = Properties()
val keyPropsFile = rootProject.file("key.properties")
if (keyPropsFile.exists()) {
    keyPropsFile.inputStream().use { keyProps.load(it) }
}
val signingFields = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val releaseSigningReady = signingFields.all { !keyProps.getProperty(it).isNullOrBlank() } &&
    file(keyProps.getProperty("storeFile", "")).isFile
val releaseRequested = gradle.startParameter.taskNames.any {
    val task = it.substringAfterLast(':')
    task.contains("release", ignoreCase = true) || task in listOf("build", "assemble", "bundle")
}
if (releaseRequested && !releaseSigningReady) {
    throw GradleException("Restore the original key.properties and keystore/rdoc-release.jks from the private repository; release signing cannot fall back to a new or debug key.")
}

android {
    namespace = "com.rdcparasite.console"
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
        applicationId = "com.rdcparasite.console"
        // 26 = Android 8: foreground services and notification channels, and well below the oldest
        // device this is meant for (the module targets Android 15)
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = if (releaseSigningReady) {
                signingConfigs.create("release") {
                    storeFile = file(keyProps.getProperty("storeFile"))
                    storePassword = keyProps.getProperty("storePassword")
                    keyAlias = keyProps.getProperty("keyAlias")
                    keyPassword = keyProps.getProperty("keyPassword")
                }
            } else {
                null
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
