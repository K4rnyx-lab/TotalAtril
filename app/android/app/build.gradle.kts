// Android se compila con Flutter 3.32.8, la última versión que admite Android 5 (API 21).
plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "es.k4rnyx.totalatril"
    // Lo pide libVLC 3.7.8. No cambia en qué Android se puede instalar.
    compileSdk = 36
    // NDK r28: bibliotecas alineadas a 16 KB (móviles nuevos) y sigue admitiendo Android 5.
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "es.k4rnyx.totalatril"
        minSdk = 21
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // 32 bits (Galaxy Note 10.1 2014) y 64 bits.
        ndk {
            abiFilters += listOf("armeabi-v7a", "arm64-v8a")
        }
    }

    // El motor de sonido.
    externalNativeBuild {
        cmake {
            path = file("../../nativo/CMakeLists.txt")
        }
    }

    buildTypes {
        release {
            // Firma de depuración: solo para las APK de prueba.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    // FileProvider, para compartir.
    implementation("androidx.core:core:1.13.1")
    // Los vídeos y la red. LGPL 2.1 o posterior.
    implementation("org.videolan.android:libvlc-all:3.7.8")
}

flutter {
    source = "../.."
}
