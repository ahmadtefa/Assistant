import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties().apply {
    if (keyPropertiesFile.exists()) {
        keyPropertiesFile.inputStream().use { load(it) }
    }
}

fun signingValue(name: String): String? =
    keyProperties.getProperty(name) ?: System.getenv(name)

val storePath = signingValue("storeFile")
val storePasswordValue = signingValue("storePassword")
val keyAliasValue = signingValue("keyAlias")
val keyPasswordValue = signingValue("keyPassword")
val hasSigningKey = storePath != null &&
    File(storePath).exists() &&
    !storePasswordValue.isNullOrEmpty() &&
    !keyAliasValue.isNullOrEmpty() &&
    !keyPasswordValue.isNullOrEmpty()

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

    // The signing key never lives in this repository, which is public. Locally
    // it comes from android/key.properties (gitignored); in CI the workflow
    // writes that file from repository secrets. With no key at all the release
    // build falls back to the debug key and says so, so a build still works.
    signingConfigs {
        if (hasSigningKey) {
            create("office") {
                storeFile = File(storePath!!)
                storePassword = storePasswordValue
                keyAlias = keyAliasValue
                keyPassword = keyPasswordValue
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasSigningKey) {
                signingConfigs.getByName("office")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

if (!hasSigningKey) {
    logger.warn(
        "No signing key: this release build is signed with the debug key. " +
            "Provide android/key.properties or the KAYAN_* environment variables."
    )
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
