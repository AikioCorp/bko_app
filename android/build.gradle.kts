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

subprojects {
    val applyCompileSdk: (Project) -> Unit = { proj ->
        proj.plugins.withId("com.android.library") {
            val android = proj.extensions.findByName("android") as? com.android.build.gradle.BaseExtension
            android?.compileSdkVersion(36)
        }
        proj.plugins.withId("com.android.application") {
            val android = proj.extensions.findByName("android") as? com.android.build.gradle.BaseExtension
            android?.compileSdkVersion(36)
        }
    }
    if (project.state.executed) {
        applyCompileSdk(project)
    } else {
        project.afterEvaluate { applyCompileSdk(this) }
    }
}

gradle.projectsEvaluated {
    subprojects {
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            compilerOptions {
                val lang = languageVersion.orNull
                if (lang != null && lang < org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_2_1) {
                    languageVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_2_1)
                }
                val api = apiVersion.orNull
                if (api != null && api < org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_2_1) {
                    apiVersion.set(org.jetbrains.kotlin.gradle.dsl.KotlinVersion.KOTLIN_2_1)
                }
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
