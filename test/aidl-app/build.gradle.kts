plugins {
    id("com.android.application") version "9.5.3"
}

android {
    namespace = "readydroid.aidl"
    compileSdk = 36

    defaultConfig {
        minSdk = 30
        targetSdk = 36
    }

    buildFeatures { aidl = true }

    signingConfigs.create("test") {
        storeFile = file("test.keystore")
        storePassword = "katdroid"
        keyAlias = "test"
        keyPassword = "katdroid"
    }

    buildTypes {
        release { signingConfig = signingConfigs.getByName("test") }
    }
}
