import java.io.File

val releaseName: String = "acai"
var uploads = 0

data class Target(val name: String, val archive: String)

class Uploader {
    var retries: Int = 3

    fun upload(target: Target): Boolean {
        retries -= 1
        return File(target.archive).exists()
    }
}

fun targets(): List<Target> = listOf(Target("cli", "acai.zip"))

val uploader = Uploader()

for (target in targets()) {
    if (uploader.upload(target)) {
        uploads += 1
    }
}

println("$releaseName: $uploads")
