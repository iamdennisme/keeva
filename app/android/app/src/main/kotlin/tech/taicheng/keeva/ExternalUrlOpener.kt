package tech.taicheng.keeva

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import java.net.URI
import java.net.URISyntaxException

internal interface ExternalUrlPort {
    fun open(url: String): Boolean
}

private const val MAX_EXTERNAL_URL_BYTES = 16 * 1024

internal fun isAllowedExternalUrl(raw: String): Boolean {
    if (raw.isBlank()) return false
    if (raw.toByteArray(Charsets.UTF_8).size > MAX_EXTERNAL_URL_BYTES) return false
    if (raw.any { it.code < 0x20 || it.code == 0x7F || it.isISOControl() || it.isWhitespace() }) {
        return false
    }
    val sep = raw.indexOf("://")
    if (sep <= 0) return false
    val rawScheme = raw.substring(0, sep).lowercase()
    if (rawScheme != "http" && rawScheme != "https") return false
    val restStart = sep + 3
    var authorityEnd = raw.length
    for (i in restStart until raw.length) {
        val ch = raw[i]
        if (ch == '/' || ch == '?' || ch == '#') {
            authorityEnd = i
            break
        }
    }
    val authority = raw.substring(restStart, authorityEnd)
    if (authority.isEmpty() || authority.contains('@') || authority.contains('\\')) {
        return false
    }
    val portSlice: String? = if (authority.startsWith('[')) {
        val close = authority.indexOf(']')
        if (close <= 1) return false
        val tail = authority.substring(close + 1)
        when {
            tail.isEmpty() -> null
            tail.startsWith(':') -> tail.substring(1)
            else -> return false
        }
    } else {
        val colon = authority.indexOf(':')
        if (colon >= 0) {
            if (colon == 0) return false
            authority.substring(colon + 1)
        } else {
            null
        }
    }
    if (!portSlice.isNullOrEmpty()) {
        var portValue = 0
        for (ch in portSlice) {
            if (ch < '0' || ch > '9') return false
            portValue = portValue * 10 + (ch - '0')
            if (portValue > 65535) return false
        }
        if (portValue < 1) return false
    }
    val parsed = try {
        URI(raw)
    } catch (_: URISyntaxException) {
        return false
    }
    if (parsed.isOpaque) return false
    val scheme = parsed.scheme?.lowercase() ?: return false
    if (scheme != "http" && scheme != "https") return false
    if (parsed.rawUserInfo != null || parsed.userInfo != null) return false
    if (parsed.port != -1 && parsed.port !in 1..65535) return false
    return !parsed.host.isNullOrBlank()
}

internal class AndroidExternalUrlOpener(
    private val context: Context,
) : ExternalUrlPort {
    override fun open(url: String): Boolean {
        if (!isAllowedExternalUrl(url)) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }
}
