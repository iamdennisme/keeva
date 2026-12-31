package tech.taicheng.keeva

import android.app.Activity
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.view.autofill.AutofillManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

internal sealed interface DispatchResult {
    data class Success(val value: Any?) : DispatchResult
    data class Error(
        val code: String,
        val message: String? = null,
        val details: Any? = null,
    ) : DispatchResult
    data object NotImplemented : DispatchResult
}

internal enum class BrowserThirdPartyAutofillState(val wire: String) {
    ENABLED("enabled"),
    DISABLED("disabled"),
}

internal data class ThirdPartyBrowserSpec(
    val packageName: String,
    val displayName: String,
)

internal data class BrowserThirdPartyAutofillStatus(
    val packageName: String,
    val displayName: String,
    val state: BrowserThirdPartyAutofillState,
) {
    fun toWireMap(): Map<String, String> = mapOf(
        "packageName" to packageName,
        "displayName" to displayName,
        "state" to state.wire,
    )
}

internal data class SystemFillStatusSnapshot(
    val autofillEnabled: Boolean,
    val browsers: List<BrowserThirdPartyAutofillStatus> = emptyList(),
) {
    fun toWireMap(): Map<String, Any?> = mapOf(
        "autofillEnabled" to autofillEnabled,
        "browsers" to browsers.map(BrowserThirdPartyAutofillStatus::toWireMap),
    )
}

/** Structured result of `completeFill` sent to Flutter. Never carries credentials. */
internal object SystemFillOutcome {
    fun done(): Map<String, Any?> = mapOf("status" to "done")

    fun fromConfirm(response: SystemFillConfirmResponse): Map<String, Any?> = when (response) {
        is SystemFillConfirmResponse.Confirmed -> done()
        is SystemFillConfirmResponse.NeedsConfirmation -> mapOf(
            "status" to "needsConfirmation",
            "targetLabel" to response.targetLabel,
            "entryTitle" to response.entryTitle,
        )
        SystemFillConfirmResponse.Locked -> mapOf("status" to "locked")
        SystemFillConfirmResponse.InvalidToken -> mapOf("status" to "invalidToken")
        SystemFillConfirmResponse.Expired -> mapOf("status" to "expired")
        SystemFillConfirmResponse.Unavailable -> mapOf("status" to "unavailable")
    }

    fun fromRelease(response: SystemFillReleaseResponse): Map<String, Any?> = when (response) {
        is SystemFillReleaseResponse.Released -> done()
        is SystemFillReleaseResponse.NeedsConfirmation -> buildMap {
            put("status", "needsConfirmation")
            put("targetLabel", response.targetLabel)
            put("entryTitle", response.entryTitle)
            if (response.rememberAppId != null) {
                put("rememberAppId", response.rememberAppId)
            }
        }
        SystemFillReleaseResponse.Locked -> mapOf("status" to "locked")
        SystemFillReleaseResponse.InvalidToken -> mapOf("status" to "invalidToken")
        SystemFillReleaseResponse.Expired -> mapOf("status" to "expired")
        SystemFillReleaseResponse.Unavailable -> mapOf("status" to "unavailable")
    }

    /**
     * Releases [entryToken] through [backend] and, on success, lets [onReleased] consume
     * the credentials. Only calls [SystemAutofillBackend.confirm] after explicit [confirmed].
     */
    fun confirmAndRelease(
        backend: SystemAutofillBackend,
        entryToken: String,
        confirmed: Boolean,
        nowMs: Long,
        rememberApp: Boolean = false,
        onReleased: (SystemFillReleaseResponse.Released) -> Boolean,
    ): Map<String, Any?> {
        val confirmationToken = if (confirmed) {
            when (val confirm = backend.confirm(entryToken, rememberApp, nowMs)) {
                is SystemFillConfirmResponse.Confirmed -> confirm.confirmationToken
                else -> return fromConfirm(confirm)
            }
        } else {
            null
        }
        val response = backend.release(entryToken, confirmationToken, nowMs)
        if (response is SystemFillReleaseResponse.Released && !onReleased(response)) {
            return fromRelease(SystemFillReleaseResponse.Unavailable)
        }
        return fromRelease(response)
    }

    /**
     * Completes a `MODE_CREDENTIAL_AUTH` pick. Calls [SystemAutofillBackend.confirm] only when
     * [confirmed] is true (`requiresConfirmation`), passing either the minted `confirmationToken`
     * or `null` (when unconfirmed) to [onConfirmed]. Returns `"done"` only when OS result
     * construction succeeds.
     */
    fun completeCredentialAuth(
        backend: SystemAutofillBackend,
        entryToken: String,
        confirmed: Boolean,
        nowMs: Long,
        rememberApp: Boolean = false,
        onConfirmed: (String?) -> Boolean,
    ): Map<String, Any?> {
        val confirmationToken = if (confirmed) {
            when (val confirm = backend.confirm(entryToken, rememberApp, nowMs)) {
                is SystemFillConfirmResponse.Confirmed -> confirm.confirmationToken
                else -> return fromConfirm(confirm)
            }
        } else {
            null
        }
        return if (onConfirmed(confirmationToken)) {
            done()
        } else {
            fromConfirm(SystemFillConfirmResponse.Unavailable)
        }
    }
}

internal interface SystemFillSettingsPort {
    fun status(): SystemFillStatusSnapshot
    fun openSystemSettings(): Boolean
    fun openSystemSettings(target: String?, packageName: String?): Boolean = openSystemSettings()
}

internal interface SystemFillSessionPort {
    fun pendingRequest(): Map<String, Any?>?

    /**
     * Completes the fill. Dart sends only the entry token and the confirmation flag;
     * the host resolves credentials through JNI off the main thread and returns a
     * wire outcome map (see [SystemFillOutcome]) or null when rejected.
     */
    fun completeFill(args: Map<*, *>?, callback: (Map<String, Any?>?) -> Unit)
    fun cancelFill()
    fun completePasskeyAssert(args: Map<*, *>?, callback: (Map<String, Any?>?) -> Unit) =
        callback(null)
    fun completePasskeyCreate(args: Map<*, *>?, callback: (Map<String, Any?>?) -> Unit) =
        callback(null)
    fun completeCredentialSave(args: Map<*, *>?, callback: (Map<String, Any?>?) -> Unit) =
        callback(null)
    fun failPasskeyRequest(args: Map<*, *>?) = cancelFill()
}

internal class AndroidSystemFillSettingsPort(
    private val context: Context,
    private val launcher: (Intent) -> Boolean,
    private val chromeThirdPartyReader: (String) -> Int? = { pkg ->
        queryChromeThirdPartyState((context.applicationContext ?: context).contentResolver, pkg)
    },
) : SystemFillSettingsPort {
    override fun status(): SystemFillStatusSnapshot {
        val appContext = context.applicationContext ?: context
        val manager = appContext.getSystemService(AutofillManager::class.java)
        val browsers = detectThirdPartyBrowsers(chromeThirdPartyReader)
        return SystemFillStatusSnapshot(
            autofillEnabled = manager?.hasEnabledAutofillServices() == true,
            browsers = browsers,
        )
    }

    override fun openSystemSettings(): Boolean = openSystemSettings(target = null, packageName = null)

    override fun openSystemSettings(target: String?, packageName: String?): Boolean {
        if (target == TARGET_BROWSER) {
            return openBrowserAutofillSettings(packageName)
        }
        val specific = Intent(Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE).apply {
            data = Uri.parse("package:${context.packageName}")
            if (context !is Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        if (launcher(specific)) {
            return true
        }
        val fallback = Intent(Settings.ACTION_SETTINGS).apply {
            if (context !is Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return launcher(fallback)
    }

    private fun openBrowserAutofillSettings(requestedPackage: String?): Boolean {
        val knownPackages = THIRD_PARTY_AUTOFILL_BROWSERS.map(ThirdPartyBrowserSpec::packageName)
        val candidates = if (!requestedPackage.isNullOrBlank()) {
            if (requestedPackage in knownPackages) listOf(requestedPackage) else emptyList()
        } else {
            knownPackages
        }
        for (pkg in candidates) {
            val intent = Intent(Intent.ACTION_APPLICATION_PREFERENCES).apply {
                addCategory(Intent.CATEGORY_DEFAULT)
                addCategory(Intent.CATEGORY_APP_BROWSER)
                addCategory(Intent.CATEGORY_PREFERENCE)
                setPackage(pkg)
                if (context !is Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            if (launcher(intent)) {
                return true
            }
        }
        return false
    }

    companion object {
        const val TARGET_BROWSER = "browser"
        private const val CHROME_PROVIDER_SUFFIX = ".AutofillThirdPartyModeContentProvider"
        private const val CHROME_PROVIDER_PATH = "autofill_third_party_mode"
        private const val CHROME_STATE_COLUMN = "autofill_third_party_state"
        // Edge inherits Chromium's provider without updating Chrome.AutofillThirdPartyMode.State; use compat mode in autofill_service_config.xml.
        val THIRD_PARTY_AUTOFILL_BROWSERS = listOf(
            ThirdPartyBrowserSpec("com.android.chrome", "Chrome"),
            ThirdPartyBrowserSpec("com.chrome.beta", "Chrome Beta"),
            ThirdPartyBrowserSpec("com.chrome.dev", "Chrome Dev"),
            ThirdPartyBrowserSpec("com.chrome.canary", "Chrome Canary"),
            ThirdPartyBrowserSpec("com.brave.browser", "Brave"),
            ThirdPartyBrowserSpec("com.brave.browser_beta", "Brave Beta"),
            ThirdPartyBrowserSpec("com.brave.browser_nightly", "Brave Nightly"),
            ThirdPartyBrowserSpec("com.vivaldi.browser", "Vivaldi"),
            ThirdPartyBrowserSpec("com.vivaldi.browser.snapshot", "Vivaldi Snapshot"),
        )

        internal fun detectThirdPartyBrowsers(
            reader: (String) -> Int?,
        ): List<BrowserThirdPartyAutofillStatus> {
            val disabled = mutableListOf<BrowserThirdPartyAutofillStatus>()
            val enabled = mutableListOf<BrowserThirdPartyAutofillStatus>()
            for (spec in THIRD_PARTY_AUTOFILL_BROWSERS) {
                when (reader(spec.packageName)) {
                    0 -> disabled += BrowserThirdPartyAutofillStatus(
                        packageName = spec.packageName,
                        displayName = spec.displayName,
                        state = BrowserThirdPartyAutofillState.DISABLED,
                    )
                    1 -> enabled += BrowserThirdPartyAutofillStatus(
                        packageName = spec.packageName,
                        displayName = spec.displayName,
                        state = BrowserThirdPartyAutofillState.ENABLED,
                    )
                }
            }
            return disabled + enabled
        }

        internal fun queryChromeThirdPartyState(
            resolver: ContentResolver?,
            packageName: String,
        ): Int? {
            if (resolver == null) return null
            val uri = Uri.Builder()
                .scheme(ContentResolver.SCHEME_CONTENT)
                .authority(packageName + CHROME_PROVIDER_SUFFIX)
                .path(CHROME_PROVIDER_PATH)
                .build()
            return try {
                resolver.query(uri, arrayOf(CHROME_STATE_COLUMN), null, null, null)?.use { cursor ->
                    if (!cursor.moveToFirst()) return null
                    val index = cursor.getColumnIndex(CHROME_STATE_COLUMN)
                    if (index < 0) null else cursor.getInt(index)
                }
            } catch (_: SecurityException) {
                null
            } catch (_: IllegalArgumentException) {
                null
            } catch (_: RuntimeException) {
                null
            }
        }
    }
}

internal class SystemFillBridgeHandler(
    private val settingsPort: SystemFillSettingsPort,
    private val sessionPort: SystemFillSessionPort? = null,
    private val mainPoster: (Runnable) -> Unit = defaultMainDispatcher(),
    private val statusExecutor: Executor = defaultStatusExecutor,
) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val replied = AtomicBoolean(false)
        dispatchAsync(call.method, call.arguments) { response ->
            mainPoster {
                if (!replied.compareAndSet(false, true)) return@mainPoster
                when (response) {
                    is DispatchResult.Success -> result.success(response.value)
                    is DispatchResult.Error -> result.error(response.code, response.message, response.details)
                    DispatchResult.NotImplemented -> result.notImplemented()
                }
            }
        }
    }

    internal fun dispatch(method: String, arguments: Any?): DispatchResult {
        var captured: DispatchResult? = null
        dispatchAsync(method, arguments) { captured = it }
        return requireNotNull(captured) { "Async dispatch did not settle synchronously for $method" }
    }

    internal fun dispatchAsync(
        method: String,
        arguments: Any?,
        respond: (DispatchResult) -> Unit,
    ) {
        val args = arguments as? Map<*, *>
        when (method) {
            "getSystemFillStatus" -> {
                try {
                    statusExecutor.execute {
                        val result = try {
                            DispatchResult.Success(settingsPort.status().toWireMap())
                        } catch (_: RuntimeException) {
                            DispatchResult.Error("unavailable")
                        }
                        respond(result)
                    }
                } catch (_: RuntimeException) {
                    respond(DispatchResult.Error("unavailable"))
                }
            }
            "openSystemFillSettings" -> {
                val target = args?.get("target") as? String
                val packageName = args?.get("packageName") as? String
                val result = try {
                    DispatchResult.Success(settingsPort.openSystemSettings(target, packageName))
                } catch (_: RuntimeException) {
                    DispatchResult.Success(false)
                }
                respond(result)
            }
            "getPendingFillRequest" -> {
                val session = sessionPort
                respond(DispatchResult.Success(session?.pendingRequest()))
            }
            "completeFill" -> {
                val session = sessionPort ?: run {
                    respond(DispatchResult.Error("unavailable"))
                    return
                }
                try {
                    session.completeFill(args) { outcome ->
                        if (outcome != null) {
                            respond(DispatchResult.Success(outcome))
                        } else {
                            respond(DispatchResult.Error("failed"))
                        }
                    }
                } catch (_: RuntimeException) {
                    respond(DispatchResult.Error("failed"))
                }
            }
            "cancelFill" -> {
                val session = sessionPort ?: run {
                    respond(DispatchResult.Error("unavailable"))
                    return
                }
                session.cancelFill()
                respond(DispatchResult.Success(null))
            }
            "completePasskeyAssert" -> {
                val session = sessionPort ?: run {
                    respond(DispatchResult.Error("unavailable"))
                    return
                }
                try {
                    session.completePasskeyAssert(args) { outcome ->
                        if (outcome != null) {
                            respond(DispatchResult.Success(outcome))
                        } else {
                            respond(DispatchResult.Error("failed"))
                        }
                    }
                } catch (_: RuntimeException) {
                    respond(DispatchResult.Error("failed"))
                }
            }
            "completePasskeyCreate" -> {
                val session = sessionPort ?: run {
                    respond(DispatchResult.Error("unavailable"))
                    return
                }
                try {
                    session.completePasskeyCreate(args) { outcome ->
                        if (outcome != null) {
                            respond(DispatchResult.Success(outcome))
                        } else {
                            respond(DispatchResult.Error("failed"))
                        }
                    }
                } catch (_: RuntimeException) {
                    respond(DispatchResult.Error("failed"))
                }
            }
            "completeCredentialSave" -> {
                val session = sessionPort ?: run {
                    respond(DispatchResult.Error("unavailable"))
                    return
                }
                try {
                    session.completeCredentialSave(args) { outcome ->
                        if (outcome != null) {
                            respond(DispatchResult.Success(outcome))
                        } else {
                            respond(DispatchResult.Error("failed"))
                        }
                    }
                } catch (_: RuntimeException) {
                    respond(DispatchResult.Error("failed"))
                }
            }
            "failPasskeyRequest" -> {
                val session = sessionPort ?: run {
                    respond(DispatchResult.Error("unavailable"))
                    return
                }
                session.failPasskeyRequest(args)
                respond(DispatchResult.Success(null))
            }
            else -> respond(DispatchResult.NotImplemented)
        }
    }

    companion object {
        const val CHANNEL = "keeva/system_fill"
        const val METHOD_PENDING_FILL_REQUEST_CHANGED = "pendingFillRequestChanged"

        private val defaultStatusExecutor: Executor by lazy {
            Executors.newSingleThreadExecutor { runnable ->
                Thread(runnable, "keeva-system-fill-status").apply { isDaemon = true }
            }
        }

        fun forActivity(
            activity: Activity,
            sessionPort: SystemFillSessionPort? = null,
        ): SystemFillBridgeHandler {
            val settingsPort = AndroidSystemFillSettingsPort(
                context = activity,
                launcher = { intent ->
                    if (intent.resolveActivity(activity.packageManager) == null) {
                        false
                    } else {
                        try {
                            activity.startActivity(intent)
                            true
                        } catch (_: RuntimeException) {
                            false
                        }
                    }
                },
            )
            return SystemFillBridgeHandler(
                settingsPort = settingsPort,
                sessionPort = sessionPort,
            )
        }
    }
}
