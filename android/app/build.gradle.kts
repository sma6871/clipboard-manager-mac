plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.user.clipsync"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.user.clipsync"
        minSdk = 24
        targetSdk = 36
        versionCode = 2
        versionName = "1.1"
    }

    buildFeatures {
        compose = true
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.10.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.11.0")
    // Google's code scanner: ready-made scanner UI, no camera permission needed
    implementation("com.google.android.gms:play-services-code-scanner:16.1.0")
}
