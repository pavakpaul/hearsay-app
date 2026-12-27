plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Built by tool/onnxruntime/build.sh. Without it, the app has no GPU setting.
val gpuRuntime = file("src/main/jniLibs/arm64-v8a/libonnxruntime_webgpu.so").exists()

android {
    namespace = "io.github.pavakpaul.hearsay"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.github.pavakpaul.hearsay"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (gpuRuntime) {
        defaultConfig {
            minSdk = maxOf(28, flutter.minSdkVersion) // what our ONNX Runtime is built for
            externalNativeBuild.cmake.arguments += "-DANDROID_STL=c++_static"
            ndk.abiFilters += "arm64-v8a"
        }
        externalNativeBuild.cmake.path = file("src/main/cpp/CMakeLists.txt")
    }

    // Plugins bring libraries for every processor, but the app is built for arm64 only.
    packaging {
        jniLibs {
            excludes += listOf("lib/armeabi-v7a/**", "lib/x86/**", "lib/x86_64/**")
            // Ours replaces the one from sherpa_onnx, and passes work on to our ONNX Runtime.
            if (gpuRuntime) pickFirsts += "lib/arm64-v8a/libonnxruntime.so"
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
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
