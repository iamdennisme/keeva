package tech.taicheng.keeva

import android.app.PendingIntent
import android.content.Intent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

class SystemAutofillAdapterTest {
    private class StubBackend(
        private val response: SystemFillQueryResponse,
        private val allowlist: String = """{"apps":[]}""",
    ) : SystemAutofillBackend {
        val queries = mutableListOf<SystemFillQueryRequest>()

        override fun privilegedBrowserAllowlist(): String = allowlist

        override fun classifyAssist(
            packageName: String,
            nodes: List<RawAssistNode>,
        ): SystemClassifyAssistResponse = SystemClassifyAssistResponse.None

        override fun query(request: SystemFillQueryRequest, nowMs: Long): SystemFillQueryResponse {
            queries += request
            return response
        }

        override fun confirm(
            entryToken: String,
            rememberApp: Boolean,
            nowMs: Long,
        ): SystemFillConfirmResponse =
            SystemFillConfirmResponse.InvalidToken

        override fun release(
            entryToken: String,
            confirmationToken: String?,
            nowMs: Long,
        ): SystemFillReleaseResponse = SystemFillReleaseResponse.Unavailable

        override fun clear() = Unit
    }

    private data class RecordedAutofillDataset(
        val title: String,
        val subtitle: String,
        val spec: FillIntentSpec,
        val fieldIds: List<String>,
    )

    private class RecordingAutofillSink : AutofillResponseBuilder<String, List<RecordedAutofillDataset>> {
        private val datasets = mutableListOf<RecordedAutofillDataset>()
        var savePlan: AutofillSavePlan<String>? = null

        override fun string(resId: Int): String = "str-$resId"

        override fun addDataset(
            title: String,
            subtitle: String,
            intentSpec: FillIntentSpec,
            fieldIds: List<String>,
        ) {
            datasets += RecordedAutofillDataset(title, subtitle, intentSpec, fieldIds)
        }

        override fun setSaveInfo(plan: AutofillSavePlan<String>) {
            savePlan = plan
        }

        override fun build(): List<RecordedAutofillDataset>? =
            if (datasets.isEmpty() && savePlan == null) null else datasets.toList()
    }

    private sealed interface RecordedCredentialItem {
        val spec: FillIntentSpec

        data class AuthAction(val title: String, override val spec: FillIntentSpec) : RecordedCredentialItem
        data class Entry(
            val title: String,
            val displayName: String?,
            override val spec: FillIntentSpec,
        ) : RecordedCredentialItem
    }

    private class RecordingCredentialSink : CredentialResponseSink {
        val items = mutableListOf<RecordedCredentialItem>()

        override fun string(resId: Int): String = "str-$resId"

        override fun addAuthenticationAction(title: String, intentSpec: FillIntentSpec) {
            items += RecordedCredentialItem.AuthAction(title, intentSpec)
        }

        override fun addPasswordEntry(
            title: String,
            displayName: String?,
            intentSpec: FillIntentSpec,
        ) {
            items += RecordedCredentialItem.Entry(title, displayName, intentSpec)
        }

        override fun addPasskeyEntry(
            username: String,
            displayName: String?,
            intentSpec: FillIntentSpec,
        ) {
            items += RecordedCredentialItem.Entry(username, displayName, intentSpec)
        }
    }

    @Test
    fun autofillServiceRecreationPreservesProcessWideRequestCodesAndUniqueIntentIdentity() {
        val parsed = ParsedAutofillForm(
            appId = "com.android.chrome",
            webDomain = "example.invalid",
            webScheme = "https",
            usernameId = "user-id",
            passwordId = "pass-id",
            otpId = null,
            fieldSet = SystemFillFieldSet.USERNAME_PASSWORD,
        )
        val candidatesResponse = SystemFillQueryResponse.Candidates(
            targetLabel = "example.invalid",
            showAppSearch = true,
            items = listOf(
                SystemFillCandidateItem(
                    entryToken = "tok-fast",
                    title = "Fast Entry",
                    username = "alice",
                    primaryDisplay = "Fast Entry",
                    secondaryDisplay = "alice",
                    hasTotp = false,
                    matchLevel = SystemFillMatchLevel.HOST,
                    requiresConfirmation = false,
                ),
                SystemFillCandidateItem(
                    entryToken = "tok-confirm",
                    title = "Manual Entry",
                    username = "bob",
                    primaryDisplay = "Manual Entry",
                    secondaryDisplay = "bob",
                    hasTotp = false,
                    matchLevel = SystemFillMatchLevel.MANUAL,
                    requiresConfirmation = true,
                ),
            ),
        )
        val expectedFlags = PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_MUTABLE

        val service1 = KeevaAutofillService()
        val locked1 = requireNotNull(
            service1.fillWithBackend(
                backend = StubBackend(SystemFillQueryResponse.Locked(hasTargetVault = true)),
                parsed = parsed,
                nowMs = 100L,
                sink = RecordingAutofillSink(),
            ),
        )
        assertEquals(1, locked1.size)
        assertEquals(AutofillActivity::class.java, locked1[0].spec.targetActivity)
        assertNull(locked1[0].spec.entryToken)

        val candidates1 = requireNotNull(
            service1.fillWithBackend(
                backend = StubBackend(candidatesResponse),
                parsed = parsed,
                nowMs = 200L,
                sink = RecordingAutofillSink(),
            ),
        )
        assertEquals(3, candidates1.size)
        assertEquals(AutofillFastPathActivity::class.java, candidates1[0].spec.targetActivity)
        assertEquals(AutofillActivity::class.java, candidates1[1].spec.targetActivity)
        assertEquals(AutofillActivity::class.java, candidates1[2].spec.targetActivity)
        assertEquals(listOf("user-id", "pass-id"), candidates1[0].fieldIds)

        val service2 = KeevaAutofillService()
        val candidates2 = requireNotNull(
            service2.fillWithBackend(
                backend = StubBackend(candidatesResponse),
                parsed = parsed,
                nowMs = 300L,
                sink = RecordingAutofillSink(),
            ),
        )

        val allSpecs = (locked1 + candidates1 + candidates2).map { it.spec }
        assertEquals(allSpecs.size, allSpecs.map { it.requestCode }.toSet().size)
        assertEquals(allSpecs.size, allSpecs.map { it.identifier }.toSet().size)
        assertEquals(allSpecs.size, allSpecs.map { it.action }.toSet().size)
        assertTrue(allSpecs.all { !it.identifier.isNullOrEmpty() && !it.action.isNullOrEmpty() })
        assertTrue(allSpecs.all { it.flags == expectedFlags })
        assertTrue(allSpecs.all { !it.toPendingMapFields().containsKey("webOriginVerifiedByOs") })
        assertTrue(allSpecs.all { !it.toPendingMapFields().containsKey("pendingRequiresConfirmation") })

        assertNull(
            service2.fillWithBackend(
                backend = StubBackend(SystemFillQueryResponse.InvalidRequest),
                parsed = parsed,
                nowMs = 400L,
                sink = RecordingAutofillSink(),
            ),
        )
    }

    @Test
    fun autofillServiceConsumesDisplayFieldsFallbackResourceAndShowAppSearch() {
        val parsed = ParsedAutofillForm(
            appId = "com.example.app",
            webDomain = null,
            webScheme = null,
            usernameId = "u",
            passwordId = "p",
            otpId = null,
            fieldSet = SystemFillFieldSet.USERNAME_PASSWORD,
        )
        val service = KeevaAutofillService()
        val datasets = requireNotNull(
            service.fillWithBackend(
                backend = StubBackend(
                    SystemFillQueryResponse.Candidates(
                        targetLabel = "com.example.app",
                        showAppSearch = true,
                        items = listOf(
                            SystemFillCandidateItem(
                                entryToken = "tok-display",
                                title = "IgnoredRawTitle",
                                username = "IgnoredRawUser",
                                primaryDisplay = "Rust Primary",
                                secondaryDisplay = "Rust Secondary",
                                hasTotp = false,
                                matchLevel = SystemFillMatchLevel.APP,
                                requiresConfirmation = false,
                            ),
                            SystemFillCandidateItem(
                                entryToken = "tok-fallback",
                                title = "ShouldNotReorder",
                                username = "ShouldNotUse",
                                primaryDisplay = null,
                                secondaryDisplay = null,
                                hasTotp = false,
                                matchLevel = SystemFillMatchLevel.APP,
                                requiresConfirmation = false,
                            ),
                        ),
                    ),
                ),
                parsed = parsed,
                nowMs = 10L,
                sink = RecordingAutofillSink(),
            ),
        )
        assertEquals(3, datasets.size)
        assertEquals("Rust Primary", datasets[0].title)
        assertEquals("Rust Secondary", datasets[0].subtitle)
        assertEquals("str-${R.string.autofill_entry_fallback}", datasets[1].title)
        assertEquals("", datasets[1].subtitle)
        assertEquals("str-${R.string.autofill_search_action}", datasets[2].title)

        val suppressed = service.fillWithBackend(
            backend = StubBackend(
                SystemFillQueryResponse.Candidates(
                    targetLabel = "",
                    showAppSearch = false,
                    items = emptyList(),
                ),
            ),
            parsed = parsed,
            nowMs = 20L,
            sink = RecordingAutofillSink(),
        )
        assertNull(suppressed)
    }

    @Test
    fun credentialProviderRecreationPreservesProcessWideRequestCodesAndUniqueIntentIdentity() {
        val candidatesResponse = SystemFillQueryResponse.Candidates(
            targetLabel = "login.example.invalid",
            showAppSearch = true,
            items = listOf(
                SystemFillCandidateItem(
                    entryToken = "cred-fast",
                    title = "Fast Cred",
                    username = "alice",
                    primaryDisplay = "Fast Cred",
                    secondaryDisplay = "alice",
                    hasTotp = false,
                    matchLevel = SystemFillMatchLevel.HOST,
                    requiresConfirmation = false,
                ),
                SystemFillCandidateItem(
                    entryToken = "cred-confirm",
                    title = "Confirm Cred",
                    username = "bob",
                    primaryDisplay = "Confirm Cred",
                    secondaryDisplay = "bob",
                    hasTotp = false,
                    matchLevel = SystemFillMatchLevel.MANUAL,
                    requiresConfirmation = true,
                ),
            ),
        )
        val expectedFlags = PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_MUTABLE

        val service1 = KeevaCredentialProviderService()
        val lockedSink1 = RecordingCredentialSink()
        assertTrue(
            service1.processBeginGetCredentialWithBackend(
                backend = StubBackend(SystemFillQueryResponse.Locked(hasTargetVault = true)),
                appId = "com.android.chrome",
                originResolver = { "https://login.example.invalid" },
                nowMs = 10L,
                sink = lockedSink1,
            ),
        )
        assertEquals(1, lockedSink1.items.size)
        val lockedAuth = lockedSink1.items[0] as RecordedCredentialItem.AuthAction
        assertEquals(AutofillIntentContract.MODE_CREDENTIAL_AUTH, lockedAuth.spec.mode)
        assertEquals(AutofillActivity::class.java, lockedAuth.spec.targetActivity)
        assertTrue(lockedAuth.spec.requireUsernameAndPassword)

        val sink1 = RecordingCredentialSink()
        val backend1 = StubBackend(candidatesResponse)
        assertTrue(
            service1.processBeginGetCredentialWithBackend(
                backend = backend1,
                appId = "com.android.chrome",
                originResolver = { "https://login.example.invalid" },
                nowMs = 20L,
                sink = sink1,
            ),
        )
        assertEquals(1, backend1.queries.size)
        assertTrue(backend1.queries.single().requireUsernameAndPassword)
        assertEquals("https://login.example.invalid", backend1.queries.single().rawVerifiedOrigin)
        assertEquals(3, sink1.items.size)
        assertEquals(AutofillFastPathActivity::class.java, sink1.items[0].spec.targetActivity)
        assertEquals(AutofillActivity::class.java, sink1.items[1].spec.targetActivity)
        assertEquals(AutofillIntentContract.MODE_CREDENTIAL_AUTH, sink1.items[2].spec.mode)

        val service2 = KeevaCredentialProviderService()
        val sink2 = RecordingCredentialSink()
        assertTrue(
            service2.processBeginGetCredentialWithBackend(
                backend = StubBackend(candidatesResponse),
                appId = "com.android.chrome",
                originResolver = { "https://login.example.invalid" },
                nowMs = 30L,
                sink = sink2,
            ),
        )

        val allSpecs = (lockedSink1.items + sink1.items + sink2.items).map { it.spec }
        assertEquals(allSpecs.size, allSpecs.map { it.requestCode }.toSet().size)
        assertEquals(allSpecs.size, allSpecs.map { it.identifier }.toSet().size)
        assertEquals(allSpecs.size, allSpecs.map { it.action }.toSet().size)
        assertTrue(allSpecs.all { !it.identifier.isNullOrEmpty() && !it.action.isNullOrEmpty() })
        assertTrue(allSpecs.all { it.flags == expectedFlags })
        assertTrue(allSpecs.all { it.requireUsernameAndPassword })
        assertTrue(allSpecs.all { it.appId == "com.android.chrome" })
        assertTrue(allSpecs.all { it.rawCallingOrigin == "https://login.example.invalid" })
        assertTrue(allSpecs.all { !it.toPendingMapFields().containsKey("webOriginVerifiedByOs") })
        assertTrue(allSpecs.all { !it.toPendingMapFields().containsKey("pendingRequiresConfirmation") })

        val autofillService = KeevaAutofillService()
        val autofillDatasets = requireNotNull(
            autofillService.fillWithBackend(
                backend = StubBackend(candidatesResponse),
                parsed = ParsedAutofillForm(
                    appId = "com.example.app",
                    webDomain = null,
                    webScheme = null,
                    usernameId = "u",
                    passwordId = "p",
                    otpId = null,
                    fieldSet = SystemFillFieldSet.USERNAME_PASSWORD,
                ),
                nowMs = 40L,
                sink = RecordingAutofillSink(),
            ),
        )
        val authResultSpecs = mutableListOf<FillIntentSpec>()
        AutofillIntentContract.buildCredentialAuthResultWith(
            host = object : CredentialAuthHost {
                override fun hasPasswordOption(): Boolean = true
                override fun readSourceContext(): CredentialAuthSourceContext = CredentialAuthSourceContext(
                    appId = "com.android.chrome",
                    rawCallingOrigin = "https://login.example.invalid",
                    fieldSet = SystemFillFieldSet.USERNAME_PASSWORD.wire,
                    requireUsernameAndPassword = true,
                    targetLabel = "login.example.invalid",
                )
                override fun fallbackTitle(): String = "Fallback"
                override fun createCredentialAuthResult(
                    spec: FillIntentSpec,
                    entryTitle: String,
                    displayName: String?,
                ): Intent {
                    authResultSpecs += spec
                    return Intent()
                }
            },
            entryToken = "cred-confirm",
            title = "Confirm Cred",
            username = "bob",
            confirmationToken = "opaque-confirm-tok",
        )
        val crossSpecs = allSpecs + autofillDatasets.map { it.spec } + authResultSpecs
        assertEquals(crossSpecs.size, crossSpecs.map { it.requestCode }.toSet().size)
        assertEquals(crossSpecs.size, crossSpecs.map { it.identifier }.toSet().size)
        assertEquals(crossSpecs.size, crossSpecs.map { it.action }.toSet().size)
        assertFalse(authResultSpecs.single().toPendingMapFields().containsKey("confirmationToken"))
    }

    @Test
    fun credentialProviderPreservesRustDisplayOrderWithoutReorderingAndSuppressesSearchWhenEmptyTarget() {
        val candidatesResponse = SystemFillQueryResponse.Candidates(
            targetLabel = "login.example.invalid",
            showAppSearch = true,
            items = listOf(
                SystemFillCandidateItem(
                    entryToken = "cred-1",
                    title = "Example Portal",
                    username = "alice@example.invalid",
                    primaryDisplay = "Example Portal",
                    secondaryDisplay = "alice@example.invalid",
                    hasTotp = false,
                    matchLevel = SystemFillMatchLevel.HOST,
                    requiresConfirmation = false,
                ),
                SystemFillCandidateItem(
                    entryToken = "cred-fallback",
                    title = "",
                    username = "",
                    primaryDisplay = null,
                    secondaryDisplay = null,
                    hasTotp = false,
                    matchLevel = SystemFillMatchLevel.HOST,
                    requiresConfirmation = false,
                ),
            ),
        )
        val sink = RecordingCredentialSink()
        assertTrue(
            KeevaCredentialProviderService().processBeginGetCredentialWithBackend(
                backend = StubBackend(candidatesResponse),
                appId = "com.android.chrome",
                originResolver = { "https://login.example.invalid" },
                nowMs = 10L,
                sink = sink,
            ),
        )
        val entry = sink.items[0] as RecordedCredentialItem.Entry
        assertEquals("Example Portal", entry.title)
        assertEquals("alice@example.invalid", entry.displayName)
        val fallbackEntry = sink.items[1] as RecordedCredentialItem.Entry
        assertEquals("str-${R.string.credential_entry_fallback_title}", fallbackEntry.title)
        assertNull(fallbackEntry.displayName)

        val suppressedSink = RecordingCredentialSink()
        assertTrue(
            KeevaCredentialProviderService().processBeginGetCredentialWithBackend(
                backend = StubBackend(
                    SystemFillQueryResponse.Candidates(
                        targetLabel = "",
                        showAppSearch = false,
                        items = emptyList(),
                    ),
                ),
                appId = "a..b",
                originResolver = { null },
                nowMs = 20L,
                sink = suppressedSink,
            ),
        )
        assertTrue(
            "Search action must be omitted when Rust sets showAppSearch=false",
            suppressedSink.items.isEmpty(),
        )
    }

    @Test
    fun systemServicesExecuteQueriesOnBackgroundAndDeliverOsResultsOnMainPoster() {
        val queryThread = Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "test-query-worker")
        }
        val mainThread = Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "test-main-thread")
        }
        try {
            val afThread = AtomicReference<String?>()
            val afBuildThread = AtomicReference<String?>()
            val afDeliverThread = AtomicReference<String?>()
            val afDone = CountDownLatch(1)
            val afResult = AtomicReference<List<RecordedAutofillDataset>?>()
            val afParsed = ParsedAutofillForm(
                appId = "com.example.app",
                webDomain = null,
                webScheme = null,
                usernameId = "u",
                passwordId = "p",
                otpId = null,
                fieldSet = SystemFillFieldSet.USERNAME_PASSWORD,
            )
            val afBackend = object : SystemAutofillBackend by StubBackend(
                SystemFillQueryResponse.Locked(hasTargetVault = true),
            ) {
                override fun query(request: SystemFillQueryRequest, nowMs: Long): SystemFillQueryResponse {
                    afThread.set(Thread.currentThread().name)
                    return SystemFillQueryResponse.Locked(hasTargetVault = true)
                }
            }
            KeevaAutofillService().executeFillRequestAsync(
                queryExecutor = queryThread,
                mainPoster = { r -> mainThread.execute(r) },
                prepareBackend = {},
                parseForm = { afParsed },
                backend = afBackend,
                nowMsProvider = { 10L },
                isCancelled = { false },
                sinkFactory = {
                    afBuildThread.set(Thread.currentThread().name)
                    RecordingAutofillSink()
                },
                deliver = { res ->
                    afDeliverThread.set(Thread.currentThread().name)
                    afResult.set(res)
                    afDone.countDown()
                },
            )
            assertTrue(afDone.await(2, TimeUnit.SECONDS))
            assertEquals("test-query-worker", afThread.get())
            assertEquals("test-main-thread", afBuildThread.get())
            assertEquals("test-main-thread", afDeliverThread.get())
            assertEquals(1, afResult.get()?.size)

            val credThread = AtomicReference<String?>()
            val credBuildThread = AtomicReference<String?>()
            val credDeliverThread = AtomicReference<String?>()
            val credDone = CountDownLatch(1)
            val credBackend = object : SystemAutofillBackend by StubBackend(
                SystemFillQueryResponse.Locked(hasTargetVault = false),
            ) {
                override fun query(request: SystemFillQueryRequest, nowMs: Long): SystemFillQueryResponse {
                    credThread.set(Thread.currentThread().name)
                    return SystemFillQueryResponse.Locked(hasTargetVault = false)
                }
            }
            KeevaCredentialProviderService().executeBeginGetCredentialAsync(
                queryExecutor = queryThread,
                mainPoster = { r -> mainThread.execute(r) },
                prepareBackend = {},
                backend = credBackend,
                appId = "com.example.app",
                originResolver = { null },
                nowMsProvider = { 20L },
                isCancelled = { false },
                buildResponse = { _, _ ->
                    credBuildThread.set(Thread.currentThread().name)
                    "built-response"
                },
                deliver = {
                    credDeliverThread.set(Thread.currentThread().name)
                    credDone.countDown()
                },
            )
            assertTrue(credDone.await(2, TimeUnit.SECONDS))
            assertEquals("test-query-worker", credThread.get())
            assertEquals("test-main-thread", credBuildThread.get())
            assertEquals("test-main-thread", credDeliverThread.get())
        } finally {
            queryThread.shutdownNow()
            mainThread.shutdownNow()
        }
    }

    @Test
    fun buildSavePlanExcludesOtpAndReturnsResponseEvenWithZeroDatasets() {
        val parsed = ParsedAutofillForm(
            appId = "com.example.bank",
            webDomain = null,
            webScheme = null,
            usernameId = "user-id",
            passwordId = "current-pw-id",
            otpId = "otp-id",
            fieldSet = SystemFillFieldSet.USERNAME_PASSWORD,
            kind = CredentialCaptureKind.CHANGE_PASSWORD,
            currentPasswordId = "current-pw-id",
            newPasswordId = "new-pw-id",
            confirmPasswordId = "confirm-pw-id",
            saveSpec = ParsedAutofillSaveSpec(
                passwordId = "new-pw-id",
                confirmPasswordId = "confirm-pw-id",
                currentPasswordId = "current-pw-id",
                usernameId = "user-id",
            ),
        )
        val sink = RecordingAutofillSink()
        val response = KeevaAutofillService().fillWithBackend(
            backend = StubBackend(
                SystemFillQueryResponse.Candidates(
                    targetLabel = "com.example.bank",
                    showAppSearch = false,
                    items = emptyList(),
                ),
            ),
            parsed = parsed,
            nowMs = 100L,
            sink = sink,
        )
        assertEquals(emptyList<RecordedAutofillDataset>(), response)
        val plan = requireNotNull(sink.savePlan)
        assertEquals("new-pw-id", plan.requiredId)
        assertEquals(listOf("user-id", "current-pw-id", "confirm-pw-id"), plan.optionalIds)
        assertFalse(plan.optionalIds.contains("otp-id"))
        assertEquals(CredentialCaptureKind.CHANGE_PASSWORD, plan.kind)
    }

    @Test
    fun executeSaveRequestAsyncCapturesChangePasswordAndNeverPassesPlaintextToIntent() {
        val exec = Executors.newSingleThreadExecutor()
        val main = Executors.newSingleThreadExecutor()
        try {
            val captured = AtomicReference<SystemAutofillSaveCaptureRequest?>()
            val delivered = AtomicReference<String?>()
            val done = CountDownLatch(1)
            val backend = object : SystemAutofillBackend by StubBackend(
                SystemFillQueryResponse.InvalidRequest,
            ) {
                override fun captureAutofillSave(
                    request: SystemAutofillSaveCaptureRequest,
                    nowMs: Long,
                ): SystemCredentialCaptureResponse {
                    captured.set(request)
                    return SystemCredentialCaptureResponse.Pending("opaque-save-id", locked = true)
                }
            }
            KeevaAutofillService().executeSaveRequestAsync(
                queryExecutor = exec,
                mainPoster = { r -> main.execute(r) },
                prepareBackend = {},
                resolveMetadata = {
                    AutofillSaveMetadata(
                        appId = "com.example.bank",
                        webDomain = null,
                        webScheme = null,
                        kind = CredentialCaptureKind.CHANGE_PASSWORD,
                        passwordId = "new-pw-id",
                        confirmPasswordId = "confirm-pw-id",
                        currentPasswordId = "old-pw-id",
                        usernameId = "user-id",
                    )
                },
                collectValues = {
                    mapOf(
                        "user-id" to "alice",
                        "old-pw-id" to "synthetic-old",
                        "new-pw-id" to "synthetic-new",
                        "confirm-pw-id" to "synthetic-new",
                    )
                },
                backend = backend,
                nowMsProvider = { 500L },
                buildSaveIntentSender = { saveId -> "intent-for-$saveId" },
                deliver = { res ->
                    delivered.set(res)
                    done.countDown()
                },
            )
            assertTrue(done.await(2, TimeUnit.SECONDS))
            assertEquals("intent-for-opaque-save-id", delivered.get())
            assertEquals("synthetic-old", captured.get()?.currentPassword)
            assertEquals("synthetic-new", captured.get()?.password)
            assertEquals("synthetic-new", captured.get()?.confirmPassword)
            assertEquals(CredentialCaptureKind.CHANGE_PASSWORD, captured.get()?.kind)

            val noopDone = CountDownLatch(1)
            val noopDelivered = AtomicReference<String?>("sentinel")
            val noopBackend = object : SystemAutofillBackend by StubBackend(
                SystemFillQueryResponse.InvalidRequest,
            ) {
                override fun captureAutofillSave(
                    request: SystemAutofillSaveCaptureRequest,
                    nowMs: Long,
                ): SystemCredentialCaptureResponse = SystemCredentialCaptureResponse.Noop
            }
            KeevaAutofillService().executeSaveRequestAsync(
                queryExecutor = exec,
                mainPoster = { r -> main.execute(r) },
                prepareBackend = {},
                resolveMetadata = {
                    AutofillSaveMetadata(
                        appId = "com.example.bank",
                        webDomain = null,
                        webScheme = null,
                        kind = CredentialCaptureKind.LOGIN,
                        passwordId = "pw",
                    )
                },
                collectValues = { mapOf("pw" to "synthetic-pw") },
                backend = noopBackend,
                nowMsProvider = { 501L },
                buildSaveIntentSender = { error("must not emit IntentSender on noop") },
                deliver = { res ->
                    noopDelivered.set(res)
                    noopDone.countDown()
                },
            )
            assertTrue(noopDone.await(2, TimeUnit.SECONDS))
            assertNull(noopDelivered.get())
        } finally {
            exec.shutdownNow()
            main.shutdownNow()
        }
    }

    @Test
    fun beginCreatePasswordEmitsEntryForReadyOrLockedAndMapsBlocked() {
        val service = KeevaCredentialProviderService()
        val entries = mutableListOf<Triple<String, String?, FillIntentSpec>>()
        val sink = object : CreateCredentialResponseSink {
            override fun string(resId: Int): String = "str-$resId"
            override fun addCreateEntry(
                accountName: String,
                description: String?,
                intentSpec: FillIntentSpec,
            ) {
                entries += Triple(accountName, description, intentSpec)
            }
        }
        fun backendWith(status: SystemCredentialBeginCreateResponse) =
            object : SystemAutofillBackend by StubBackend(SystemFillQueryResponse.InvalidRequest) {
                override fun credentialBeginCreateStatus() = status
            }

        assertNull(
            service.processBeginCreatePasswordWithBackend(
                allowlistBackend = backendWith(SystemCredentialBeginCreateResponse.Ready),
                appId = "com.android.chrome",
                originResolver = { "https://login.example.invalid" },
                sink = sink,
            ),
        )
        assertNull(
            service.processBeginCreatePasswordWithBackend(
                allowlistBackend = backendWith(SystemCredentialBeginCreateResponse.Locked),
                appId = "com.example.app",
                originResolver = { null },
                sink = sink,
            ),
        )
        assertEquals(2, entries.size)
        assertEquals(AutofillIntentContract.MODE_CREDENTIAL_SAVE_CREDMAN, entries[0].third.mode)
        assertEquals("https://login.example.invalid", entries[0].third.rawCallingOrigin)
        assertEquals("str-${R.string.credential_create_password_description}", entries[0].second)
        assertEquals("str-${R.string.credential_create_password_locked}", entries[1].second)

        val blocked = service.processBeginCreatePasswordWithBackend(
            allowlistBackend = backendWith(SystemCredentialBeginCreateResponse.Blocked("readOnly")),
            appId = "com.example.app",
            originResolver = { null },
            sink = sink,
        )
        assertTrue(blocked is androidx.credentials.exceptions.CreateCredentialUnsupportedException)

        for (reason in listOf("draftActive", "saveBlocked")) {
            val blockedWrite = service.processBeginCreatePasswordWithBackend(
                allowlistBackend = backendWith(SystemCredentialBeginCreateResponse.Blocked(reason)),
                appId = "com.example.app",
                originResolver = { null },
                sink = sink,
            )
            assertTrue(
                "expected CreateCredentialUnsupportedException for $reason",
                blockedWrite is androidx.credentials.exceptions.CreateCredentialUnsupportedException,
            )
        }
    }

    @Test
    fun multiStepDelayedSavePlanPreservesUsernameAcrossCaptchaAndIsolatesOrigins() {
        // Step 1: username-only emits delayed generic SaveInfo.
        val step1 = ParsedAutofillForm(
            appId = "com.android.chrome",
            webDomain = "accounts.example.invalid",
            webScheme = "https",
            usernameId = "step1-user",
            passwordId = null,
            otpId = null,
            fieldSet = SystemFillFieldSet.USERNAME,
            saveSpec = null,
        )
        val step1Plan = requireNotNull(KeevaAutofillService.buildSavePlan(step1))
        assertNull(step1Plan.requiredId)
        assertEquals(android.service.autofill.SaveInfo.SAVE_DATA_TYPE_GENERIC, step1Plan.saveType)
        assertEquals(android.service.autofill.SaveInfo.FLAG_DELAY_SAVE, step1Plan.flags)
        assertEquals(listOf("step1-user"), step1Plan.optionalIds)
        assertEquals("step1-user", step1Plan.usernameId)

        // Suppressed empty candidates must not attach delayed SaveInfo.
        val suppressedSink = RecordingAutofillSink()
        val suppressed = KeevaAutofillService().fillWithBackend(
            backend = StubBackend(
                SystemFillQueryResponse.Candidates(
                    targetLabel = "",
                    showAppSearch = false,
                    items = emptyList(),
                ),
            ),
            parsed = step1,
            nowMs = 1L,
            sink = suppressedSink,
        )
        assertNull(suppressed)
        assertNull(suppressedSink.savePlan)

        val delayed = DelayedUsernameState(
            appId = "com.android.chrome",
            webDomain = "accounts.example.invalid",
            webScheme = "https",
            usernameId = "step1-user",
        )

        // Step 2 (CAPTCHA): compatible same-origin or unknown-domain stays alive; cross-app/domain drops.
        val passthroughSame = requireNotNull(
            KeevaAutofillService.buildDelayedPassthroughPlan(
                delayedUsername = delayed,
                currentAppId = "com.android.chrome",
                currentWebDomain = "ACCOUNTS.EXAMPLE.INVALID",
                currentWebScheme = "https",
            ),
        )
        assertNull(passthroughSame.requiredId)
        assertEquals(android.service.autofill.SaveInfo.FLAG_DELAY_SAVE, passthroughSame.flags)
        assertEquals("step1-user", passthroughSame.usernameId)

        assertNotNull(
            KeevaAutofillService.buildDelayedPassthroughPlan(
                delayedUsername = delayed,
                currentAppId = "com.android.chrome",
                currentWebDomain = null,
                currentWebScheme = null,
            ),
        )
        assertNull(
            KeevaAutofillService.buildDelayedPassthroughPlan(
                delayedUsername = delayed,
                currentAppId = "org.mozilla.firefox",
                currentWebDomain = "accounts.example.invalid",
                currentWebScheme = "https",
            ),
        )
        assertNull(
            KeevaAutofillService.buildDelayedPassthroughPlan(
                delayedUsername = delayed,
                currentAppId = "com.android.chrome",
                currentWebDomain = "evil.example.org",
                currentWebScheme = "https",
            ),
        )
        assertNull(
            KeevaAutofillService.buildDelayedPassthroughPlan(
                delayedUsername = delayed,
                currentAppId = "com.android.chrome",
                currentWebDomain = "accounts.example.invalid",
                currentWebScheme = "http",
            ),
        )

        // Step 3 (password only): merges compatible delayed usernameId.
        val step3NoUser = ParsedAutofillForm(
            appId = "com.android.chrome",
            webDomain = "accounts.example.invalid",
            webScheme = "https",
            usernameId = null,
            passwordId = "step3-pw",
            otpId = null,
            fieldSet = SystemFillFieldSet.PASSWORD,
            saveSpec = ParsedAutofillSaveSpec(passwordId = "step3-pw", usernameId = null),
        )
        val mergedPlan = requireNotNull(KeevaAutofillService.buildSavePlan(step3NoUser, delayed))
        assertEquals("step3-pw", mergedPlan.requiredId)
        assertEquals("step1-user", mergedPlan.usernameId)
        assertNull(mergedPlan.fallbackUsernameId)
        assertEquals(
            android.service.autofill.SaveInfo.SAVE_DATA_TYPE_PASSWORD or
                android.service.autofill.SaveInfo.SAVE_DATA_TYPE_USERNAME,
            mergedPlan.saveType,
        )
        assertEquals(listOf("step1-user"), mergedPlan.optionalIds)

        // Step 3 with hidden username keeps primary and stores delayed as fallbackUsernameId.
        val step3HiddenUser = step3NoUser.copy(
            saveSpec = ParsedAutofillSaveSpec(
                passwordId = "step3-pw",
                usernameId = "hidden-user",
            ),
        )
        val fallbackPlan = requireNotNull(KeevaAutofillService.buildSavePlan(step3HiddenUser, delayed))
        assertEquals("hidden-user", fallbackPlan.usernameId)
        assertEquals("step1-user", fallbackPlan.fallbackUsernameId)
        assertEquals(listOf("hidden-user", "step1-user"), fallbackPlan.optionalIds)

        // Incompatible delayed username is ignored on Step 3.
        val otherDomainStep3 = step3NoUser.copy(webDomain = "other.example.org")
        val isolatedPlan = requireNotNull(KeevaAutofillService.buildSavePlan(otherDomainStep3, delayed))
        assertNull(isolatedPlan.usernameId)
        assertNull(isolatedPlan.fallbackUsernameId)
        assertEquals(android.service.autofill.SaveInfo.SAVE_DATA_TYPE_PASSWORD, isolatedPlan.saveType)
        assertTrue(isolatedPlan.optionalIds.isEmpty())
    }

    @Test
    fun extractSaveCaptureRequestPrioritizesPrimaryFallbackAndRecoveredUsername() {
        val meta = AutofillSaveMetadata(
            appId = "com.android.chrome",
            webDomain = "accounts.example.invalid",
            webScheme = "https",
            kind = CredentialCaptureKind.LOGIN,
            passwordId = "pw",
            usernameId = "primary-user",
            fallbackUsernameId = "delayed-user",
        )
        assertEquals(
            "primary@example.invalid",
            KeevaAutofillService.extractSaveCaptureRequest(
                metadata = meta,
                values = mapOf(
                    "pw" to "synthetic-pw",
                    "primary-user" to "primary@example.invalid",
                    "delayed-user" to "delayed@example.invalid",
                ),
                fallbackUsername = "recovered@example.invalid",
            )?.username,
        )
        assertEquals(
            "delayed@example.invalid",
            KeevaAutofillService.extractSaveCaptureRequest(
                metadata = meta,
                values = mapOf(
                    "pw" to "synthetic-pw",
                    "primary-user" to "",
                    "delayed-user" to "delayed@example.invalid",
                ),
                fallbackUsername = "recovered@example.invalid",
            )?.username,
        )
        assertEquals(
            "recovered@example.invalid",
            KeevaAutofillService.extractSaveCaptureRequest(
                metadata = meta,
                values = mapOf(
                    "pw" to "synthetic-pw",
                    "primary-user" to "   ",
                    "delayed-user" to "",
                ),
                fallbackUsername = "recovered@example.invalid",
            )?.username,
        )
    }

    @Test
    fun executeFillAndSaveRequestsHandlePassthroughStagingAndFallbackRecovery() {
        val exec = Executors.newSingleThreadExecutor()
        val main = Executors.newSingleThreadExecutor()
        try {
            // 1. Unclassified CAPTCHA screen delivers delayed passthrough SaveInfo.
            val passthroughSink = RecordingAutofillSink()
            val passthroughDone = CountDownLatch(1)
            val passthroughDelivered = AtomicReference<List<RecordedAutofillDataset>?>()
            val passthroughPlan = AutofillSavePlan(
                saveType = android.service.autofill.SaveInfo.SAVE_DATA_TYPE_GENERIC,
                requiredId = null,
                optionalIds = emptyList(),
                flags = android.service.autofill.SaveInfo.FLAG_DELAY_SAVE,
                appId = "com.android.chrome",
                webDomain = "accounts.example.invalid",
                webScheme = "https",
                kind = CredentialCaptureKind.LOGIN,
                confirmPasswordId = null,
                currentPasswordId = null,
                usernameId = "step1-user",
            )
            KeevaAutofillService().executeFillRequestAsync(
                queryExecutor = exec,
                mainPoster = { r -> main.execute(r) },
                prepareBackend = {},
                parseForm = { null },
                backend = StubBackend(SystemFillQueryResponse.InvalidRequest),
                nowMsProvider = { 100L },
                isCancelled = { false },
                sinkFactory = { passthroughSink },
                deliver = { res ->
                    passthroughDelivered.set(res)
                    passthroughDone.countDown()
                },
                passthroughPlan = { passthroughPlan },
            )
            assertTrue(passthroughDone.await(2, TimeUnit.SECONDS))
            assertEquals(emptyList<RecordedAutofillDataset>(), passthroughDelivered.get())
            assertEquals(passthroughPlan, passthroughSink.savePlan)

            // 2. Username-only onSaveRequest stages username without emitting IntentSender.
            val stagedRequests = mutableListOf<SystemAutofillStageUsernameRequest>()
            val stageBackend = object : SystemAutofillBackend by StubBackend(
                SystemFillQueryResponse.InvalidRequest,
            ) {
                override fun stageAutofillUsername(
                    request: SystemAutofillStageUsernameRequest,
                    nowMs: Long,
                ) {
                    stagedRequests += request
                }
            }
            val stageDone = CountDownLatch(1)
            val stageDelivered = AtomicReference<String?>("sentinel")
            KeevaAutofillService().executeSaveRequestAsync(
                queryExecutor = exec,
                mainPoster = { r -> main.execute(r) },
                prepareBackend = {},
                resolveMetadata = { null },
                collectValues = { mapOf("step1-user" to "  alice@example.invalid  ") },
                backend = stageBackend,
                nowMsProvider = { 200L },
                buildSaveIntentSender = { error("must not emit IntentSender on username-only") },
                deliver = { res ->
                    stageDelivered.set(res)
                    stageDone.countDown()
                },
                resolveDelayedUsername = {
                    DelayedUsernameState(
                        appId = "com.android.chrome",
                        webDomain = "accounts.example.invalid",
                        webScheme = "https",
                        usernameId = "step1-user",
                    )
                },
            )
            assertTrue(stageDone.await(2, TimeUnit.SECONDS))
            assertNull(stageDelivered.get())
            assertEquals(1, stagedRequests.size)
            assertEquals("alice@example.invalid", stagedRequests[0].username)

            // 3. Password-only metadata with blank primary/fallback invokes resolveFallbackUsername.
            val captured = AtomicReference<SystemAutofillSaveCaptureRequest?>()
            val captureBackend = object : SystemAutofillBackend by StubBackend(
                SystemFillQueryResponse.InvalidRequest,
            ) {
                override fun captureAutofillSave(
                    request: SystemAutofillSaveCaptureRequest,
                    nowMs: Long,
                ): SystemCredentialCaptureResponse {
                    captured.set(request)
                    return SystemCredentialCaptureResponse.Pending("save-1", locked = false)
                }
            }
            val captureDone = CountDownLatch(1)
            val captureDelivered = AtomicReference<String?>()
            KeevaAutofillService().executeSaveRequestAsync(
                queryExecutor = exec,
                mainPoster = { r -> main.execute(r) },
                prepareBackend = {},
                resolveMetadata = {
                    AutofillSaveMetadata(
                        appId = "com.android.chrome",
                        webDomain = "accounts.example.invalid",
                        webScheme = "https",
                        kind = CredentialCaptureKind.LOGIN,
                        passwordId = "pw",
                        usernameId = "hidden-user",
                        fallbackUsernameId = "delayed-user",
                    )
                },
                collectValues = {
                    mapOf("pw" to "synthetic-pw", "hidden-user" to "", "delayed-user" to "")
                },
                backend = captureBackend,
                nowMsProvider = { 300L },
                buildSaveIntentSender = { id -> "intent-$id" },
                deliver = { res ->
                    captureDelivered.set(res)
                    captureDone.countDown()
                },
                resolveFallbackUsername = { _, _ -> "recovered@example.invalid" },
            )
            assertTrue(captureDone.await(2, TimeUnit.SECONDS))
            assertEquals("intent-save-1", captureDelivered.get())
            assertEquals("recovered@example.invalid", captured.get()?.username)
        } finally {
            exec.shutdownNow()
            main.shutdownNow()
        }
    }
}
