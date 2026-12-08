plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

import java.util.Properties
import java.io.FileInputStream
import javax.inject.Inject

abstract class SyncDebugForumHtml : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val samples: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @get:Inject
    abstract val fileSystem: FileSystemOperations

    @TaskAction
    fun sync() {
        outputDirectory.get().asFile.mkdirs()
        fileSystem.sync {
            into(outputDirectory)
            from(samples) { into("flutter_assets/assets/prototypes/forum_html") }
        }
    }
}

// Release signing credentials are kept out of version control in
// `android/key.properties` (git-ignored). When the file is absent — a fresh
// clone, or a machine without the keystore — we fall back to debug signing so
// `flutter run` still works. Only real release builds require the file.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}


android {
    namespace = "com.example.y300"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    // Y300 publishes one arm64 APK. Keep the canonical Gradle artifact
    // self-describing without `--split-per-abi`, which would rewrite the
    // package versionCode with Flutter's ABI discriminator.
    setProperty(
        "archivesBaseName",
        "y300-v${flutter.versionName}-android-arm64-v8a",
    )

    compileOptions {
        // flutter_local_notifications (v21+) requires Java 8+ API desugaring.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Public application identity used by the Play Store / sideloaded installs
        // for update matching. Fixed at release — do not change once distributed.
        // (The Kotlin `namespace` above stays internal and need not match this.)
        applicationId = "com.adws.y300"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // Populated only when android/key.properties exists (real release builds).
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = keystoreProperties["storeFile"]?.let { file(it as String) }
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Use the real release keystore when configured; otherwise fall back to
            // debug signing so `flutter run --release` still works without a keystore.
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

androidComponents {
    // Keep local HTML available to Flutter's bundle lookup in debug APKs.
    onVariants(selector().withBuildType("debug")) { variant ->
        val taskName = "sync${variant.name.replaceFirstChar { it.uppercase() }}ForumHtml"
        val syncHtml = tasks.register<SyncDebugForumHtml>(taskName) {
            samples.from(rootProject.fileTree("../assets/prototypes/forum_html") { include("*.html") })
        }
        variant.sources.assets?.addGeneratedSourceDirectory(syncHtml, SyncDebugForumHtml::outputDirectory)
    }

    // Some plugins bundle prebuilt libraries for every Android ABI. Filter those
    // libraries only from release variants so local x86/x86_64 emulator builds
    // keep working while the published APK remains truly arm64-only.
    onVariants(selector().withBuildType("release")) { variant ->
        variant.packaging.jniLibs.excludes.addAll(
            "lib/armeabi-v7a/**",
            "lib/x86/**",
            "lib/x86_64/**",
        )
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Required by flutter_local_notifications when core library desugaring is on.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
