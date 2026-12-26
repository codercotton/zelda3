plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

// SDL2's source, which tools/android/build.sh puts there. Its Java half is part of the app.
val sdl = rootDir.resolve("../build/deps/SDL2-2.32.10/android-project/app")

android {
    namespace = "com.tenneytech.zelda3"
    compileSdk = 37
    ndkVersion = "28.2.13676358"

    defaultConfig {
        applicationId = "com.tenneytech.zelda3"
        minSdk = 29
        targetSdk = 36
        versionCode = 2
        versionName = "0.2"
        // Every 64-bit phone and tablet, and Chromebooks.
        ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
        externalNativeBuild {
            ndkBuild {
                targets("main")
                // SDL2 keeps the names of its source files: without the folder of the build Mac.
                cFlags += "-ffile-prefix-map=${rootDir.parent}/="
            }
        }
    }

    externalNativeBuild {
        ndkBuild {
            path = file("src/main/jni/Android.mk")
            buildStagingDirectory = rootDir.resolve("../build/android/cxx")
        }
    }

    sourceSets["main"].java.directories.add(sdl.resolve("src/main/java").path)

    lint { lintConfig = file("lint.xml") }
    // tools/android/release.sh names the key for players. With no key the debug key signs a build
    // for your own phone: never publish one.
    val key = System.getenv("ZELDA3_KEY")
    if (key != null) signingConfigs.create("players") {
        storeFile = file(key)
        storePassword = System.getenv("ZELDA3_KEY_PASSWORD")
        keyAlias = "zelda3"
        keyPassword = storePassword
    }
    buildTypes {
        release {
            signingConfig = signingConfigs[if (key == null) "debug" else "players"]
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), sdl.resolve("proguard-rules.pro"))
        }
    }

    buildFeatures { compose = true }
}

kotlin { jvmToolchain(17) }
// A table for the crash reports of a release, which this app does not collect.
composeCompiler { includeComposeMappingFile = false }

dependencies {
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.material3)
    testImplementation(libs.junit)

    // The parts of Compose, at the versions of our other Android apps, so one Gradle cache serves all.
    constraints {
        for (part in listOf("androidx.lifecycle:lifecycle-runtime-compose:2.11.0", "androidx.lifecycle:lifecycle-viewmodel-compose:2.11.0",
            "androidx.lifecycle:lifecycle-process:2.11.0", "androidx.savedstate:savedstate:1.5.0", "androidx.savedstate:savedstate-ktx:1.5.0",
            "androidx.savedstate:savedstate-compose:1.5.0", "androidx.startup:startup-runtime:1.2.0",
            "org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0", "org.jetbrains.kotlinx:kotlinx-serialization-core:1.11.0")) {
            implementation(part)
        }
    }
}

/** The settings template, zelda3.ini in the root of the repository, goes in the app. */
abstract class CopyTemplate : DefaultTask() {
    @get:InputFile abstract val template: RegularFileProperty
    @get:OutputDirectory abstract val folder: DirectoryProperty

    @TaskAction fun copy() {
        template.get().asFile.copyTo(folder.get().file("zelda3.ini").asFile, overwrite = true)
    }
}

androidComponents.onVariants { variant ->
    val copy = tasks.register<CopyTemplate>("copy${variant.name.replaceFirstChar(Char::uppercase)}Template") {
        template = rootDir.resolve("../zelda3.ini")
    }
    variant.sources.assets?.addGeneratedSourceDirectory(copy, CopyTemplate::folder)
}
