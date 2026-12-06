plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

android {
    namespace = "com.wumihealth.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // REQUIRED by flutter_local_notifications (the D7-22 device reminder scheduler, added in
        // plan 07-01). Without it EVERY Android build fails at :app:checkDevDebugAarMetadata with
        // "Dependency ':flutter_local_notifications' requires core library desugaring to be
        // enabled for :app" — the app cannot be assembled, installed, or Patrol-tested at all.
        // The version below is the one the package itself specifies (its own README + its
        // android/build.gradle), not a remembered value.
        isCoreLibraryDesugaringEnabled = true
    }


    defaultConfig {
        // Base application ID: com.wumihealth.app (D-12)
        // Flavor-specific suffixes: .dev / .staging (side-by-side installs on one device)
        applicationId = "com.wumihealth.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Patrol E2E harness (DF-40 / Plan 02-08): the Patrol JUnit runner
        // drives the instrumented test APK; clearPackageData resets app state
        // (secure storage, prefs, outbox DB) between test runs so one flow's
        // leftover session/prefs never leaks into the next.
        testInstrumentationRunner = "pl.leancode.patrol.PatrolJUnitRunner"
        testInstrumentationRunnerArguments["clearPackageData"] = "true"
    }

    testOptions {
        execution = "ANDROIDX_TEST_ORCHESTRATOR"
    }

    // Signing material belongs to the release runner. A local build without it stays unsigned.
    val signingNames = listOf("WUMI_KEYSTORE_PATH", "WUMI_KEYSTORE_PASSWORD", "WUMI_KEY_ALIAS", "WUMI_KEY_PASSWORD")
    val signingValues = signingNames.associateWith { providers.environmentVariable(it).orNull }
    require(signingValues.values.all { it.isNullOrBlank() } || signingValues.values.none { it.isNullOrBlank() }) {
        "Provide all four WUMI release signing settings together."
    }
    val uploadSigning = if (!signingValues["WUMI_KEYSTORE_PATH"].isNullOrBlank()) {
        signingConfigs.create("wumiUpload") {
            storeFile = file(signingValues.getValue("WUMI_KEYSTORE_PATH")!!)
            storePassword = signingValues["WUMI_KEYSTORE_PASSWORD"]
            keyAlias = signingValues["WUMI_KEY_ALIAS"]
            keyPassword = signingValues["WUMI_KEY_PASSWORD"]
        }
    } else null

    // Three-layer secret strategy: flavor = native identity (D-10, D-12)
    flavorDimensions += "env"
    productFlavors {
        create("dev") {
            dimension = "env"
            signingConfig = signingConfigs.getByName("debug")
            applicationIdSuffix = ".dev"
            versionNameSuffix = "-dev"
            resValue("string", "app_name", "Wumi Health (Dev)")
        }
        create("staging") {
            dimension = "env"
            signingConfig = signingConfigs.getByName("debug")
            applicationIdSuffix = ".staging"
            versionNameSuffix = "-staging"
            resValue("string", "app_name", "Wumi Health (Staging)")
        }
        create("prod") {
            dimension = "env"
            signingConfig = uploadSigning
            // No suffix — prod uses the base ID: com.wumihealth.app
            resValue("string", "app_name", "Wumi Health")
        }
    }

    buildTypes {
        release {
            // Each flavor supplies its own signer. Production defaults to unsigned.
            signingConfig = null
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

dependencies {
    // The desugared JDK library backing isCoreLibraryDesugaringEnabled above. Pinned to the exact
    // version flutter_local_notifications 22.2.0 documents; bump it WITH that package, never
    // independently.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")

    // Patrol E2E harness (DF-40 / Plan 02-08): the AndroidX Test Orchestrator
    // runs each instrumented test in its own Instrumentation instance, giving
    // per-test process isolation (a crash in one E2E test doesn't cascade to
    // the next) — required by testOptions.execution = "ANDROIDX_TEST_ORCHESTRATOR" above.
    androidTestUtil("androidx.test:orchestrator:1.5.1")
}

flutter {
    source = "../.."
}
