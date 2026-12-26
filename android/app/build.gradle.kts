import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Activate Firebase & Crashlytics plugins automatically once google-services.json is placed in android/app/
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
    apply(plugin = "com.google.firebase.crashlytics")
}

// Optional Release Upload Keystore (android/key.properties)
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

// Optional AdMob App ID (android/admob.properties -> admobAppId=ca-app-pub-XXXX~YYYY)
// Defaults to Google's official sample App ID while AdMonetizationService.defaultAdsEnabled = false
// so Google Mobile Ads ContentProvider boots cleanly without crashing.
val admobProperties = Properties()
val admobPropertiesFile = rootProject.file("admob.properties")
if (admobPropertiesFile.exists()) {
    FileInputStream(admobPropertiesFile).use { admobProperties.load(it) }
}
val resolvedAdmobAppId = (project.findProperty("admobAppId") as String?)
    ?.takeIf { it.isNotBlank() }
    ?: admobProperties.getProperty("admobAppId")?.takeIf { it.isNotBlank() }
    ?: "ca-app-pub-3940256099942544~3347511713"

android {
    namespace = "com.ppoyrazapps.srcsinav"
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.ppoyrazapps.srcsinav"
        minSdk = maxOf(flutter.minSdkVersion, 23)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["admobAppId"] = resolvedAdmobAppId
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // Override outdated androidx.work:work-runtime:2.7.0 (and room-runtime:2.2.5)
    // pulled transitively by play-services-ads, which crashes on startup under R8 full mode
    // and lacks Android 12-16 WorkManager fixes.
    implementation("androidx.work:work-runtime:2.12.0")

    // =========================================================================
    // FUTURE AD MEDIATION ADAPTERS (CURRENTLY INACTIVE — DO NOT UNCOMMENT YET)
    // When activating AdMob Mediation in the future:
    // 1. Add desired Google AdMob Mediation adapters below (AppLovin, Meta,
    //    Unity Ads, Pangle, Liftoff/Vungle, Mintegral).
    // 2. Configure Bidding / Waterfall groups in AdMob Console with dedicated
    //    placement Ad Unit IDs (see lib/services/ad_mediation_layer.dart).
    // 3. Flip `mediationEnabled = true` in RemoteMonetizationConfig.
    // Example adapters:
    // implementation("com.google.ads.mediation:applovin:13.0.1.0")
    // implementation("com.google.ads.mediation:facebook:6.18.0.0")
    // implementation("com.google.ads.mediation:unity:4.12.5.0")
    // implementation("com.google.ads.mediation:pangle:6.4.0.6.0")
    // implementation("com.google.ads.mediation:vungle:7.4.3.0")
    // implementation("com.google.ads.mediation:mintegral:16.9.21.0")
    // =========================================================================
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
