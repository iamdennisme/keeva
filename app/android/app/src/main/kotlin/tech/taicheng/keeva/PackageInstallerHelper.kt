package tech.taicheng.keeva

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.core.content.FileProvider
import org.json.JSONObject
import java.io.File
import java.io.IOException

internal data class UnknownSourcesLaunchSpec(
    val action: String,
    val dataUri: String,
    val flags: Int,
)

internal data class ApkInstallLaunchSpec(
    val action: String,
    val contentUri: String,
    val mimeType: String,
    val flags: Int,
)

internal data class InstallDispatchResult(
    val status: Int,
    val payload: ByteArray? = null,
)

internal interface PackageInstallEnv {
    val packageName: String
    val filesDir: File
    val noBackupFilesDir: File
    val cacheDir: File
    fun canRequestPackageInstalls(): Boolean
    fun contentUriForFile(authority: String, file: File): String
    fun launchUnknownSourcesSettings(spec: UnknownSourcesLaunchSpec)
    fun launchApkInstaller(spec: ApkInstallLaunchSpec)
}

internal class AndroidPackageInstallEnv(
    private val context: Context,
) : PackageInstallEnv {
    override val packageName: String
        get() = context.packageName

    override val filesDir: File
        get() = context.filesDir

    override val noBackupFilesDir: File
        get() = context.noBackupFilesDir

    override val cacheDir: File
        get() = context.cacheDir

    override fun canRequestPackageInstalls(): Boolean =
        context.packageManager.canRequestPackageInstalls()

    override fun contentUriForFile(authority: String, file: File): String =
        FileProvider.getUriForFile(context, authority, file).toString()

    override fun launchUnknownSourcesSettings(spec: UnknownSourcesLaunchSpec) {
        val intent = Intent(spec.action, Uri.parse(spec.dataUri)).apply {
            addFlags(spec.flags)
        }
        context.startActivity(intent)
    }

    override fun launchApkInstaller(spec: ApkInstallLaunchSpec) {
        val intent = Intent(spec.action).apply {
            setDataAndType(Uri.parse(spec.contentUri), spec.mimeType)
            addFlags(spec.flags)
        }
        context.startActivity(intent)
    }
}

internal class PackageInstallerHelper(
    private val env: PackageInstallEnv,
) {
    fun installPackage(packagePath: String, kind: String): InstallDispatchResult {
        if (kind != KIND_ANDROID_APK) {
            return InstallDispatchResult(AndroidPlatformHost.OP_ERR_UNSUPPORTED)
        }
        if (packagePath.isBlank() || hasControlChars(packagePath)) {
            return InstallDispatchResult(AndroidPlatformHost.OP_ERR_INVALID_REFERENCE)
        }
        if (!packagePath.lowercase().endsWith(APK_EXTENSION)) {
            return InstallDispatchResult(AndroidPlatformHost.OP_ERR_INVALID_REFERENCE)
        }

        val sourceFile = File(packagePath)
        if (!sourceFile.isAbsolute) {
            return InstallDispatchResult(AndroidPlatformHost.OP_ERR_INVALID_REFERENCE)
        }

        val canonicalSource: File
        val canonicalFilesDir: File
        val canonicalNoBackupFilesDir: File
        val canonicalCacheDir: File
        try {
            canonicalSource = sourceFile.canonicalFile
            canonicalFilesDir = env.filesDir.canonicalFile
            canonicalNoBackupFilesDir = env.noBackupFilesDir.canonicalFile
            canonicalCacheDir = env.cacheDir.canonicalFile
        } catch (_: IOException) {
            return InstallDispatchResult(AndroidPlatformHost.OP_ERR_IO)
        }

        if (!isInsideDirectory(canonicalSource, canonicalFilesDir) &&
            !isInsideDirectory(canonicalSource, canonicalNoBackupFilesDir) &&
            !isInsideDirectory(canonicalSource, canonicalCacheDir)
        ) {
            return InstallDispatchResult(AndroidPlatformHost.OP_ERR_INVALID_REFERENCE)
        }

        if (!canonicalSource.exists()) {
            return InstallDispatchResult(AndroidPlatformHost.OP_ERR_NOT_FOUND)
        }
        if (!canonicalSource.isFile) {
            return InstallDispatchResult(AndroidPlatformHost.OP_ERR_INVALID_REFERENCE)
        }

        val stagedFile = try {
            stageApkIntoUpdatesCache(canonicalSource, canonicalCacheDir)
        } catch (_: IOException) {
            return InstallDispatchResult(AndroidPlatformHost.OP_ERR_IO)
        } catch (_: SecurityException) {
            return InstallDispatchResult(AndroidPlatformHost.OP_ERR_PERMISSION_DENIED)
        }

        if (!env.canRequestPackageInstalls()) {
            return try {
                env.launchUnknownSourcesSettings(
                    UnknownSourcesLaunchSpec(
                        action = Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        dataUri = "package:${env.packageName}",
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK,
                    ),
                )
                val payload = JSONObject()
                    .put("status", "permission_required")
                    .toString()
                    .toByteArray(Charsets.UTF_8)
                InstallDispatchResult(AndroidPlatformHost.OP_OK, payload)
            } catch (_: SecurityException) {
                InstallDispatchResult(AndroidPlatformHost.OP_ERR_PERMISSION_DENIED)
            } catch (_: ActivityNotFoundException) {
                InstallDispatchResult(AndroidPlatformHost.OP_ERR_FAILED)
            } catch (_: RuntimeException) {
                InstallDispatchResult(AndroidPlatformHost.OP_ERR_FAILED)
            }
        }

        return try {
            val authority = "${env.packageName}$FILE_PROVIDER_AUTHORITY_SUFFIX"
            val contentUri = env.contentUriForFile(authority, stagedFile)
            env.launchApkInstaller(
                ApkInstallLaunchSpec(
                    action = Intent.ACTION_VIEW,
                    contentUri = contentUri,
                    mimeType = APK_MIME_TYPE,
                    flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK,
                ),
            )
            val payload = JSONObject()
                .put("status", "launched")
                .put("needs_termination", false)
                .toString()
                .toByteArray(Charsets.UTF_8)
            InstallDispatchResult(AndroidPlatformHost.OP_OK, payload)
        } catch (_: SecurityException) {
            InstallDispatchResult(AndroidPlatformHost.OP_ERR_PERMISSION_DENIED)
        } catch (_: ActivityNotFoundException) {
            InstallDispatchResult(AndroidPlatformHost.OP_ERR_FAILED)
        } catch (_: RuntimeException) {
            InstallDispatchResult(AndroidPlatformHost.OP_ERR_FAILED)
        }
    }

    private fun stageApkIntoUpdatesCache(canonicalSource: File, canonicalCacheDir: File): File {
        val updatesDir = File(canonicalCacheDir, UPDATES_DIR_NAME)
        if (!updatesDir.exists() && !updatesDir.mkdirs()) {
            throw IOException("Failed to create updates cache directory")
        }
        if (!updatesDir.isDirectory) {
            throw IOException("Updates cache path is not a directory")
        }
        val canonicalUpdatesDir = updatesDir.canonicalFile
        if (!isInsideDirectory(canonicalUpdatesDir, canonicalCacheDir)) {
            throw IOException("Updates cache directory escaped cacheDir")
        }

        val safeName = sanitizeApkFilename(canonicalSource.name)
        val destination = File(canonicalUpdatesDir, safeName)
        val canonicalDestination = destination.canonicalFile
        if (!isInsideDirectory(canonicalDestination, canonicalUpdatesDir)) {
            throw IOException("Staged APK path escaped updates directory")
        }

        val sameFile = canonicalSource == canonicalDestination
        canonicalUpdatesDir.listFiles()?.forEach { child ->
            if (child.isFile && (!sameFile || child.canonicalFile != canonicalDestination)) {
                child.delete()
            }
        }
        if (!sameFile) {
            canonicalSource.copyTo(canonicalDestination, overwrite = true)
        }
        return canonicalDestination
    }

    companion object {
        const val KIND_ANDROID_APK = "android_apk"
        const val APK_EXTENSION = ".apk"
        const val UPDATES_DIR_NAME = "updates"
        const val FILE_PROVIDER_AUTHORITY_SUFFIX = ".update.fileprovider"
        const val APK_MIME_TYPE = "application/vnd.android.package-archive"

        private fun hasControlChars(text: String): Boolean =
            text.any { it.code < 0x20 || it.code == 0x7F }

        private fun isInsideDirectory(target: File, root: File): Boolean {
            val rootPath = root.toPath().normalize()
            val targetPath = target.toPath().normalize()
            return targetPath != rootPath && targetPath.startsWith(rootPath)
        }

        internal fun sanitizeApkFilename(rawName: String): String {
            val cleaned = rawName
                .map { ch ->
                    if (ch in 'a'..'z' || ch in 'A'..'Z' || ch in '0'..'9' ||
                        ch == '.' || ch == '_' || ch == '-'
                    ) {
                        ch
                    } else {
                        '_'
                    }
                }
                .joinToString("")
                .trimStart('.')
            val withExt = if (cleaned.lowercase().endsWith(APK_EXTENSION)) {
                cleaned
            } else {
                "$cleaned$APK_EXTENSION"
            }
            return if (withExt.length <= APK_EXTENSION.length) "update$APK_EXTENSION" else withExt
        }
    }
}
