import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ---------------------------------------------------------------------------
// RELEASE SIGNING
//
// The kiosk ships as an APK straight to the tablets, so the release key is the
// distribution key: Android only upgrades an installed app with a build signed
// by the same key. The credentials live in android/key.properties (gitignored,
// never commit it) — create it with ./setup-signing.sh.
//
// Without key.properties (a fresh clone, a dev who only runs debug builds)
// release builds fall back to the debug key so `flutter run --release` keeps
// working. build-apk.sh refuses to produce a shippable APK that way.
// ---------------------------------------------------------------------------
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        keystorePropertiesFile.inputStream().use { load(it) }
    }
}
val hasReleaseKeystore = keystorePropertiesFile.exists() &&
    keystoreProperties.getProperty("storeFile") != null

android {
    namespace = "com.ivis.kiosk"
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
        applicationId = "com.ivis.kiosk"
        minSdk = 30
        targetSdk = flutter.targetSdkVersion
        // Both come from pubspec's `version:` line, which only ./release.sh
        // changes (docs/RELEASING.md). versionCode must rise every release.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // Only declared when key.properties exists: a signingConfig with a null
        // storeFile fails configuration, which would break debug builds on
        // machines without the keystore.
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                // Resolved against android/, so key.properties can hold a path
                // relative to that dir or an absolute one.
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }

            // R8 shrinking is on by default in release; the LLRP Toolkit needs
            // reflection keeps + dontwarn rules or R8 fails on missing Xerces/DOM
            // classes. Keep resource shrinking off since Flutter manages assets.
            isMinifyEnabled = true
            isShrinkResources = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // LLRP Toolkit (Java) — used by the Sensormatic IDX-4000 driver.
    // LTK references org.apache.log4j.Logger directly, so we replace log4j 1.x
    // with the SLF4J shim (same package/classes, routes to SLF4J under the hood).
    implementation("org.llrp:ltkjava:1.0.0.7") {
        exclude(group = "log4j", module = "log4j")
        exclude(group = "ch.qos.logback", module = "logback-classic")
    }
    implementation("org.slf4j:log4j-over-slf4j:2.0.13")
    implementation("org.slf4j:slf4j-android:1.7.36")

    // Synqpay Driver — JSON-RPC transport (TCP / TLS) to the Synqpay payment
    // terminal on the store network. See payment/synqpay/SynqpayPlugin.kt.
    implementation("com.synqpay:sqp-driver-android:0.4")
}
