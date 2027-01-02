import com.android.build.gradle.internal.api.ApkVariantOutputImpl
import org.jetbrains.kotlin.konan.properties.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val agpMajorVersion = com.android.Version.ANDROID_GRADLE_PLUGIN_VERSION
    .substringBefore('.')
    .toInt()
val builtInKotlinProperty = providers.gradleProperty("android.builtInKotlin").orNull
val isBuiltInKotlinEnabled = agpMajorVersion >= 9 &&
        (builtInKotlinProperty == null || builtInKotlinProperty.toBoolean())
if (!isBuiltInKotlinEnabled) {
    apply(plugin = "org.jetbrains.kotlin.android")
}

// The published name is the three-part version in pubspec.yaml. Android
// still needs a strictly increasing code above the legacy build 20261223.
val tvVersionName = providers.fileContents(
    rootProject.layout.projectDirectory.file("../pubspec.yaml")
).asText.get().lineSequence().first { it.startsWith("version:") }.substringAfter(':').trim()
val tvVersionCode = tvVersionName.split('.').map { it.toInt() }.let { parts ->
    require(parts.size == 3 && parts[0] in 1..209 && parts[1] in 0..99 && parts[2] in 0..99999) {
        "Expected a major.minor.patch TV release version"
    }
    parts[0] * 10_000_000 + parts[1] * 100_000 + parts[2]
}

android {
    namespace = "com.example.piliplus"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    defaultConfig {
        applicationId = "com.example.piliplus.tv"
        minSdk = flutter.minSdkVersion
        targetSdk = 37
        buildConfigField("boolean", "TV_DM_TRACE",
            (providers.gradleProperty("tvDmTrace").orNull == "true").toString())
        versionCode = tvVersionCode
        versionName = tvVersionName
    }

    packagingOptions.jniLibs.useLegacyPackaging = true
    // Both ARM system widths ship together. A developer can still explicitly
    // request x86_64 for an emulator or reproduce the 2.4.3 build matrix.
    if (providers.gradleProperty("tvIncludeX64").orNull != "true" &&
        providers.gradleProperty("split-per-abi").orNull != "true") {
        packaging.jniLibs.excludes.add("**/x86_64/*.so")
    }

    val keyProperties = Properties().also {
        val properties = rootProject.file("key.properties")
        if (properties.exists())
            it.load(properties.inputStream())
    }

    val config = keyProperties.getProperty("storeFile")?.let {
        signingConfigs.create("release") {
            storeFile = file(it)
            storePassword = keyProperties.getProperty("storePassword")
            keyAlias = keyProperties.getProperty("keyAlias")
            keyPassword = keyProperties.getProperty("keyPassword")
            enableV1Signing = true
            enableV2Signing = true
        }
    }

    buildFeatures {
        buildConfig = true
        if (project.hasProperty("dev")) {
            resValues = true
        }
    }

    buildTypes {
        all {
            signingConfig = config ?: signingConfigs["debug"]
        }
        release {
            if (project.hasProperty("dev")) {
                applicationIdSuffix = ".dev"
                resValue(
                    type = "string",
                    name = "app_name",
                    value = "PiliPlus dev",
                )
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
        debug {
            applicationIdSuffix = ".debug"
        }
    }

    applicationVariants.all {
        val variant = this
        variant.outputs.forEach { output ->
            (output as ApkVariantOutputImpl).versionCodeOverride = tvVersionCode
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_21
    }
}

flutter {
    source = "../.."
}

dependencies {
    // UCropActivity is declared directly in the app manifest. Match image_cropper.
    implementation("com.github.Yalantis:ucrop:2.2.11")
    val media3 = "1.8.0"
    implementation("androidx.media3:media3-exoplayer:$media3")
    implementation("androidx.media3:media3-exoplayer-hls:$media3")
    implementation("androidx.media3:media3-datasource-okhttp:$media3")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
}
