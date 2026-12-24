package tech.taicheng.keeva

import java.io.File
import org.junit.Assert.assertTrue
import org.junit.Test

class AndroidProguardConfigTest {
    @Test
    fun releaseKeepsRustCertificateVerifierJniSymbols() {
        val appDir = File(requireNotNull(System.getProperty("user.dir")))
        val rules = File(appDir, "proguard-rules.pro").readText()
        val build = File(appDir, "build.gradle.kts").readText()
        assertTrue(rules.contains("-keep class org.rustls.platformverifier.** { *; }"))
        assertTrue(rules.contains("-keep class tech.taicheng.keeva.AndroidPlatformHost { *; }"))
        assertTrue(rules.contains("-keep class tech.taicheng.keeva.SystemAutofillNative { *; }"))
        assertTrue(build.contains("proguardFile(\"proguard-rules.pro\")"))
    }
}
