package tech.taicheng.keeva

import android.content.Intent
import android.provider.Settings
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.w3c.dom.Element

class PackageInstallerHelperTest {
    @get:Rule
    val tempFolder = TemporaryFolder()

    private class FakeInstallEnv(
        override val packageName: String = "tech.taicheng.keeva",
        override val filesDir: File,
        override val noBackupFilesDir: File,
        override val cacheDir: File,
        var canInstall: Boolean = true,
    ) : PackageInstallEnv {
        var lastAuthority: String? = null
        var lastStagedFile: File? = null
        val settingsLaunches = mutableListOf<UnknownSourcesLaunchSpec>()
        val installerLaunches = mutableListOf<ApkInstallLaunchSpec>()

        override fun canRequestPackageInstalls(): Boolean = canInstall

        override fun contentUriForFile(authority: String, file: File): String {
            lastAuthority = authority
            lastStagedFile = file
            return "content://$authority/updates/${file.name}"
        }

        override fun launchUnknownSourcesSettings(spec: UnknownSourcesLaunchSpec) {
            settingsLaunches += spec
        }

        override fun launchApkInstaller(spec: ApkInstallLaunchSpec) {
            installerLaunches += spec
        }
    }

    private fun newEnv(canInstall: Boolean = true): FakeInstallEnv {
        val filesDir = tempFolder.newFolder("files")
        val noBackupFilesDir = tempFolder.newFolder("no_backup")
        val cacheDir = tempFolder.newFolder("cache")
        return FakeInstallEnv(
            filesDir = filesDir,
            noBackupFilesDir = noBackupFilesDir,
            cacheDir = cacheDir,
            canInstall = canInstall,
        )
    }

    @Test
    fun rejectsUnsupportedKind() {
        val env = newEnv()
        val apk = File(env.filesDir, "update.apk").apply { writeText("apk-bytes") }
        val helper = PackageInstallerHelper(env)

        assertEquals(
            AndroidPlatformHost.OP_ERR_UNSUPPORTED,
            helper.installPackage(apk.absolutePath, "linux_deb").status,
        )
        assertEquals(
            AndroidPlatformHost.OP_ERR_UNSUPPORTED,
            helper.installPackage(apk.absolutePath, "linux_tar_gz").status,
        )
        assertEquals(
            AndroidPlatformHost.OP_ERR_UNSUPPORTED,
            helper.installPackage(apk.absolutePath, "").status,
        )
        assertTrue(env.settingsLaunches.isEmpty())
        assertTrue(env.installerLaunches.isEmpty())
    }

    @Test
    fun rejectsMissingNonApkDirectoryAndTraversalPaths() {
        val env = newEnv()
        val outsideDir = tempFolder.newFolder("outside")
        val outsideApk = File(outsideDir, "evil.apk").apply { writeText("evil") }
        val siblingPrefixDir = File(env.cacheDir.parentFile, "${env.cacheDir.name}2").apply { mkdirs() }
        val siblingApk = File(siblingPrefixDir, "evil.apk").apply { writeText("evil") }
        val zipFile = File(env.filesDir, "update.zip").apply { writeText("zip") }
        val dirNamedApk = File(env.filesDir, "folder.apk").apply { mkdirs() }
        val missingApk = File(env.filesDir, "missing.apk")
        val helper = PackageInstallerHelper(env)

        assertEquals(
            AndroidPlatformHost.OP_ERR_NOT_FOUND,
            helper.installPackage(missingApk.absolutePath, "android_apk").status,
        )
        assertEquals(
            AndroidPlatformHost.OP_ERR_INVALID_REFERENCE,
            helper.installPackage(zipFile.absolutePath, "android_apk").status,
        )
        assertEquals(
            AndroidPlatformHost.OP_ERR_INVALID_REFERENCE,
            helper.installPackage(dirNamedApk.absolutePath, "android_apk").status,
        )
        assertEquals(
            AndroidPlatformHost.OP_ERR_INVALID_REFERENCE,
            helper.installPackage(outsideApk.absolutePath, "android_apk").status,
        )
        assertEquals(
            AndroidPlatformHost.OP_ERR_INVALID_REFERENCE,
            helper.installPackage(
                "${env.filesDir.absolutePath}/../outside/evil.apk",
                "android_apk",
            ).status,
        )
        assertEquals(
            AndroidPlatformHost.OP_ERR_INVALID_REFERENCE,
            helper.installPackage(
                "${env.noBackupFilesDir.absolutePath}/../outside/evil.apk",
                "android_apk",
            ).status,
        )
        assertEquals(
            AndroidPlatformHost.OP_ERR_INVALID_REFERENCE,
            helper.installPackage(siblingApk.absolutePath, "android_apk").status,
        )
        assertEquals(
            AndroidPlatformHost.OP_ERR_INVALID_REFERENCE,
            helper.installPackage("relative/update.apk", "android_apk").status,
        )
        assertEquals(
            AndroidPlatformHost.OP_ERR_INVALID_REFERENCE,
            helper.installPackage("", "android_apk").status,
        )
        assertEquals(
            AndroidPlatformHost.OP_ERR_INVALID_REFERENCE,
            helper.installPackage("${env.filesDir.absolutePath}/bad\n.apk", "android_apk").status,
        )
        assertTrue(env.installerLaunches.isEmpty())
    }

    @Test
    fun stagesApkRemovesStaleApksAndHandlesInPlaceSource() {
        val env = newEnv(canInstall = true)
        val updatesDir = File(env.cacheDir, "updates").apply { mkdirs() }
        val staleApk = File(updatesDir, "old.apk").apply { writeText("old") }
        val sourceApk = File(env.filesDir, "keeva v1.2.3.apk").apply { writeText("new-apk-content") }
        val helper = PackageInstallerHelper(env)

        val result = helper.installPackage(sourceApk.absolutePath, "android_apk")
        assertEquals(AndroidPlatformHost.OP_OK, result.status)
        assertFalse(staleApk.exists())

        val staged = env.lastStagedFile
        assertNotNull(staged)
        assertEquals(updatesDir.canonicalFile, staged!!.parentFile?.canonicalFile)
        assertEquals("keeva_v1.2.3.apk", staged.name)
        assertEquals("new-apk-content", staged.readText())

        // Re-running with source already at staged destination keeps file intact and removes new stale APKs.
        val staleApk2 = File(updatesDir, "stale2.apk").apply { writeText("stale2") }
        val second = helper.installPackage(staged.absolutePath, "android_apk")
        assertEquals(AndroidPlatformHost.OP_OK, second.status)
        assertFalse(staleApk2.exists())
        assertTrue(staged.exists())
        assertEquals("new-apk-content", staged.readText())
    }

    @Test
    fun missingUnknownSourcesPermissionOpensSettingsAndReturnsPermissionRequired() {
        val env = newEnv(canInstall = false)
        val sourceApk = File(env.filesDir, "update.apk").apply { writeText("apk-data") }
        val helper = PackageInstallerHelper(env)

        val result = helper.installPackage(sourceApk.absolutePath, "android_apk")
        assertEquals(AndroidPlatformHost.OP_OK, result.status)

        val json = JSONObject(result.payload!!.decodeToString())
        assertEquals("permission_required", json.getString("status"))

        assertNull(env.lastAuthority)
        assertTrue(env.installerLaunches.isEmpty())
        assertEquals(1, env.settingsLaunches.size)
        val settings = env.settingsLaunches.single()
        assertEquals(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, settings.action)
        assertEquals("package:tech.taicheng.keeva", settings.dataUri)
        assertEquals(Intent.FLAG_ACTIVITY_NEW_TASK, settings.flags)
    }

    @Test
    fun grantedPermissionUsesFileProviderAndLaunchesActionViewInstaller() {
        val env = newEnv(canInstall = true)
        val sourceApk = File(env.filesDir, "keeva-release.apk").apply { writeText("apk-bytes") }
        val helper = PackageInstallerHelper(env)

        val result = helper.installPackage(sourceApk.absolutePath, "android_apk")
        assertEquals(AndroidPlatformHost.OP_OK, result.status)

        val json = JSONObject(result.payload!!.decodeToString())
        assertEquals("launched", json.getString("status"))
        assertFalse(json.getBoolean("needs_termination"))

        assertEquals("tech.taicheng.keeva.update.fileprovider", env.lastAuthority)
        assertTrue(env.settingsLaunches.isEmpty())
        assertEquals(1, env.installerLaunches.size)
        val launch = env.installerLaunches.single()
        assertEquals(Intent.ACTION_VIEW, launch.action)
        assertEquals("content://tech.taicheng.keeva.update.fileprovider/updates/keeva-release.apk", launch.contentUri)
        assertEquals("application/vnd.android.package-archive", launch.mimeType)
        assertTrue((launch.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0)
        assertTrue((launch.flags and Intent.FLAG_ACTIVITY_NEW_TASK) != 0)
    }

    @Test
    fun androidManifestAndUpdateFilePathsAreProperlyScoped() {
        val appDir = File(requireNotNull(System.getProperty("user.dir")))
        val manifestFile = File(appDir, "src/main/AndroidManifest.xml")
        val pathsFile = File(appDir, "src/main/res/xml/update_file_paths.xml")
        assertTrue(manifestFile.isFile)
        assertTrue(pathsFile.isFile)

        val dbf = DocumentBuilderFactory.newInstance().apply {
            isNamespaceAware = true
        }
        val androidNs = "http://schemas.android.com/apk/res/android"

        val manifestDoc = dbf.newDocumentBuilder().parse(manifestFile)
        val permissions = manifestDoc.getElementsByTagName("uses-permission")
        var hasInstallPermission = false
        for (i in 0 until permissions.length) {
            val el = permissions.item(i) as Element
            if (el.getAttributeNS(androidNs, "name") == "android.permission.REQUEST_INSTALL_PACKAGES") {
                hasInstallPermission = true
            }
        }
        assertTrue("Expected REQUEST_INSTALL_PACKAGES permission", hasInstallPermission)

        val providers = manifestDoc.getElementsByTagName("provider")
        var matchedProvider: Element? = null
        for (i in 0 until providers.length) {
            val el = providers.item(i) as Element
            if (el.getAttributeNS(androidNs, "name") == "androidx.core.content.FileProvider") {
                matchedProvider = el
            }
        }
        assertNotNull("Expected androidx.core.content.FileProvider", matchedProvider)
        assertEquals("\${applicationId}.update.fileprovider", matchedProvider!!.getAttributeNS(androidNs, "authorities"))
        assertEquals("false", matchedProvider.getAttributeNS(androidNs, "exported"))
        assertEquals("true", matchedProvider.getAttributeNS(androidNs, "grantUriPermissions"))

        val metaNodes = matchedProvider.getElementsByTagName("meta-data")
        assertEquals(1, metaNodes.length)
        val meta = metaNodes.item(0) as Element
        assertEquals("android.support.FILE_PROVIDER_PATHS", meta.getAttributeNS(androidNs, "name"))
        assertEquals("@xml/update_file_paths", meta.getAttributeNS(androidNs, "resource"))

        val pathsDoc = dbf.newDocumentBuilder().parse(pathsFile)
        val root = pathsDoc.documentElement
        assertEquals("paths", root.tagName)
        val childElements = buildList {
            for (i in 0 until root.childNodes.length) {
                val node = root.childNodes.item(i)
                if (node is Element) add(node)
            }
        }
        assertEquals(1, childElements.size)
        val cachePath = childElements.single()
        assertEquals("cache-path", cachePath.tagName)
        assertEquals("updates", cachePath.getAttribute("name"))
        assertEquals("updates/", cachePath.getAttribute("path"))
    }

    @Test
    fun stagesAndLaunchesApkDownloadedUnderNoBackupSupportDir() {
        val env = newEnv(canInstall = true)
        val updatesSubdir = File(env.noBackupFilesDir, "keeva/updates").apply { mkdirs() }
        val sourceApk = File(updatesSubdir, "Keeva-1.1.2-android-arm64.apk").apply {
            writeText("apk-bytes")
        }
        val helper = PackageInstallerHelper(env)

        val result = helper.installPackage(sourceApk.absolutePath, "android_apk")
        assertEquals(AndroidPlatformHost.OP_OK, result.status)

        val staged = env.lastStagedFile
        assertNotNull(staged)
        assertEquals(
            File(env.cacheDir, "updates").canonicalFile,
            staged!!.parentFile?.canonicalFile,
        )
        assertEquals("Keeva-1.1.2-android-arm64.apk", staged.name)
        assertEquals(1, env.installerLaunches.size)
        assertEquals(
            "content://tech.taicheng.keeva.update.fileprovider/updates/Keeva-1.1.2-android-arm64.apk",
            env.installerLaunches.single().contentUri,
        )
    }
}
