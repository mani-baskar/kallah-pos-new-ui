plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Development APKs must retain their existing signing identity for in-place updates.
// Set all four environment variables below only when using a verified production
// signing certificate. Never commit a keystore or password.
val releaseStorePath = System.getenv("KALLAH_RELEASE_KEYSTORE_PATH")
val releaseStorePassword = System.getenv("KALLAH_RELEASE_STORE_PASSWORD")
val releaseKeyAlias = System.getenv("KALLAH_RELEASE_KEY_ALIAS")
val releaseKeyPassword = System.getenv("KALLAH_RELEASE_KEY_PASSWORD")
val hasReleaseSigning = !releaseStorePath.isNullOrBlank() &&
    !releaseStorePassword.isNullOrBlank() &&
    !releaseKeyAlias.isNullOrBlank() &&
    !releaseKeyPassword.isNullOrBlank()
val releaseChannelSource = layout.projectDirectory.file("../../lib/core/config/release_channel.dart")
val releaseChannel = Regex("""(?m)^const releaseChannel = '(dev|tst|prd)';\s*$""")
    .find(providers.fileContents(releaseChannelSource).asText.get())?.groupValues?.get(1)
    ?: error("Missing POS release channel")

android {
    namespace = "com.dnatechy.kallahpos"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        multiDexEnabled = true
        applicationId = if (releaseChannel == "prd") "com.dnatechy.kallahpos"
            else "com.dnatechy.kallahpos.$releaseChannel"
        manifestPlaceholders["kallahAppLabel"] = if (releaseChannel == "prd") "KALLAH POS"
            else "KALLAH POS ${releaseChannel.uppercase()}"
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
        if (hasReleaseSigning) {
            create("kallahRelease") {
                storeFile = file(releaseStorePath!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // Existing debug-signed installations need the same machine's debug
            // certificate. This fallback is only for local development/test updates.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("kallahRelease")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}

// On Windows FAT32 drives (e.g. D:\), AGP's merge*JniLibFolders hits AccessDeniedException
// when switching between 3-ABI (apk) and 1-ABI (flutter run) SQLCipher native assets.
// Keep this intermediate folder in the OS temp directory (NTFS) on Windows.
if (System.getProperty("os.name").lowercase().contains("windows")) {
    val tempJniRoot = File(System.getProperty("java.io.tmpdir"), "app_kallah_pos_jni")
    afterEvaluate {
        tasks.withType<com.android.build.gradle.tasks.MergeSourceSetFolders>().configureEach {
            if (name.endsWith("JniLibFolders")) {
                outputDir.set(File(tempJniRoot, name))
            }
        }
    }
}
