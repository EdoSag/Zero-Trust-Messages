import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "dev.sagron.zerotrustmessages"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        // Signal's library is built with it turned on.
        isCoreLibraryDesugaringEnabled = true
    }

    packaging {
        // libsignal-client also carries its Windows, macOS and Linux
        // builds (hundreds of MB) and a testing build; a phone needs none.
        resources {
            excludes += setOf("libsignal_jni*.dylib", "signal_jni*.dll", "libsignal_jni*.so")
        }
        jniLibs {
            excludes += setOf("**/libsignal_jni_testing.so")
        }
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "dev.sagron.zerotrustmessages"
        // 29: RoleManager (the default SMS app role). Biometric unlock needs
        // 28 (Zero-Trust-Core).
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (System.getenv("CI") != null) { // CI=true is exported by Codemagic
                storeFile = file(System.getenv("CM_BUILD_DIR") + "/codemagic.keystore")
                storePassword = System.getenv("CM_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("CM_KEY_ALIAS")
                keyPassword = System.getenv("CM_KEY_PASSWORD")
            } else {
                keyAlias = keystoreProperties["keyAlias"] as String?
                keyPassword = keystoreProperties["keyPassword"] as String?
                storeFile = keystoreProperties["storeFile"]?.let { file(it as String) }
                storePassword = keystoreProperties["storePassword"] as String?
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            // On top of Flutter's own rules: Signal's library is called by
            // name from its native half (proguard-rules.pro).
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

flutter {
    source = "../.."
}

// Private chat: the Signal protocol by Signal's own library (AGPL-3.0, as
// this app). Signal publishes it for its own apps and says its API may
// change without notice, so the version is exact, and a newer one is taken
// on purpose: the tests in src/test run the chat keys through it.
val libsignalVersion = "0.108.7"
val media3Version = "1.8.0"

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    // UnifiedPush: wakes the app for private chat through the user's own
    // distributor app (ntfy and others), never Google's push service.
    implementation("org.unifiedpush.android:connector:2.5.0")
    implementation("org.signal:libsignal-android:$libsignalVersion")
    implementation("org.signal:libsignal-client:$libsignalVersion")
    // Makes a video small enough to send (VideoShrink), with the phone's
    // own encoder.
    implementation("androidx.media3:media3-transformer:$media3Version")
    implementation("androidx.media3:media3-effect:$media3Version")
    implementation("androidx.media3:media3-common:$media3Version")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    testImplementation("junit:junit:4.13.2")
}
