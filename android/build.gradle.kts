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
    project.evaluationDependsOn(":app")
}


// Flutter 3.50 auto-applies KGP only to plugins whose build scripts don't
// mention it. file_picker 11 guards KGP behind an AGP-version check, which
// tricks Flutter's source scan on AGP 9 while the plugin still needs Kotlin.
// Apply KGP as soon as each Android library is attached (idempotently).
subprojects {
    val subproject = this
    plugins.withId("com.android.library") {
        if (!subproject.plugins.hasPlugin("org.jetbrains.kotlin.android")) {
            subproject.pluginManager.apply("org.jetbrains.kotlin.android")
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
