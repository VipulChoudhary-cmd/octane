import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingFile = rootProject.file("key.properties")
val credentials = Properties()
if (signingFile.isFile) signingFile.inputStream().use { credentials.load(it) }
val releaseStore = System.getenv("OCTANE_RELEASE_STORE")
val releasePassword = System.getenv("OCTANE_RELEASE_PASSWORD")
val privateSigning = !releaseStore.isNullOrBlank() && !releasePassword.isNullOrBlank()
// Explicit handoff artifact for the existing key holder. Normal release builds
// still require signing credentials. An unsigned APK cannot be installed.
val unsignedReleaseExport = System.getenv("OCTANE_UNSIGNED_RELEASE_EXPORT") == "1"

android {
    namespace = "com.example.octane"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.octane"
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

    signingConfigs {
        if (privateSigning) create("octaneRelease") {
            keyAlias = "octane"
            keyPassword = releasePassword
            storeFile = file(requireNotNull(releaseStore))
            storePassword = releasePassword
            storeType = "PKCS12"
        } else if (signingFile.isFile) create("octaneRelease") {
            keyAlias = credentials.getProperty("keyAlias")
            keyPassword = credentials.getProperty("keyPassword")
            storeFile = rootProject.file(credentials.getProperty("storeFile"))
            storePassword = credentials.getProperty("storePassword")
        }
    }

    buildTypes {
        release {
            signingConfig = if (unsignedReleaseExport) null else signingConfigs.findByName("octaneRelease")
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

gradle.taskGraph.whenReady {
    if (!unsignedReleaseExport && !privateSigning && !signingFile.isFile && allTasks.any { it.project == project && it.name.contains("Release") }) {
        throw GradleException("Release signing requires android/key.properties")
    }
}
