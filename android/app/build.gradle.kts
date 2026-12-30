import org.jetbrains.kotlin.gradle.dsl.JvmTarget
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

fun nonBlank(value: String?): String? = value?.trim()?.takeIf { it.isNotEmpty() }

val releaseStoreFile =
    nonBlank(System.getenv("KEYSTORE_PATH"))?.let { file(it) } ?: file("keystore.jks")
val releaseStorePassword =
    nonBlank(System.getenv("KEYSTORE_PASSWORD")) ?: nonBlank(localProperties.getProperty("storePassword"))
val releaseKeyAlias =
    nonBlank(System.getenv("KEY_ALIAS")) ?: nonBlank(localProperties.getProperty("keyAlias"))
val releaseKeyPassword =
    nonBlank(System.getenv("KEY_PASSWORD")) ?: nonBlank(localProperties.getProperty("keyPassword"))
val hasReleaseSigning = releaseStoreFile.exists() &&
    releaseStorePassword != null &&
    releaseKeyAlias != null &&
    releaseKeyPassword != null
val requireReleaseSigning =
    System.getenv("REQUIRE_RELEASE_SIGNING").equals("true", ignoreCase = true)
if (requireReleaseSigning && !hasReleaseSigning) {
    throw org.gradle.api.GradleException(
        "REQUIRE_RELEASE_SIGNING=true but release signing credentials " +
            "(KEYSTORE_PATH/KEYSTORE_PASSWORD/KEY_ALIAS/KEY_PASSWORD) are incomplete " +
            "or keystore file is missing.",
    )
}

gradle.taskGraph.whenReady {
    val runsReleaseTask = allTasks.any { task ->
        task.project == project &&
            task.name.contains("Release", ignoreCase = true) &&
            !task.name.contains("UnitTest", ignoreCase = true) &&
            !task.name.contains("Lint", ignoreCase = true)
    }
    if (runsReleaseTask && !hasReleaseSigning) {
        throw org.gradle.api.GradleException(
            "Release build requires release signing credentials " +
                "(KEYSTORE_PATH/KEYSTORE_PASSWORD/KEY_ALIAS/KEY_PASSWORD or local.properties) " +
                "and an existing keystore file. Refusing to fall back to debug signing.",
        )
    }
}

android {
    namespace = "com.follow.clash"
    compileSdk = libs.versions.compileSdk.get().toInt()
    ndkVersion = libs.versions.ndkVersion.get()

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        aidl = true
        buildConfig = true
    }

    defaultConfig {
        applicationId = "com.follow.clash.fork"
        minSdk = flutter.minSdkVersion
        targetSdk = libs.versions.targetSdk.get().toInt()
        versionCode = flutter.versionCode
        versionName = flutter.versionName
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
    implementation(libs.core.splashscreen)
    implementation(libs.gson)
    implementation(libs.smali.dexlib2) {
        exclude(group = "com.google.guava", module = "guava")
    }
    implementation("dev.rikka.shizuku:api:13.1.5")
    implementation("dev.rikka.shizuku:provider:13.1.5")
    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
}
