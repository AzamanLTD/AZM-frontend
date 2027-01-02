import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The upload key is environment-specific and is NEVER committed. Read it from
// android/key.properties (local) or the properties CI writes from secrets.
//
// This build does NOT fall back to the debug key for release: a debug-signed
// bundle is refused by Play, and a build that looks successful while being
// unuploadable is worse than one that stops. Release therefore requires a
// usable key, and says so in one line when it is missing. DEBUG builds are
// untouched and keep signing with the debug key, so contributors and the
// integration lane never need the upload key.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val keystorePropertiesExist = keystorePropertiesFile.exists()
if (keystorePropertiesExist) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

/** Every value a release signing config is built from. */
val uploadKeyEntries =
    listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val missingUploadKeyEntries =
    uploadKeyEntries.filter { keystoreProperties.getProperty(it).isNullOrBlank() }
val hasUploadKey = keystorePropertiesExist && missingUploadKeyEntries.isEmpty()

// The Google Maps key arrives as --dart-define=GOOGLE_MAPS_API_KEY=..., the same
// value lib/config.dart reads. Flutter hands defines to Gradle base64 encoded.
val mapsApiKey =
    (project.findProperty("dart-defines") as String?).orEmpty()
        .split(",")
        .filter { it.isNotBlank() }
        .map { String(Base64.getDecoder().decode(it)) }
        .firstOrNull { it.startsWith("GOOGLE_MAPS_API_KEY=") }
        ?.substringAfter("=")
        .orEmpty()

android {
    // Play rejects any package starting with com.example, and the ID is
    // permanent once the first build is uploaded. azaman.app is the product
    // domain, so this is its reverse.
    namespace = "com.azaman.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.azaman.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
        manifestPlaceholders["googleMapsApiKey"] = mapsApiKey
        // A build split per processor type names its own list, and Gradle
        // refuses both at once.
        if (project.findProperty("split-per-abi")?.toString() != "true") {
            ndk {
                // Some cheap phones here still run 32-bit Android. The store
                // sends each phone only its own part.
                abiFilters += listOf("arm64-v8a", "armeabi-v7a")
            }
        }
    }

    // Declared at module scope so both the signing configs and the debug build
    // type can see them. See the CI debug identity note below.
    val ciDebugPropertiesFile = rootProject.file("ci-debug.properties")
    val ciDebugProperties = Properties().apply {
        if (ciDebugPropertiesFile.exists()) {
            ciDebugPropertiesFile.inputStream().use { load(it) }
        }
    }
    val hasCiDebugKey = ciDebugPropertiesFile.exists()

    signingConfigs {
        // A SECOND, separate identity for the CI debug artifact. GitHub-hosted
        // runners generate a fresh debug keystore on every run, so the default
        // debug certificate differs between runs and any fingerprint registered
        // in Firebase for it would stop matching. When ci-debug.properties exists
        // (CI only) the debug build type uses this identity; a developer machine
        // has no such file and keeps its ambient debug keystore. Never the upload
        // key.
        if (hasCiDebugKey) {
            create("ciDebug") {
                storeFile = rootProject.file(ciDebugProperties.getProperty("storeFile"))
                storePassword = ciDebugProperties.getProperty("storePassword")
                keyAlias = ciDebugProperties.getProperty("keyAlias")
                keyPassword = ciDebugProperties.getProperty("keyPassword")
            }
        }

        if (hasUploadKey) {
            create("release") {
                // Resolved against android/, matching key.properties itself.
                storeFile = rootProject.file(
                    keystoreProperties.getProperty("storeFile")
                )
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            if (hasCiDebugKey) {
                signingConfig = signingConfigs.getByName("ciDebug")
            }
        }

        // The testers' build: as fast as the real app, with the same signature
        // as the debug build it replaces, so it installs over it and Google
        // sign-in keeps working. Flutter makes this type before the line
        // above has run, so the identity is named here again.
        maybeCreate("profile").apply {
            if (hasCiDebugKey) {
                signingConfig = signingConfigs.getByName("ciDebug")
            }
        }

        release {
            // Set only when the key is complete; the guard below refuses to run
            // a release task without one, so this branch can never silently
            // produce a debug-signed release.
            if (hasUploadKey) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

// One clear sentence instead of a bundle Play will reject. The check is bound
// to the task graph, so it only speaks when a release artifact is actually
// requested: `flutter build apk --debug`, `flutter test` and the analyzer are
// never affected.
gradle.taskGraph.whenReady {
    val releaseTasks = allTasks.filter { it.name.contains("Release") }
    if (releaseTasks.isEmpty() || hasUploadKey) return@whenReady
    val reason = if (!keystorePropertiesExist) {
        "android/key.properties does not exist"
    } else {
        "android/key.properties is missing " +
            missingUploadKeyEntries.joinToString(", ")
    }
    throw GradleException(
        "Release builds are signed with the upload key, and $reason. " +
            "Create the key as described in docs/RELEASE_SIGNING.md, or set the four " +
            "ANDROID_* repository secrets so CI can materialise it. " +
            "Debug builds are unaffected: they sign with the debug key by design."
    )
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")

    // Product Photo Studio: on-device product cut-out (PhotoStudioChannel.kt).
    // The model is delivered by Google Play services, not bundled in the app.
    implementation("com.google.android.gms:play-services-mlkit-subject-segmentation:16.0.0-beta1")
    implementation("com.google.android.gms:play-services-base:18.5.0")

    // The theme behind Flutter (NormalTheme), which the fingerprint sheet needs.
    implementation("androidx.media3:media3-transformer:1.9.2")
    implementation("androidx.appcompat:appcompat:1.6.1")

    // Asking for a finger or a face with a key (FingerMark.kt).
    implementation("androidx.biometric:biometric:1.1.0")

    // Reading a payment message from a picture (ReadTextChannel.kt), same way.
    implementation("com.google.android.gms:play-services-mlkit-text-recognition:19.0.1")
}
