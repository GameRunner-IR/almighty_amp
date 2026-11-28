import com.android.build.api.dsl.LibraryExtension

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    plugins.withId("com.android.library") {
        extensions.configure<LibraryExtension> {
            if (namespace == null) {
                val manifest = file("src/main/AndroidManifest.xml")
                if (manifest.exists()) {
                    val packageName =
                        Regex("""package="([^"]+)"""").find(manifest.readText())?.groupValues?.get(1)
                    if (packageName != null) {
                        namespace = packageName
                    }
                }
            }
        }
        // A few unmaintained hosted plugins still declare compileSdk 31/33 in
        // their own build files while resolving AndroidX dependencies that
        // require API 34+. Normalize only the compileSdk used for metadata so
        // AGP's AAR checks match the app's compileSdk; minSdk is untouched.
        extensions.configure<com.android.build.api.variant.LibraryAndroidComponentsExtension> {
            finalizeDsl { libraryExtension: LibraryExtension ->
                if (libraryExtension.compileSdk == null || libraryExtension.compileSdk!! < 36) {
                    libraryExtension.compileSdk = 36
                }
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
