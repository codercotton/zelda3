plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.kotlin.compose) apply false
}

// Every output goes in build/ of the repository, as on the other platforms.
allprojects { layout.buildDirectory = rootDir.resolve("../build/android/$name") }
