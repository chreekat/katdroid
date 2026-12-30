pluginManagement {
    repositories {
        google()
        // Google's copy of Maven Central, which has no limit on how much one
        // address fetches.
        maven("https://maven-central.storage-download.googleapis.com/maven2")
    }
}

dependencyResolutionManagement {
    repositoriesMode = RepositoriesMode.FAIL_ON_PROJECT_REPOS
    repositories {
        google()
        maven("https://maven-central.storage-download.googleapis.com/maven2")
    }
}

rootProject.name = "compose-answer"
include(":app")
