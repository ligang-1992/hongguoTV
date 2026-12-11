pluginManagement { repositories { mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement { repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS); repositories { mavenCentral() } }
rootProject.name = "HongguoMac"
include(":core", ":desktop", ":shared")
project(":core").projectDir = file("../kotlin-tv/core")
project(":desktop").projectDir = file("backend")
project(":shared").projectDir = file("../kotlin-tv/shared")
