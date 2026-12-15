import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing (see docs/signing.md). Two supported routes, in
// order:
//   1. android/key.properties (gitignored) with storeFile,
//      storePassword, keyAlias, keyPassword — local release builds.
//   2. Environment variables MM_CUT_KEYSTORE_PATH,
//      MM_CUT_KEYSTORE_PASSWORD, MM_CUT_KEY_ALIAS,
//      MM_CUT_KEY_PASSWORD — CI, where the workflow decodes the
//      ANDROID_KEYSTORE_BASE64 secret to a temp file first.
// With neither present the release build falls back to the debug
// key so `flutter run --release` and unsigned CI APKs still work;
// such APKs are NOT store-ready and cannot update a signed install.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

fun signingValue(property: String, env: String): String? =
    keystoreProperties.getProperty(property)?.takeIf { it.isNotBlank() }
        ?: System.getenv(env)?.takeIf { it.isNotBlank() }

val releaseStoreFile = signingValue("storeFile", "MM_CUT_KEYSTORE_PATH")
val releaseStorePassword =
    signingValue("storePassword", "MM_CUT_KEYSTORE_PASSWORD")
val releaseKeyAlias = signingValue("keyAlias", "MM_CUT_KEY_ALIAS")
val releaseKeyPassword = signingValue("keyPassword", "MM_CUT_KEY_PASSWORD")
val hasReleaseSigning = releaseStoreFile != null &&
    releaseStorePassword != null &&
    releaseKeyAlias != null &&
    releaseKeyPassword != null

android {
    namespace = "com.hidecard.mm_cut"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "com.hidecard.mm_cut"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(releaseStoreFile!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                // Debug-key fallback: installable for testing, not
                // store-ready. CI prints a warning in this case.
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}
