import org.gradle.api.GradleException
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val localProperties = Properties().apply {
    val localPropertiesFile = rootProject.file("local.properties")
    if (localPropertiesFile.exists()) {
        localPropertiesFile.inputStream().use { load(it) }
    }
}

// Passwords are used as written: a trailing space can be part of one.
fun present(value: String?): String? = value?.takeIf { it.isNotEmpty() }

val releaseStoreFile =
    present(System.getenv("KEYSTORE_PATH"))?.let { file(it.trim()) } ?: file("keystore.jks")
val releaseStorePassword =
    present(System.getenv("KEYSTORE_PASSWORD")) ?: present(localProperties.getProperty("storePassword"))
val releaseKeyAlias =
    present(System.getenv("KEY_ALIAS")) ?: present(localProperties.getProperty("keyAlias"))
val releaseKeyPassword =
    present(System.getenv("KEY_PASSWORD")) ?: present(localProperties.getProperty("keyPassword"))
val hasReleaseSigning = releaseStoreFile.exists() &&
    releaseStorePassword != null &&
    releaseKeyAlias != null &&
    releaseKeyPassword != null

// Layer 1: CI asks for signed output and fails at configuration if the secrets are incomplete.
if (System.getenv("REQUIRE_RELEASE_SIGNING").equals("true", ignoreCase = true) && !hasReleaseSigning) {
    throw GradleException(
        "REQUIRE_RELEASE_SIGNING=true but release signing credentials " +
            "(KEYSTORE_PATH/KEYSTORE_PASSWORD/KEY_ALIAS/KEY_PASSWORD) are incomplete " +
            "or the keystore file is missing.",
    )
}

// Layer 2: no release task runs without them, wherever the build is started.
gradle.taskGraph.whenReady {
    val runsRelease = allTasks.any { task ->
        task.project == project &&
            task.name.contains("Release", ignoreCase = true) &&
            !task.name.contains("UnitTest", ignoreCase = true) &&
            !task.name.contains("Lint", ignoreCase = true)
    }
    if (runsRelease && !hasReleaseSigning) {
        throw GradleException(
            "A release build needs release signing credentials " +
                "(KEYSTORE_PATH/KEYSTORE_PASSWORD/KEY_ALIAS/KEY_PASSWORD or local.properties) " +
                "and an existing keystore file. Refusing to fall back to debug signing.",
        )
    }
}

// As `developerBuild` in `lib/common/constant.dart`, which a start without the app cannot ask.
val isDeveloperBuild = providers.gradleProperty("dart-defines").orNull.orEmpty().split(",")
    .any { String(Base64.getDecoder().decode(it)) == "DEVELOPER=true" }

android {
    namespace = "com.follow.clash"
    compileSdk = libs.versions.compileSdk.get().toInt()
    ndkVersion = libs.versions.ndkVersion.get()

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.follow.clash.fork"
        minSdk = flutter.minSdkVersion
        targetSdk = libs.versions.targetSdk.get().toInt()
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        buildConfigField("boolean", "DEVELOPER", "$isDeveloperBuild")
    }

    buildFeatures {
        aidl = true
        buildConfig = true
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    buildTypes {
        debug {
            isMinifyEnabled = false
            applicationIdSuffix = ".dev"
        }

        release {
            isMinifyEnabled = true
            isShrinkResources = true
            // Layer 3: without credentials there is no signing config, not the debug one.
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            }

            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    sourceSets {
        // Unit tests live under android/tests/ instead of each module's src/test.
        getByName("test").java.setSrcDirs(listOf("../tests/app"))
        getByName("test").kotlin.setSrcDirs(listOf("../tests/app"))
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation(project(":service"))
    implementation(project(":common"))
    implementation(project(":core"))
    implementation(project(":system"))
    implementation(libs.core.splashscreen)
    implementation(libs.gson)
    implementation("dev.rikka.shizuku:api:13.1.5")
    implementation("dev.rikka.shizuku:provider:13.1.5")
    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
}
