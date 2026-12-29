plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android Gradle plugin.
    id("dev.flutter.flutter-gradle-plugin")
}

import java.util.Properties

// La firma puede vivir en android/key.properties (plantilla estándar de
// Flutter/Compass CI) o en android/app/key.properties (proyectos antiguos).
val rootKeystorePropertiesFile = rootProject.file("key.properties")
val appKeystorePropertiesFile = rootProject.file("app/key.properties")
val keystorePropertiesFile = if (rootKeystorePropertiesFile.exists()) {
    rootKeystorePropertiesFile
} else {
    appKeystorePropertiesFile
}
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "com.keimerlabs.ela_academy"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias") ?: ""
                keyPassword = keystoreProperties.getProperty("keyPassword") ?: ""
                storeFile = file(keystoreProperties.getProperty("storeFile") ?: "")
                storePassword = keystoreProperties.getProperty("storePassword") ?: ""
            }
        }
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.keimerlabs.ela_academy"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // El versionCode debe ser siempre mayor que el de cualquier versión
        // ya instalada. Builds antiguas (p. ej. 1.2.5) quedaron con 12505,
        // por encima de la fórmula actual (1.5.9 -> 10509), y Android rechaza
        // la actualización con INSTALL_FAILED_VERSION_DOWNGRADE. El offset
        // mantiene la fórmula de pubspec (usada por el actualizador) y suma
        // 20000 al código real de Android para que nunca baje.
        versionCode = flutter.versionCode + 20000
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            }
            // Con `key.properties` presente se firma con la clave de release,
            // imprescindible para que las actualizaciones de APK se instalen
            // sobre la versión anterior. Sin él se usa debug (solo pruebas).
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    // Si se compila solo para arm64 (el APK que se distribuye), se quitan las
    // librerías nativas de plugins para otras arquitecturas (x86_64, armv7)
    // que Flutter empaqueta igualmente y solo suman peso.
    val targetPlatforms = (project.findProperty("target-platform") as String?)
        ?.split(",")
        ?.map { it.trim() }
        ?.filter { it.isNotEmpty() }
        ?: emptyList()
    if (targetPlatforms.isNotEmpty() && targetPlatforms.all { it == "android-arm64" }) {
        packaging {
            jniLibs {
                excludes += listOf("lib/x86_64/**", "lib/armeabi-v7a/**")
            }
        }
    }
}

dependencies {
    // FileProvider para entregar el APK descargado al instalador del sistema.
    implementation("androidx.core:core-ktx:1.13.1")
}

flutter {
    source = "../.."
}
