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

// AGP 9 的 lint（CommentDetector）在当前 Kotlin 2.4 工具链上会对插件源码
// 抛 NoSuchMethodError（JavaDocParser.parseDataItem），导致 release 构建的
// lintVital* 任务失败。lint 只做静态检查、不参与产物，这里对 release 构建跳过；
// 代码质量由 `flutter analyze` 与 `flutter test` 把关。
subprojects {
    tasks.matching { it.name.startsWith("lintVital") }.configureEach {
        enabled = false
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
