plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.kayan.assistant"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.kayan.assistant"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Two programs from one code: the secretary app and the manager app.
    // Different application ids so both can live on the same phone, and a
    // different name under the icon.
    flavorDimensions += "role"
    productFlavors {
        // The name under the icon lives in each flavor's own strings.xml
        // (android/app/src/<flavor>/res/values/strings.xml).
        create("secretary") {
            dimension = "role"
            applicationId = "com.kayan.assistant.secretary"
        }
        create("manager") {
            dimension = "role"
            applicationId = "com.kayan.assistant.manager"
        }
    }

    // One key for every build, kept in the repository on purpose: an Android
    // update only installs over the old copy if it carries the same signing
    // certificate, and a key made fresh on each build machine would force a
    // reinstall (and lose the data) every time. This is an internal test key
    // for the office, not a store key: replace it before any store release.
    signingConfigs {
        create("office") {
            storeFile = file("kayan-test.jks")
            storePassword = "kayan-office-2026"
            keyAlias = "kayan"
            keyPassword = "kayan-office-2026"
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("office")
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
