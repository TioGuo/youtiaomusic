plugins {
  id("com.android.application") version "8.9.2"
  id("org.jetbrains.kotlin.android") version "2.1.20"
  id("org.jetbrains.kotlin.plugin.compose") version "2.1.20"
}

android {
  namespace = "com.youtiaomusic.app"
  compileSdk = 35
  defaultConfig {
    applicationId = "com.youtiaomusic.app"
    minSdk = 29
    targetSdk = 35
    versionCode = 20001
    versionName = "0.2.0-alpha.1"
  }
  buildFeatures { compose = true }
  compileOptions {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
  }
}

kotlin { jvmToolchain(17) }

dependencies {
  implementation(platform("androidx.compose:compose-bom:2025.04.01"))
  implementation("androidx.compose.material3:material3")
  implementation("androidx.compose.material:material-icons-extended")
  implementation("androidx.activity:activity-compose:1.10.1")
  implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
  implementation("androidx.lifecycle:lifecycle-viewmodel-ktx:2.8.7")
  implementation("androidx.media3:media3-exoplayer:1.6.1")
  implementation("androidx.media3:media3-session:1.6.1")
  implementation("io.coil-kt:coil-compose:2.7.0")
  implementation("com.google.zxing:core:3.5.3")
  testImplementation("junit:junit:4.13.2")
}
