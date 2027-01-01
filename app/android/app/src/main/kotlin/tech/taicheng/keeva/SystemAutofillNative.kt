package tech.taicheng.keeva

import android.content.Context
import java.util.concurrent.CompletableFuture
import java.util.concurrent.CompletionException
import java.util.concurrent.Executor
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.Future

/**
 * Single-flight native library + TLS verifier initializer.
 * Allows `MainActivity` to start loading off the main thread while first native callers
 * idempotently await the same initialization work.
 */
internal class NativeLibraryLoader(
    private val loadLibrary: (String) -> Unit,
    private val initTls: (Context) -> Unit,
    private val executor: Executor,
) {
    private val stateLock = Any()
    private val initLock = Any()

    @Volatile
    private var loaded = false

    @Volatile
    private var tlsReady = false

    private var pendingContext: Context? = null
    private var inFlight: CompletableFuture<Unit>? = null

    fun preloadAsync(context: Context? = null): CompletableFuture<Unit> {
        val appCtx = safeApplicationContext(context)
        val futureToRun: CompletableFuture<Unit>
        synchronized(stateLock) {
            if (appCtx != null && !tlsReady) {
                pendingContext = appCtx
            }
            if (loaded && (tlsReady || pendingContext == null)) {
                return CompletableFuture.completedFuture(Unit)
            }
            inFlight?.let { return it }
            futureToRun = CompletableFuture()
            inFlight = futureToRun
        }
        try {
            executor.execute {
                try {
                    drainPendingInit()
                    futureToRun.complete(Unit)
                } catch (t: Throwable) {
                    futureToRun.completeExceptionally(t)
                } finally {
                    synchronized(stateLock) {
                        if (inFlight === futureToRun) {
                            inFlight = null
                        }
                    }
                }
            }
        } catch (t: Throwable) {
            synchronized(stateLock) {
                if (inFlight === futureToRun) {
                    inFlight = null
                }
            }
            futureToRun.completeExceptionally(t)
        }
        return futureToRun
    }

    fun ensureLoaded(context: Context? = null) {
        val appCtx = safeApplicationContext(context)
        if (loaded && (appCtx == null || tlsReady)) return

        val active = synchronized(stateLock) {
            if (appCtx != null && !tlsReady) {
                pendingContext = appCtx
            }
            inFlight
        }
        if (active != null) {
            try {
                active.join()
            } catch (error: CompletionException) {
                throw error.cause ?: error
            }
        }
        drainPendingInit(appCtx)
    }

    private fun drainPendingInit(explicitContext: Context? = null) {
        synchronized(initLock) {
            if (!loaded) {
                loadLibrary(LIBRARY_NAME)
                loaded = true
            }
            while (!tlsReady) {
                val ctx = synchronized(stateLock) {
                    explicitContext ?: pendingContext
                } ?: break
                initTls(ctx)
                tlsReady = true
                synchronized(stateLock) {
                    pendingContext = null
                }
            }
        }
    }

    private fun safeApplicationContext(context: Context?): Context? {
        if (context == null) return null
        return context.applicationContext ?: context
    }

    companion object {
        const val LIBRARY_NAME = "keeva_facade"
    }
}

object SystemAutofillNative : SystemAutofillBackend, PasskeyBackend {
    private val initExecutor: ExecutorService by lazy {
        Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "keeva-jni-init").apply { isDaemon = true }
        }
    }

    val queryExecutor: ExecutorService by lazy {
        Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "keeva-jni-query").apply {
                isDaemon = true
                priority = Thread.NORM_PRIORITY
            }
        }
    }

    /** Dedicated high-priority executor so `completeFill` / fast-path release never waits behind queries. */
    val fillExecutor: ExecutorService by lazy {
        Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "keeva-jni-fill").apply {
                isDaemon = true
                priority = Thread.MAX_PRIORITY
            }
        }
    }

    private val loader: NativeLibraryLoader by lazy {
        NativeLibraryLoader(
            loadLibrary = { name -> System.loadLibrary(name) },
            initTls = { ctx -> nativeInitTlsVerifier(ctx) },
            executor = initExecutor,
        )
    }

    fun preloadAsync(context: Context? = null): Future<Unit> = loader.preloadAsync(context)

    internal fun ensureLoadedAndThen(context: Context? = null, action: () -> Unit): CompletableFuture<Void> =
        loader.preloadAsync(context).thenRunAsync(action, initExecutor)

    fun ensureLoaded(context: Context? = null) = loader.ensureLoaded(context)

    override fun privilegedBrowserAllowlist(): String {
        ensureLoaded()
        return nativePrivilegedBrowserAllowlist()
    }

    override fun classifyAssist(
        packageName: String,
        nodes: List<RawAssistNode>,
    ): SystemClassifyAssistResponse {
        ensureLoaded()
        val raw = nativeClassifyAssist(SystemAutofillProtocol.encodeClassifyAssistJson(packageName, nodes))
        return SystemAutofillProtocol.decodeClassifyAssistResponse(raw)
    }

    override fun query(request: SystemFillQueryRequest, nowMs: Long): SystemFillQueryResponse {
        ensureLoaded()
        val raw = nativeQuery(SystemAutofillProtocol.encodeQueryJson(request), nowMs)
        return SystemAutofillProtocol.decodeQueryResponse(raw)
    }

    override fun confirm(
        entryToken: String,
        rememberApp: Boolean,
        nowMs: Long,
    ): SystemFillConfirmResponse {
        ensureLoaded()
        val raw = nativeConfirm(entryToken, rememberApp, nowMs)
        return SystemAutofillProtocol.decodeConfirmResponse(raw)
    }

    override fun release(
        entryToken: String,
        confirmationToken: String?,
        nowMs: Long,
    ): SystemFillReleaseResponse {
        ensureLoaded()
        val raw = nativeRelease(entryToken, confirmationToken, nowMs)
        return SystemAutofillProtocol.decodeReleaseResponse(raw)
    }

    override fun clear() {
        ensureLoaded()
        nativeClear()
    }

    override fun stageAutofillUsername(
        request: SystemAutofillStageUsernameRequest,
        nowMs: Long,
    ) {
        ensureLoaded()
        nativeStageAutofillUsername(
            SystemAutofillProtocol.encodeStageAutofillUsernameJson(request),
            nowMs,
        )
    }

    override fun captureAutofillSave(
        request: SystemAutofillSaveCaptureRequest,
        nowMs: Long,
    ): SystemCredentialCaptureResponse {
        ensureLoaded()
        val raw = nativeCaptureAutofillSave(
            SystemAutofillProtocol.encodeCaptureAutofillSaveJson(request),
            nowMs,
        )
        return SystemAutofillProtocol.decodeCredentialCaptureResponse(raw)
    }

    override fun captureCredManSave(
        request: SystemCredManSaveCaptureRequest,
        nowMs: Long,
    ): SystemCredentialCaptureResponse {
        ensureLoaded()
        val raw = nativeCaptureCredManSave(
            SystemAutofillProtocol.encodeCaptureCredManSaveJson(request),
            nowMs,
        )
        return SystemAutofillProtocol.decodeCredentialCaptureResponse(raw)
    }

    override fun credentialBeginCreateStatus(): SystemCredentialBeginCreateResponse {
        ensureLoaded()
        val raw = nativeCredentialBeginCreateStatus()
        return SystemAutofillProtocol.decodeCredentialBeginCreateResponse(raw)
    }

    override fun credentialTakeCompleted(saveId: String): SystemCredentialTakeCompletedResponse {
        ensureLoaded()
        val raw = nativeCredentialTakeCompleted(saveId)
        return SystemAutofillProtocol.decodeCredentialTakeCompletedResponse(raw)
    }

    override fun credentialClear() {
        ensureLoaded()
        nativeCredentialClear()
    }

    override fun passkeyQueryAssert(
        request: PasskeyBridgeRequest,
        nowMs: Long,
    ): PasskeyQueryAssertResponse {
        ensureLoaded()
        val raw = nativePasskeyQueryAssert(PasskeyProtocol.encodeRequestJson(request), nowMs)
        return PasskeyProtocol.decodeQueryAssertResponse(raw)
    }

    override fun passkeyConfirmAssert(token: String, nowMs: Long): PasskeyConfirmAssertResponse {
        ensureLoaded()
        val raw = nativePasskeyConfirmAssert(token, nowMs)
        return PasskeyProtocol.decodeConfirmAssertResponse(raw)
    }

    override fun passkeySignAssert(
        token: String,
        confirmationToken: String?,
        nowMs: Long,
    ): PasskeySignAssertResponse {
        ensureLoaded()
        val raw = nativePasskeySignAssert(token, confirmationToken, nowMs)
        return PasskeyProtocol.decodeSignAssertResponse(raw)
    }

    override fun passkeyBeginCreateStatus(
        request: PasskeyBridgeRequest,
        nowMs: Long,
    ): PasskeyBeginCreateResponse {
        ensureLoaded()
        val raw = nativePasskeyBeginCreateStatus(PasskeyProtocol.encodeRequestJson(request), nowMs)
        return PasskeyProtocol.decodeBeginCreateResponse(raw)
    }

    override fun passkeyTakeCreateResponse(
        sessionId: String,
        nowMs: Long,
    ): PasskeyTakeCreateResponse {
        ensureLoaded()
        val raw = nativePasskeyTakeCreateResponse(sessionId, nowMs)
        return PasskeyProtocol.decodeTakeCreateResponse(raw)
    }

    override fun passkeyClear() {
        ensureLoaded()
        nativePasskeyClear()
    }

    fun probeLumaQrPresence(
        luma: ByteArray,
        width: Int,
        height: Int,
        rowStride: Int,
    ): Boolean {
        ensureLoaded()
        return nativeProbeLumaQrPresence(luma, width, height, rowStride)
    }

    @JvmStatic
    external fun nativeInitTlsVerifier(context: Context)

    @JvmStatic
    external fun nativePrivilegedBrowserAllowlist(): String

    @JvmStatic
    external fun nativeClassifyAssist(queryJson: String): String

    @JvmStatic
    external fun nativeQuery(queryJson: String, nowMs: Long): String

    @JvmStatic
    external fun nativeConfirm(entryToken: String, rememberApp: Boolean, nowMs: Long): String

    @JvmStatic
    external fun nativeRelease(entryToken: String, confirmationToken: String?, nowMs: Long): String

    @JvmStatic
    external fun nativeClear()

    @JvmStatic
    external fun nativeStageAutofillUsername(payloadJson: String, nowMs: Long)

    @JvmStatic
    external fun nativeCaptureAutofillSave(payloadJson: String, nowMs: Long): String

    @JvmStatic
    external fun nativeCaptureCredManSave(payloadJson: String, nowMs: Long): String

    @JvmStatic
    external fun nativeCredentialBeginCreateStatus(): String

    @JvmStatic
    external fun nativeCredentialTakeCompleted(saveId: String): String

    @JvmStatic
    external fun nativeCredentialClear()

    @JvmStatic
    external fun nativePasskeyQueryAssert(requestJson: String, nowMs: Long): String

    @JvmStatic
    external fun nativePasskeyConfirmAssert(token: String, nowMs: Long): String

    @JvmStatic
    external fun nativePasskeySignAssert(
        token: String,
        confirmationToken: String?,
        nowMs: Long,
    ): String

    @JvmStatic
    external fun nativePasskeyBeginCreateStatus(requestJson: String, nowMs: Long): String

    @JvmStatic
    external fun nativePasskeyTakeCreateResponse(sessionId: String, nowMs: Long): String

    @JvmStatic
    external fun nativePasskeyClear()

    @JvmStatic
    external fun nativeProbeLumaQrPresence(
        luma: ByteArray,
        width: Int,
        height: Int,
        rowStride: Int,
    ): Boolean
}
