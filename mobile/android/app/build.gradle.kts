import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: the upload key. android/key.properties (git-ignored) holds the keystore path and passwords;
// without it the release build falls back to the debug key (fine for local runs, rejected by Google Play).
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

// Local testing of a release build only: -PlocalTestHttp=10.0.2.2,192.168.1.20 lets the app reach a plain-HTTP
// backend on those hosts. Never pass it for a build that goes to the store (those stay HTTPS-only).
val localTestHttp = (project.findProperty("localTestHttp") as String?)
    ?.split(",")?.map { it.trim() }?.filter { it.isNotEmpty() }.orEmpty()

android {
    namespace = "com.prolinkcareers.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.prolinkcareers.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // App links: the website's domain (the host in the backend's WEB_BASE_URL), so the reset-password and
        // confirm-email links in our emails open the app. Set it with `flutter build apk -PappLinkHost=…`, an
        // appLinkHost=… line in android/gradle.properties, or APP_LINK_HOST. See mobile/app_links/README.md.
        manifestPlaceholders["appLinkHost"] =
            (project.findProperty("appLinkHost") as String?) ?: System.getenv("APP_LINK_HOST") ?: "app-links.invalid"
    }

    signingConfigs {
        if (keystoreProperties.containsKey("storeFile")) {
            create("upload") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("upload") ?: signingConfigs.getByName("debug")
        }
    }

    if (localTestHttp.isNotEmpty()) {
        val resDir = layout.buildDirectory.dir("generated/local-test-http/res").get().asFile
        val xml = listOf(
            "<?xml version=\"1.0\" encoding=\"utf-8\"?>",
            "<!-- Generated for a local test build (-PlocalTestHttp). Not for the store. -->",
            "<network-security-config>",
            "    <base-config cleartextTrafficPermitted=\"false\" />",
            "    <domain-config cleartextTrafficPermitted=\"true\">",
        ) + localTestHttp.map { "        <domain includeSubdomains=\"false\">$it</domain>" } + listOf(
            "    </domain-config>",
            "</network-security-config>",
        )
        File(resDir, "xml").mkdirs()
        File(resDir, "xml/network_security_config.xml").writeText(xml.joinToString("\n", postfix = "\n"))
        sourceSets.getByName("release").res.srcDir(resDir)
        logger.warn("WARNING: release build allows plain HTTP to $localTestHttp (local testing only, not for the store)")
    }
}

flutter {
    source = "../.."
}
