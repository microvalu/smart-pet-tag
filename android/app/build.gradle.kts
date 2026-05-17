plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

android {
    namespace = "com.example.smart_pet_tag"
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
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.smart_pet_tag"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    // Product flavors for side-by-side install.
    //
    // - `prod` keeps the existing applicationId so users (and the
    //   existing Firebase Android app) see no change.
    // - `dev`  appends ".dev_env" to the applicationId so a developer can
    //   install the dev build on the same device as the prod build.
    //   The suffix is deliberately `.dev_env` rather than `.dev`: Firebase
    //   soft-deletes applicationIds when you remove an Android app from
    //   the project, blocking re-registration of the same package name
    //   for hours. `.dev_env` sidesteps that without dragging in a
    //   different flavor name on the Dart / Gradle side.
    //
    // The matching `--dart-define=APP_ENV=dev` (or `prod`) drives
    // [AppEnv.current] on the Dart side; the run-dev.sh / run-prod.sh
    // wrappers in scripts/ set both flags in lockstep.
    //
    // The single google-services.json must list BOTH applicationIds
    // (one Firebase Android app per flavor). One-time Firebase setup:
    //   Console → Project settings → "Add app" → Android
    //   Package name: com.example.smart_pet_tag.dev_env
    //   Re-download google-services.json (it'll then contain both).
    flavorDimensions += "env"
    productFlavors {
        create("prod") {
            dimension = "env"
            resValue("string", "app_name", "MyPack")
        }
        create("dev") {
            dimension = "env"
            applicationIdSuffix = ".dev_env"
            versionNameSuffix = "-dev"
            resValue("string", "app_name", "MyPack (DEV)")
        }
    }
}

flutter {
    source = "../.."
}
