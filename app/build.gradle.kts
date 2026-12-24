plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// CI passes a stable keystore (from GitHub secrets) so every APK has the same signature and
// installs over the previous one. Without it, Gradle's per-machine debug key is used.
val signingKeystore: String? = System.getenv("SIGNING_KEYSTORE_PATH")?.takeIf { it.isNotBlank() && file(it).exists() }
// Each CI run gets a higher versionCode, so Android accepts it as an update.
val ciRun: Int = System.getenv("GITHUB_RUN_NUMBER")?.toIntOrNull() ?: 1

android {
    namespace = "com.krishna.miniremote"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.krishna.miniremote"
        minSdk = 26
        targetSdk = 36
        versionCode = ciRun
        versionName = "0.2.$ciRun"
    }

    signingConfigs {
        if (signingKeystore != null) create("stable") {
            storeFile = file(signingKeystore)
            storePassword = System.getenv("SIGNING_PASSWORD")
            keyAlias = "miniremote"
            keyPassword = System.getenv("SIGNING_PASSWORD")
        }
    }

    buildTypes {
        debug {
            // This is the APK people download, so it must not be debuggable: on a debuggable app,
            // anyone with a USB cable can read its private files and use its keys. Only the
            // emulator screenshot run turns it on (-Pshots), and that build is never published.
            isDebuggable = providers.gradleProperty("shots").isPresent
            if (signingKeystore != null) signingConfig = signingConfigs.getByName("stable")
            // Sideloaded builds update themselves from the GitHub release.
            buildConfigField("boolean", "SELF_UPDATE", "true")
            // Everything open, with no payment code inside.
            buildConfigField("boolean", "SELLS", "false")
        }
        release {
            // The Play Store build: signed with the same key (Play's upload key), no self-updater
            // (Play policy: apps from Play update only through Play). R8 shrinks and optimises
            // it (Play limits updates of apps with over 10 MB of unoptimised code from Feb 2027).
            // The "Play build check" workflow tries this exact build against pretend TVs.
            if (signingKeystore != null) signingConfig = signingConfigs.getByName("stable")
            buildConfigField("boolean", "SELF_UPDATE", "false")
            // Free, with three one-time unlocks through Google Play (see Tier).
            buildConfigField("boolean", "SELLS", "true")
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures { compose = true; buildConfig = true }
    packaging { resources.excludes += "/META-INF/{AL2.0,LGPL2.1}" }
}

kotlin { compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 } }

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2024.10.01")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.6")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    // Renders app logos from Simple Icons (SVG). Apache 2.0.
    implementation("com.caverock:androidsvg-aar:1.4")
    // Purchases, in the Play Store build only.
    "releaseImplementation"("com.android.billingclient:billing:9.2.1")
    // Billing drags in an old Fragment library that breaks the file pickers; ask for a current one.
    "releaseImplementation"("androidx.fragment:fragment:1.8.9")
    testImplementation("junit:junit:4.13.2")
}
