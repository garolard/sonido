// Top-level build file. Modules: core (UI-free Kotlin, = SonidoKit), design (Compose design
// system, = SonidoDesign), app (phone/tablet), tv (Android TV).
plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.android.library) apply false
    alias(libs.plugins.kotlin.jvm) apply false
    alias(libs.plugins.kotlin.compose) apply false
}
