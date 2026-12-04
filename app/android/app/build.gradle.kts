import java.util.Properties
import groovy.json.JsonOutput
import groovy.json.JsonSlurper
import java.time.Instant

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release key is not in the repository: the maintainer keeps app/android/key.properties and
// keystore/rdoc-release.jks locally. Direct Gradle / Flutter release builds must also refuse
// missing signing files.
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
    throw GradleException("Release signing needs the maintainer's app/android/key.properties and keystore/rdoc-release.jks, which are not in the repository; release signing cannot fall back to a new or debug key.")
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

// Include provenance in native assets for direct Flutter and Gradle builds alike.
val provenanceAssets = layout.buildDirectory.dir("generated/parasiteAssets")
val generateParasiteBuildInfo = tasks.register("generateParasiteBuildInfo") {
    outputs.dir(provenanceAssets)
    outputs.upToDateWhen { false }
    doLast {
        val repo = rootProject.projectDir.parentFile.parentFile
        fun git(vararg arguments: String): String? = try {
            val process = ProcessBuilder(listOf("git", "-C", repo.absolutePath) + arguments)
                .redirectError(ProcessBuilder.Redirect.DISCARD).start()
            val output = process.inputStream.bufferedReader().use { it.readText().trim() }
            if (process.waitFor() == 0) output else null
        } catch (_: Exception) { null }
        val local = Properties().apply {
            val source = rootProject.file("local.properties")
            if (source.exists()) source.inputStream().use { load(it) }
        }
        val sdk = local.getProperty("flutter.sdk")
        val sdkInfo = if (sdk == null) null else try {
            JsonSlurper().parse(file("$sdk/bin/cache/flutter.version.json")) as Map<*, *>
        } catch (_: Exception) { null }
        val metadata = mapOf(
            "commit" to git("rev-parse", "HEAD"),
            "dirty" to git("status", "--porcelain")?.isNotEmpty(),
            "build_time" to Instant.now().toString(),
            "flutter" to sdkInfo?.get("frameworkVersion"),
            "dart" to sdkInfo?.get("dartSdkVersion")
        )
        val directory = provenanceAssets.get().asFile.apply { mkdirs() }
        directory.resolve("parasite_build_info.json").writeText(JsonOutput.toJson(metadata))
    }
}
android.sourceSets.getByName("main").assets.srcDir(provenanceAssets.get().asFile)
tasks.named("preBuild") { dependsOn(generateParasiteBuildInfo) }
