import groovy.json.JsonSlurper
import java.io.FileInputStream
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: android/key.properties (never commit it; see
// android/key.properties.example). CI can supply the same values through
// ANDROID_KEYSTORE_PATH / ANDROID_KEYSTORE_PASSWORD / ANDROID_KEY_ALIAS /
// ANDROID_KEY_PASSWORD environment variables instead.
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) FileInputStream(f).use { load(it) }
}
fun signingValue(prop: String, env: String): String? =
    (keystoreProperties.getProperty(prop) ?: System.getenv(env))?.takeIf { it.isNotBlank() }

val releaseStoreFile = signingValue("storeFile", "ANDROID_KEYSTORE_PATH")
val hasReleaseKey = releaseStoreFile != null &&
    signingValue("storePassword", "ANDROID_KEYSTORE_PASSWORD") != null &&
    signingValue("keyAlias", "ANDROID_KEY_ALIAS") != null &&
    signingValue("keyPassword", "ANDROID_KEY_PASSWORD") != null

// AdMob: real IDs live in config/admob.prod.json (also passed to Dart with
// --dart-define-from-file). Debug builds always use Google's test App ID.
val admobTestAppId = "ca-app-pub-3940256099942544~3347511713"
val admobConfig: Map<*, *> = rootProject.file("../config/admob.prod.json").let { f ->
    if (f.exists()) JsonSlurper().parse(f) as Map<*, *> else emptyMap<String, Any>()
}
val admobRealAppId: String? =
    ((project.findProperty("ADMOB_APP_ID") as String?)
        ?: System.getenv("ADMOB_APP_ID")
        ?: admobConfig["ADMOB_APP_ID"] as String?)?.takeIf { it.isNotBlank() }

android {
    namespace = "com.suvraneel.snapspec"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.suvraneel.snapspec"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["admobAppId"] = admobTestAppId
        ndk {
            abiFilters += listOf("arm64-v8a", "armeabi-v7a", "x86_64")
        }
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = rootProject.file(releaseStoreFile!!)
                storePassword = signingValue("storePassword", "ANDROID_KEYSTORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "ANDROID_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        debug {
            manifestPlaceholders["admobAppId"] = admobTestAppId
        }
        release {
            manifestPlaceholders["admobAppId"] = admobRealAppId ?: admobTestAppId
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            // Local `flutter run --release` / APK builds fall back to the debug
            // key; the Play Store AAB task below refuses to build without the
            // real upload key.
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    packaging {
        jniLibs {
            excludes += listOf(
                "lib/x86/**"
            )
        }
        resources {
            excludes += listOf(
                "META-INF/*.version",
                "META-INF/LICENSE*",
                "META-INF/NOTICE*",
                "META-INF/*.txt",
                "META-INF/ASL2.0",
                "META-INF/DEPENDENCIES"
            )
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("com.google.android.play:app-update:2.1.0")
}

// Never produce a debug-signed AAB: Play Console rejects it, and a wrong key
// can lock you out of future updates.
gradle.taskGraph.whenReady {
    val buildsReleaseBundle = allTasks.any { it.name == "bundleRelease" }
    if (buildsReleaseBundle && !hasReleaseKey) {
        throw GradleException(
            "Release signing is not configured. Create android/key.properties " +
                "(see android/key.properties.example) or set the ANDROID_KEYSTORE_* " +
                "environment variables before running `flutter build appbundle`."
        )
    }
    // Never upload a Play Store bundle that would only show test ads (no
    // earnings), mixes a real App ID with test ad units, drops RevenueCat,
    // or ships demo (non-purchasable) plans.
    if (buildsReleaseBundle) {
        val defines = (project.findProperty("dart-defines") as String?)
            ?.split(",")
            ?.filter { it.isNotBlank() }
            ?.map { String(Base64.getDecoder().decode(it)) }
            ?: emptyList()
        if (admobRealAppId == null || "ENV=prod" !in defines) {
            throw GradleException(
                "Real AdMob IDs are not configured for this release. Build with " +
                    "scripts/build_release.ps1 (it passes " +
                    "--dart-define-from-file=config/admob.prod.json)."
            )
        }
        val hasRevenueCatKey = defines.any {
            it.startsWith("REVENUECAT_ANDROID_KEY=") &&
                it.substringAfter("=").trim().isNotEmpty()
        }
        if (!hasRevenueCatKey) {
            throw GradleException(
                "REVENUECAT_ANDROID_KEY is missing or blank for bundleRelease. " +
                    "Build with scripts/build_release.ps1 (it passes " +
                    "--dart-define-from-file=config/revenuecat.json)."
            )
        }
        val demoEnabled = defines.any {
            it.startsWith("SNAPSPEC_DEMO_PLANS=") &&
                it.substringAfter("=").trim().equals("true", ignoreCase = true)
        }
        if (demoEnabled) {
            throw GradleException(
                "SNAPSPEC_DEMO_PLANS=true is forbidden in bundleRelease. " +
                    "Remove it before building a Play Store bundle."
            )
        }
    }
}
