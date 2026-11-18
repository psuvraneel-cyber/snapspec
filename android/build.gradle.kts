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
    val fixNamespace = {
        val ext = extensions.findByName("android")
        if (ext != null) {
            try {
                val getNamespace = ext.javaClass.getMethod("getNamespace")
                if (getNamespace.invoke(ext) == null) {
                    val setNamespace = ext.javaClass.getMethod("setNamespace", String::class.java)
                    if (name.contains("isar")) {
                        setNamespace.invoke(ext, "dev.isar.isar_flutter_libs")
                    } else {
                        setNamespace.invoke(ext, "com.suvraneel.${name.replace('-', '_')}")
                    }
                }
            } catch (_: Exception) {
            }
        }
    }
    if (state.executed) {
        fixNamespace()
    } else {
        afterEvaluate {
            fixNamespace()
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
