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

    // Release signing: values come from environment variables (set by CI, or locally).
    // If they are missing, the release build is simply left unsigned.
    val keystorePath = System.getenv("CLIPSYNC_KEYSTORE")
    if (keystorePath != null) {
        signingConfigs {
            create("release") {
                storeFile = file(keystorePath)
                storePassword = System.getenv("CLIPSYNC_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("CLIPSYNC_KEY_ALIAS") ?: "clipsync"
                keyPassword = System.getenv("CLIPSYNC_KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            if (keystorePath != null) {
                signingConfig = signingConfigs.getByName("release")
            }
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
