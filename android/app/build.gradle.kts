import java.io.File
import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    //id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Google's sample AdMob app ID: test ads only. Debug always uses it; release
// requires a production ADMOB_ANDROID_APP_ID from a Gradle property, an
// environment variable, or android/secrets.properties (git-ignored, see
// secrets.example.properties).
val admobSampleAppId = "ca-app-pub-3940256099942544~3347511713"
val secretProps = Properties().apply {
    val file = rootProject.file("secrets.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
fun secret(key: String): String? =
    (findProperty(key) as String?)?.takeIf { it.isNotBlank() }
        ?: System.getenv(key)?.takeIf { it.isNotBlank() }
        ?: secretProps.getProperty(key)?.takeIf { it.isNotBlank() }

// Release signing credentials: read from git-ignored android/key.properties
// (see android/key.properties.example) with CI environment variable fallback.
val keystoreProps = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
fun signingProp(propKey: String, envKey: String): String? =
    keystoreProps.getProperty(propKey)?.takeIf { it.isNotBlank() }
        ?: System.getenv(envKey)?.takeIf { it.isNotBlank() }

val releaseStoreFilePath = signingProp("storeFile", "ANDROID_KEYSTORE_PATH")
val releaseStoreFile: File? = releaseStoreFilePath?.let { path ->
    val candidate = File(path)
    if (candidate.isAbsolute) candidate else rootProject.file(path)
}
val releaseStorePassword = signingProp("storePassword", "ANDROID_STORE_PASSWORD")
val releaseKeyAlias = signingProp("keyAlias", "ANDROID_KEY_ALIAS")
val releaseKeyPassword = signingProp("keyPassword", "ANDROID_KEY_PASSWORD")

val hasReleaseSigning =
    releaseStoreFile != null &&
        releaseStoreFile.isFile &&
        !releaseStorePassword.isNullOrBlank() &&
        !releaseKeyAlias.isNullOrBlank() &&
        !releaseKeyPassword.isNullOrBlank()

val allowDebugSigning =
    (findProperty("allowDebugSigning") as String?)?.equals("true", ignoreCase = true) == true
val allowSampleAdMob =
    (findProperty("allowSampleAdMob") as String?)?.equals("true", ignoreCase = true) == true
val releaseAdmobAppId = secret("ADMOB_ANDROID_APP_ID")

android {
    namespace = "com.vender.vendervpn"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    defaultConfig {
        applicationId = "com.vender.vendervpn"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
        manifestPlaceholders["admobAppId"] = admobSampleAppId
    }

    signingConfigs {
        create("release") {
            if (hasReleaseSigning) {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            manifestPlaceholders["admobAppId"] = releaseAdmobAppId ?: admobSampleAppId
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else if (allowDebugSigning) {
                signingConfigs.getByName("debug")
            } else {
                signingConfigs.getByName("release")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

// Fail fast ONLY when an actual Release task is scheduled so debug builds
// continue to work locally without upload keys or production AdMob IDs.
gradle.taskGraph.whenReady {
    val isReleaseTask = allTasks.any { task ->
        task.project == project &&
            task.name.contains("Release", ignoreCase = false) &&
            !task.name.contains("Test", ignoreCase = true)
    }
    if (isReleaseTask) {
        if (!hasReleaseSigning && !allowDebugSigning) {
            val detail = if (releaseStoreFile != null && !releaseStoreFile.isFile) {
                "Keystore file not found at: ${releaseStoreFile.absolutePath}."
            } else {
                "Missing storeFile, storePassword, keyAlias, or keyPassword."
            }
            throw GradleException(
                "Release signing is not configured. $detail " +
                    "Copy android/key.properties.example to android/key.properties " +
                    "or set ANDROID_KEYSTORE_PATH, ANDROID_STORE_PASSWORD, " +
                    "ANDROID_KEY_ALIAS, and ANDROID_KEY_PASSWORD. " +
                    "(Pass -PallowDebugSigning=true only for local smoke tests.)",
            )
        }
        if ((releaseAdmobAppId.isNullOrBlank() || releaseAdmobAppId == admobSampleAppId) && !allowSampleAdMob) {
            throw GradleException(
                "Release build requires a production ADMOB_ANDROID_APP_ID " +
                    "(Google's sample App ID is blocked in release builds). " +
                    "Copy android/secrets.example.properties to android/secrets.properties, " +
                    "pass -PADMOB_ANDROID_APP_ID=..., or set the ADMOB_ANDROID_APP_ID environment variable. " +
                    "(Pass -PallowSampleAdMob=true only for CI dry runs.)",
            )
        }
    }
}

// Modern Kotlin compiler options configured via Kotlin extension
kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11)
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.multidex:multidex:2.0.1")
}
