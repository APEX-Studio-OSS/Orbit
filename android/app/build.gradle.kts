import java.security.MessageDigest
import java.util.Properties
plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.orbit.apex"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.orbit.apex"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    sourceSets.getByName("main").jniLibs.srcDir("../../.orbit-tmp/native/jni")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // This receiver is deliberately removed by our manifest. Make the
    // runtime-only AndroidX class visible to lint without adding it to the APK.
    compileOnly("androidx.profileinstaller:profileinstaller:1.3.1") {
        isTransitive = false
    }
}

flutter {
    source = "../.."
}

// This app depends on the pinned native SQLite build, including on a clean
// Android Studio checkout. Report the exact preparation step before packaging.
val orbitNativeDir = layout.projectDirectory.dir("../../.orbit-tmp/native/jni")
val orbitPins = Properties().apply {
    rootProject.file("gradle/orbit-native.properties").inputStream().use { load(it) }
}
val verifyOrbitSqlite by tasks.registering {
    doLast {
        val base = orbitNativeDir
        val expected = setOf("x86_64", "arm64-v8a", "armeabi-v7a")
        check(base.asFile.walkTopDown().filter { it.isFile }.map { it.relativeTo(base.asFile).invariantSeparatorsPath }.toSet() ==
            expected.map { "$it/liborbit_sqlite.so" }.toSet()) { "Unexpected JNI inventory. Prepare Orbit SQLite." }
        for (abi in expected) {
            val so = base.file("$abi/liborbit_sqlite.so").asFile
            check(so.isFile && MessageDigest.getInstance("SHA-256").digest(so.readBytes())
                .joinToString("") { "%02X".format(it) } == orbitPins.getProperty(abi)) {
                "Orbit SQLite absent or changed for $abi. From the Orbit root run pwsh -File ./tool/sqlite.ps1 -Rebuild then rebuild."
            }
        }
    }
}
tasks.matching { it.name == "preBuild" }.configureEach {
    dependsOn(verifyOrbitSqlite)
}

dependencyLocking {
    // Flutter restricts this list to the ABI of the selected debug guest.
    // Engine and ABI coordinates are pinned independently by verification metadata.
    ignoredDependencies.add("io.flutter:*")
}

// Resolve reproducible app classpaths without locking Flutter's ephemeral local builds.
configurations.configureEach {
    if (name in setOf("debugRuntimeClasspath", "releaseRuntimeClasspath", "profileRuntimeClasspath", "debugCompileClasspath", "releaseCompileClasspath", "profileCompileClasspath")) {
        resolutionStrategy.activateDependencyLocking()
    }
}
