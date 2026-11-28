// App-layer code compiled into both apps (= apple/Shared): the app ViewModel, Android-backed
// implementations of core's seams (Keystore secure store) and user-facing error text.
plugins {
    alias(libs.plugins.android.library)
}

android {
    namespace = "com.devs4fun.sonido.shared"
    compileSdk {
        version = release(37) { minorApiLevel = 1 }
    }
    defaultConfig {
        minSdk = 31
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    api(project(":core"))
    api(libs.androidx.lifecycle.viewmodel.compose)
}
