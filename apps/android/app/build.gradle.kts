plugins {
  id("com.android.application") version "9.5.3"
  id("org.jetbrains.kotlin.plugin.compose") version "2.5.0"
}

android {
  namespace = "com.youtiaomusic.app"
  compileSdk {
    version = release(37) { minorApiLevel = 1 }
  }
  defaultConfig {
    applicationId = "com.youtiaomusic.app"
    minSdk = 29
    targetSdk = 35
    versionCode = 20002
    versionName = "0.2.0"
  }
  buildFeatures { compose = true }
  compileOptions {
    sourceCompatibility = JavaVersion.VERSION_21
    targetCompatibility = JavaVersion.VERSION_21
  }
}

kotlin { jvmToolchain(21) }

dependencies {
  implementation(platform("androidx.compose:compose-bom:2026.12.00"))
  implementation("androidx.compose.material3:material3")
  implementation("androidx.compose.material:material-icons-extended")
  implementation("androidx.activity:activity-compose:1.13.1")
  implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.11.1")
  implementation("androidx.lifecycle:lifecycle-viewmodel-ktx:2.11.1")
  implementation("androidx.media3:media3-exoplayer:1.11.2")
  implementation("androidx.media3:media3-session:1.11.2")
  implementation("io.coil-kt.coil3:coil-compose:3.7.0")
  implementation("io.coil-kt.coil3:coil-network-okhttp:3.7.0")
  implementation("com.google.zxing:core:3.6.0")
  testImplementation("junit:junit:4.13.2")
  testImplementation("org.json:json:20261213")
}
