package tech.taicheng.keeva

import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element

class AndroidStringsParityTest {
    private fun readStrings(relativePath: String): Map<String, String> {
        val appDir = File(requireNotNull(System.getProperty("user.dir")))
        val file = File(appDir, relativePath)
        assertTrue("Missing resource file: ${file.path}", file.isFile)
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val nodes = doc.getElementsByTagName("string")
        val map = LinkedHashMap<String, String>()
        for (i in 0 until nodes.length) {
            val element = nodes.item(i) as Element
            val name = element.getAttribute("name")
            assertTrue("Empty string name in $relativePath", name.isNotBlank())
            assertFalse("Duplicate string key '$name' in $relativePath", map.containsKey(name))
            map[name] = element.textContent ?: ""
        }
        return map
    }

    private fun containsCjk(value: String): Boolean = value.any { ch ->
        val block = Character.UnicodeBlock.of(ch)
        block == Character.UnicodeBlock.CJK_UNIFIED_IDEOGRAPHS ||
            block == Character.UnicodeBlock.CJK_UNIFIED_IDEOGRAPHS_EXTENSION_A ||
            block == Character.UnicodeBlock.CJK_SYMBOLS_AND_PUNCTUATION
    }

    @Test
    fun defaultEnglishAndZhStringsHaveExactKeyParityAndNonEmptyValues() {
        val en = readStrings("src/main/res/values/strings.xml")
        val zh = readStrings("src/main/res/values-zh/strings.xml")

        assertTrue("values/strings.xml must not be empty", en.isNotEmpty())
        assertEquals("values/strings.xml and values-zh/strings.xml keys must match 1:1", en.keys, zh.keys)

        for ((key, value) in en) {
            assertTrue("Blank default English value for '$key'", value.isNotBlank())
            assertFalse("Default English string '$key' must not contain CJK: $value", containsCjk(value))
        }
        for ((key, value) in zh) {
            assertTrue("Blank zh value for '$key'", value.isNotBlank())
            if (key != "credential_entry_fallback_title") {
                assertTrue("Expected Chinese text for '$key': $value", containsCjk(value))
            }
        }
    }
}
