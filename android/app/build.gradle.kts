import java.io.FileInputStream
import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Apply google-services only when the untracked local/CI file exists and the
// build is not targeting the standalone offline `demo` flavor.
val isDemoOnlyTask =
    gradle.startParameter.taskNames.any { it.contains("Demo", ignoreCase = true) } &&
        gradle.startParameter.taskNames.none { it.contains("Prod", ignoreCase = true) }
if (file("google-services.json").exists() && !isDemoOnlyTask) {
    apply(plugin = "com.google.gms.google-services")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "com.yubana.jagakomplek.app.jaga_komplek"
    // F9.8: Play Store mewajibkan target API 36 sejak 31 Agustus 2026.
    compileSdk = maxOf(flutter.compileSdkVersion, 36)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Final Play Store applicationId (F0.1).
        applicationId = "com.yubana.jagakomplek"
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = maxOf(flutter.targetSdkVersion, 36)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appName"] = "Jaga Komplek"
    }

    flavorDimensions += "mode"
    productFlavors {
        create("prod") {
            dimension = "mode"
            manifestPlaceholders["appName"] = "Jaga Komplek"
        }
        create("demo") {
            dimension = "mode"
            applicationIdSuffix = ".demo"
            versionNameSuffix = "-demo"
            manifestPlaceholders["appName"] = "Jaga Komplek Demo"
        }
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            val storeFilePath = keystoreProperties.getProperty("storeFile")
            val resolvedStoreFile = if (!storeFilePath.isNullOrBlank()) rootProject.file(storeFilePath) else null
            if (resolvedStoreFile != null && resolvedStoreFile.exists()) {
                create("release") {
                    storeFile = resolvedStoreFile
                    storePassword = keystoreProperties.getProperty("storePassword")
                    keyAlias = keystoreProperties.getProperty("keyAlias")
                    keyPassword = keystoreProperties.getProperty("keyPassword")
                }
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (signingConfigs.findByName("release") != null) {
                signingConfigs.getByName("release")
            } else {
                // Local fallback when key.properties or keystore file is not present locally; CI provides key.properties & keystore (F9.4).
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("com.google.mlkit:text-recognition:16.0.1")
    // Selfie absen: cek wajah di HP (model ikut di APK, gratis, tanpa internet).
    implementation("com.google.mlkit:face-detection:16.1.7")
    implementation("androidx.core:core-ktx:1.13.1")
    // local_auth (1.9) butuh FragmentActivity + tema AppCompat di Android <= 8.
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("androidx.exifinterface:exifinterface:1.3.7")
}

flutter {
    source = "../.."
}
