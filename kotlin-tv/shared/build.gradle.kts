plugins {
    kotlin("multiplatform")
}

kotlin {
    jvm()
    macosArm64 {
        binaries.framework {
            baseName = "PlaybackShared"
            isStatic = true
        }
    }

    sourceSets {
        val commonMain by getting
        val commonTest by getting {
            dependencies { implementation(kotlin("test")) }
        }
    }
}

tasks.withType<Test>().configureEach {
    testLogging { events("failed", "skipped") }
}