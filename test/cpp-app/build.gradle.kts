plugins {
    id("com.android.application") version "9.5.3"
}

android {
    namespace = "readydroid.cpp"
    compileSdk = 36
    // The plugin wants both, and that they agree.
    ndkPath = System.getenv("ANDROID_NDK_HOME")
    ndkVersion = "29.0.0"

    defaultConfig {
        minSdk = 24
        targetSdk = 36
        externalNativeBuild { cmake { arguments("-DANDROID_STL=c++_shared") } }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            // Any on PATH that is as new, where the plugin would fetch Google's.
            version = "3.22.1+"
        }
    }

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
