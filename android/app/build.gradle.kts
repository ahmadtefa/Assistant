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

    buildTypes {
        release {
            // Signed with the debug keys for now, so a test build installs
            // without extra setup.
            signingConfig = signingConfigs.getByName("debug")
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
