plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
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

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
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

    // Three-layer secret strategy: flavor = native identity (D-10, D-12)
    flavorDimensions += "env"
    productFlavors {
        create("dev") {
            dimension = "env"
            applicationIdSuffix = ".dev"
            versionNameSuffix = "-dev"
            resValue("string", "app_name", "Wumi Health (Dev)")
        }
        create("staging") {
            dimension = "env"
            applicationIdSuffix = ".staging"
            versionNameSuffix = "-staging"
            resValue("string", "app_name", "Wumi Health (Staging)")
        }
        create("prod") {
            dimension = "env"
            // No suffix — prod uses the base ID: com.wumihealth.app
            resValue("string", "app_name", "Wumi Health")
        }
    }

    buildTypes {
        release {
            // DEBUG-SIGNED release (the deferred-work registry DF-04 / 02-REVIEW.md WR-08):
            // release builds are CI-verification artifacts ONLY until the
            // founder provisions a production keystore — NEVER distribute
            // them. This is a tracked release-blocking item, not just a
            // comment: CI's "debug-signed prod APK must never ship" gate
            // (.github/workflows/ci.yml) hard-fails any TAGGED (release-
            // intent) build while this line still points at the debug
            // keystore, so it cannot silently reach a release.
            signingConfig = signingConfigs.getByName("debug")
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
