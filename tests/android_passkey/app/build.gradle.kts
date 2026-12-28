plugins {
    id("com.android.application")
}

android {
    namespace = "tech.taicheng.keeva.passkeylab"
    compileSdk = 36

    defaultConfig {
        applicationId = "tech.taicheng.keeva.passkeylab"
        minSdk = 34
        targetSdk = 35
        versionCode = 1
        versionName = "1.0.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.credentials:credentials:1.5.0")
}
