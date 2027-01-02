package tech.taicheng.keeva

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.IntentSender
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.service.autofill.AutofillService
import android.service.autofill.Dataset
import android.service.autofill.Field
import android.service.autofill.FillCallback
import android.service.autofill.FillRequest
import android.service.autofill.FillResponse
import android.service.autofill.InlinePresentation
import android.service.autofill.Presentations
import android.service.autofill.SaveCallback
import android.service.autofill.SaveInfo
import android.service.autofill.SaveRequest
import android.view.View
import android.view.autofill.AutofillId
import android.widget.RemoteViews
import android.widget.inline.InlinePresentationSpec
import androidx.annotation.RequiresApi
import androidx.autofill.inline.UiVersions
import androidx.autofill.inline.v1.InlineSuggestionUi
import java.util.concurrent.Executor
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private object Api33AutofillDatasetBuilder {
    fun build(
        menuPresentation: RemoteViews,
        inlinePresentation: InlinePresentation?,
        authentication: IntentSender?,
        fieldIds: List<AutofillId>,
    ): Dataset {
        val presentations = Presentations.Builder()
            .setMenuPresentation(menuPresentation)
            .setDialogPresentation(menuPresentation)
        if (inlinePresentation != null) {
            presentations.setInlinePresentation(inlinePresentation)
        }
        val builtPresentations = presentations.build()
        val datasetBuilder = Dataset.Builder(builtPresentations)
            .setAuthentication(authentication)
        for (id in fieldIds) {
            datasetBuilder.setField(
                id,
                Field.Builder()
                    .setPresentations(builtPresentations)
                    .build(),
            )
        }
        return datasetBuilder.build()
    }
}

@Suppress("DEPRECATION")
internal fun buildLegacyAutofillDataset(
    menuPresentation: RemoteViews,
    inlinePresentation: InlinePresentation?,
    authentication: IntentSender?,
    fieldIds: List<AutofillId>,
): Dataset {
    val datasetBuilder = Dataset.Builder(menuPresentation)
    datasetBuilder.setAuthentication(authentication)
    if (inlinePresentation != null) {
        datasetBuilder.setInlinePresentation(inlinePresentation)
    }
    for (id in fieldIds) {
        datasetBuilder.setValue(id, null)
    }
    return datasetBuilder.build()
}

internal fun buildAutofillDataset(
    menuPresentation: RemoteViews,
    inlinePresentation: InlinePresentation?,
    authentication: IntentSender?,
    fieldIds: List<AutofillId>,
): Dataset = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
    Api33AutofillDatasetBuilder.build(
        menuPresentation = menuPresentation,
        inlinePresentation = inlinePresentation,
        authentication = authentication,
        fieldIds = fieldIds,
    )
} else {
    buildLegacyAutofillDataset(
        menuPresentation = menuPresentation,
        inlinePresentation = inlinePresentation,
        authentication = authentication,
        fieldIds = fieldIds,
    )
}

internal data class DelayedUsernameState<ID : Any>(
    val appId: String,
    val webDomain: String?,
    val webScheme: String?,
    val usernameId: ID,
)

internal data class AutofillSavePlan<ID : Any>(
    val saveType: Int,
    val requiredId: ID?,
    val optionalIds: List<ID>,
    val flags: Int = 0,
    val appId: String,
    val webDomain: String?,
    val webScheme: String?,
    val kind: CredentialCaptureKind,
    val confirmPasswordId: ID?,
    val currentPasswordId: ID?,
    val usernameId: ID?,
    val fallbackUsernameId: ID? = null,
)

internal data class AutofillSaveMetadata<ID : Any>(
    val appId: String,
    val webDomain: String?,
    val webScheme: String?,
    val kind: CredentialCaptureKind,
    val passwordId: ID,
    val confirmPasswordId: ID? = null,
    val currentPasswordId: ID? = null,
    val usernameId: ID? = null,
    val fallbackUsernameId: ID? = null,
)

internal interface AutofillResponseBuilder<ID : Any, R> {
    fun string(resId: Int): String
    fun addDataset(
        title: String,
        subtitle: String,
        intentSpec: FillIntentSpec,
        fieldIds: List<ID>,
    )
    fun setSaveInfo(plan: AutofillSavePlan<ID>) = Unit
    fun build(): R?
}

class KeevaAutofillService : AutofillService() {
    override fun onFillRequest(
        request: FillRequest,
        cancellationSignal: CancellationSignal,
        callback: FillCallback,
    ) {
        val mainPoster = defaultMainDispatcher()
        val completed = AtomicBoolean(false)
        fun completeOnMain(response: FillResponse?) {
            mainPoster {
                if (completed.compareAndSet(false, true)) {
                    callback.onSuccess(response)
                }
            }
        }
        cancellationSignal.setOnCancelListener { completeOnMain(null) }
        val structures = request.fillContexts.mapNotNull { it.structure }
        val fillContext = request.fillContexts.lastOrNull()
        val structure = fillContext?.structure
        if (cancellationSignal.isCanceled || structure == null) {
            completeOnMain(null)
            return
        }

        val focusedId = fillContext.focusedId
        val delayedUsername = readDelayedUsernameFromBundle(request.clientState)
        executeFillRequestAsync(
            queryExecutor = SystemAutofillNative.queryExecutor,
            mainPoster = mainPoster,
            prepareBackend = {
                SystemAutofillNative.ensureLoaded(applicationContext)
                AndroidPlatformHost.wakeNow()
            },
            parseForm = { AssistStructureParser.parse(structure, focusedId = focusedId) },
            backend = SystemAutofillNative,
            nowMsProvider = { System.currentTimeMillis() },
            isCancelled = { cancellationSignal.isCanceled || completed.get() },
            sinkFactory = { androidResponseBuilder(request) },
            deliver = { response ->
                if (completed.compareAndSet(false, true)) {
                    callback.onSuccess(response)
                }
            },
            delayedUsername = delayedUsername,
            passthroughPlan = {
                delayedUsername?.let { delayed ->
                    val (webDomain, webScheme) = AssistStructureParser.extractOrigin(structure)
                    buildDelayedPassthroughPlan(
                        delayedUsername = delayed,
                        currentAppId = structure.activityComponent?.packageName,
                        currentWebDomain = webDomain,
                        currentWebScheme = webScheme,
                    )
                }
            },
            stageObservedUsername = { parsed, backend, nowMs ->
                val needsStage = delayedUsername != null || parsed?.usernameId != null
                if (needsStage) {
                    val values = AssistStructureParser.collectTextValues(structures)
                    if (delayedUsername != null) {
                        val value = values[delayedUsername.usernameId]?.trim()
                        if (!value.isNullOrEmpty()) {
                            backend.stageAutofillUsername(
                                SystemAutofillStageUsernameRequest(
                                    appId = delayedUsername.appId,
                                    webDomain = delayedUsername.webDomain,
                                    webScheme = delayedUsername.webScheme,
                                    username = value,
                                ),
                                nowMs,
                            )
                        }
                    }
                    if (parsed?.usernameId != null) {
                        val value = values[parsed.usernameId]?.trim()
                        if (!value.isNullOrEmpty()) {
                            backend.stageAutofillUsername(
                                SystemAutofillStageUsernameRequest(
                                    appId = parsed.appId,
                                    webDomain = parsed.webDomain,
                                    webScheme = parsed.webScheme,
                                    username = value,
                                ),
                                nowMs,
                            )
                        }
                    }
                }
            },
        )
    }

    override fun onSaveRequest(request: SaveRequest, callback: SaveCallback) {
        val mainPoster = defaultMainDispatcher()
        val completed = AtomicBoolean(false)
        fun completeSuccess(intentSender: IntentSender? = null) {
            mainPoster {
                if (completed.compareAndSet(false, true)) {
                    if (intentSender != null) {
                        callback.onSuccess(intentSender)
                    } else {
                        callback.onSuccess()
                    }
                }
            }
        }
        val structures = request.fillContexts.mapNotNull { it.structure }
        val structure = structures.lastOrNull()
        if (structure == null) {
            completeSuccess()
            return
        }
        val clientState = request.clientState
        executeSaveRequestAsync(
            queryExecutor = SystemAutofillNative.queryExecutor,
            mainPoster = mainPoster,
            prepareBackend = {
                SystemAutofillNative.ensureLoaded(applicationContext)
                AndroidPlatformHost.wakeNow()
            },
            resolveMetadata = {
                readSaveMetadataFromBundle(clientState)
                    ?: AssistStructureParser.parse(structure)?.let { parsed ->
                        parsed.saveSpec?.let { spec ->
                            AutofillSaveMetadata(
                                appId = parsed.appId,
                                webDomain = parsed.webDomain,
                                webScheme = parsed.webScheme,
                                kind = parsed.kind,
                                passwordId = spec.passwordId,
                                confirmPasswordId = spec.confirmPasswordId,
                                currentPasswordId = spec.currentPasswordId,
                                usernameId = spec.usernameId,
                            )
                        }
                    }
            },
            collectValues = { AssistStructureParser.collectTextValues(structures) },
            backend = SystemAutofillNative,
            nowMsProvider = { System.currentTimeMillis() },
            buildSaveIntentSender = { saveId ->
                val spec = buildSaveIntentSpec(saveId)
                PendingIntent.getActivity(
                    this,
                    spec.requestCode,
                    spec.toIntent(this),
                    spec.flags,
                ).intentSender
            },
            deliver = ::completeSuccess,
            resolveDelayedUsername = {
                readDelayedUsernameFromBundle(clientState)
                    ?: AssistStructureParser.parse(structure)?.let { parsed ->
                        if (parsed.usernameId != null && parsed.passwordId == null && parsed.otpId == null) {
                            DelayedUsernameState(
                                appId = parsed.appId,
                                webDomain = parsed.webDomain,
                                webScheme = parsed.webScheme,
                                usernameId = parsed.usernameId,
                            )
                        } else {
                            null
                        }
                    }
            },
            resolveFallbackUsername = { metadata, values ->
                var found: String? = null
                for (index in structures.size - 2 downTo 0) {
                    val prev = AssistStructureParser.parse(structures[index]) ?: continue
                    val prevUserId = prev.saveSpec?.usernameId ?: prev.usernameId ?: continue
                    val candidate = DelayedUsernameState(
                        appId = prev.appId,
                        webDomain = prev.webDomain,
                        webScheme = prev.webScheme,
                        usernameId = prevUserId,
                    )
                    if (!isCompatibleDelayedUsername(candidate, metadata.appId, metadata.webDomain, metadata.webScheme)) {
                        continue
                    }
                    val text = values[prevUserId]?.trim()
                    if (!text.isNullOrEmpty()) {
                        found = text
                        break
                    }
                }
                found
            },
        )
    }

    internal fun <ID : Any, R> executeSaveRequestAsync(
        queryExecutor: Executor,
        mainPoster: (Runnable) -> Unit,
        prepareBackend: () -> Unit,
        resolveMetadata: () -> AutofillSaveMetadata<ID>?,
        collectValues: () -> Map<ID, String>,
        backend: SystemAutofillBackend,
        nowMsProvider: () -> Long,
        buildSaveIntentSender: (String) -> R,
        deliver: (R?) -> Unit,
        resolveDelayedUsername: () -> DelayedUsernameState<ID>? = { null },
        resolveFallbackUsername: (AutofillSaveMetadata<ID>, Map<ID, String>) -> String? = { _, _ -> null },
    ) {
        fun postEmpty() {
            mainPoster { deliver(null) }
        }
        try {
            queryExecutor.execute {
                try {
                    prepareBackend()
                    val values = collectValues()
                    val metadata = resolveMetadata() ?: run {
                        val delayed = resolveDelayedUsername()
                        val delayedValue = delayed?.let { values[it.usernameId]?.trim() }
                        if (delayed != null && !delayedValue.isNullOrEmpty()) {
                            backend.stageAutofillUsername(
                                SystemAutofillStageUsernameRequest(
                                    appId = delayed.appId,
                                    webDomain = delayed.webDomain,
                                    webScheme = delayed.webScheme,
                                    username = delayedValue,
                                ),
                                nowMsProvider(),
                            )
                        }
                        postEmpty()
                        return@execute
                    }
                    val primaryUser = metadata.usernameId?.let(values::get)
                    val secondaryUser = metadata.fallbackUsernameId?.let(values::get)
                    val fallbackUsername = if (primaryUser.isNullOrBlank() && secondaryUser.isNullOrBlank()) {
                        resolveFallbackUsername(metadata, values)
                    } else {
                        null
                    }
                    val capture = extractSaveCaptureRequest(
                        metadata = metadata,
                        values = values,
                        fallbackUsername = fallbackUsername,
                    ) ?: run {
                        postEmpty()
                        return@execute
                    }
                    when (val result = backend.captureAutofillSave(capture, nowMsProvider())) {
                        is SystemCredentialCaptureResponse.Pending -> mainPoster {
                            deliver(buildSaveIntentSender(result.saveId))
                        }
                        SystemCredentialCaptureResponse.Noop,
                        SystemCredentialCaptureResponse.Invalid,
                        -> postEmpty()
                    }
                } catch (_: RuntimeException) {
                    postEmpty()
                }
            }
        } catch (_: RuntimeException) {
            postEmpty()
        }
    }

    internal fun <ID : Any, R> executeFillRequestAsync(
        queryExecutor: Executor,
        mainPoster: (Runnable) -> Unit,
        prepareBackend: () -> Unit,
        parseForm: () -> ParsedAutofillForm<ID>?,
        backend: SystemAutofillBackend,
        nowMsProvider: () -> Long,
        isCancelled: () -> Boolean,
        sinkFactory: () -> AutofillResponseBuilder<ID, R>,
        deliver: (R?) -> Unit,
        delayedUsername: DelayedUsernameState<ID>? = null,
        passthroughPlan: () -> AutofillSavePlan<ID>? = { null },
        stageObservedUsername: (ParsedAutofillForm<ID>?, SystemAutofillBackend, Long) -> Unit = { _, _, _ -> },
    ) {
        fun postResult(response: R?) {
            mainPoster { deliver(response) }
        }
        try {
            queryExecutor.execute {
                if (isCancelled()) {
                    postResult(null)
                    return@execute
                }
                prepareBackend()
                val parsed = parseForm()
                val nowMs = nowMsProvider()
                stageObservedUsername(parsed, backend, nowMs)
                if (parsed == null) {
                    val plan = passthroughPlan()
                    if (plan == null || isCancelled()) {
                        postResult(null)
                        return@execute
                    }
                    mainPoster {
                        if (isCancelled()) {
                            deliver(null)
                        } else {
                            val sink = sinkFactory()
                            sink.setSaveInfo(plan)
                            deliver(sink.build())
                        }
                    }
                    return@execute
                }
                if (isCancelled()) {
                    postResult(null)
                    return@execute
                }
                val query = SystemFillQueryRequest(
                    appId = parsed.appId,
                    webDomain = parsed.webDomain,
                    webScheme = parsed.webScheme,
                    fieldSet = parsed.fieldSet,
                    requireUsernameAndPassword = false,
                )
                val queryResult = backend.query(query, nowMs)
                if (isCancelled()) {
                    postResult(null)
                    return@execute
                }
                mainPoster {
                    if (isCancelled()) {
                        deliver(null)
                    } else {
                        deliver(
                            buildResponseWith(
                                parsed = parsed,
                                result = queryResult,
                                sink = sinkFactory(),
                                delayedUsername = delayedUsername,
                            ),
                        )
                    }
                }
            }
        } catch (_: RuntimeException) {
            postResult(null)
        }
    }

    internal fun <ID : Any, R> fillWithBackend(
        backend: SystemAutofillBackend,
        parsed: ParsedAutofillForm<ID>,
        nowMs: Long,
        sink: AutofillResponseBuilder<ID, R>,
        delayedUsername: DelayedUsernameState<ID>? = null,
    ): R? {
        val query = SystemFillQueryRequest(
            appId = parsed.appId,
            webDomain = parsed.webDomain,
            webScheme = parsed.webScheme,
            fieldSet = parsed.fieldSet,
            requireUsernameAndPassword = false,
        )
        val result = backend.query(query, nowMs)
        return buildResponseWith(
            parsed = parsed,
            result = result,
            sink = sink,
            delayedUsername = delayedUsername,
        )
    }

    internal fun <ID : Any, R> buildResponseWith(
        parsed: ParsedAutofillForm<ID>,
        result: SystemFillQueryResponse,
        sink: AutofillResponseBuilder<ID, R>,
        delayedUsername: DelayedUsernameState<ID>? = null,
    ): R? {
        val ids = listOfNotNull(parsed.usernameId, parsed.passwordId, parsed.otpId)
        when (result) {
            is SystemFillQueryResponse.Locked -> addLockedDataset(parsed, result, ids, sink)
            is SystemFillQueryResponse.Candidates -> addCandidateDatasets(parsed, result, ids, sink)
            SystemFillQueryResponse.InvalidRequest -> return null
        }
        val isSuppressedEmpty = result is SystemFillQueryResponse.Candidates &&
            result.targetLabel.isEmpty() &&
            !result.showAppSearch &&
            result.items.isEmpty()
        if (!isSuppressedEmpty) {
            buildSavePlan(parsed, delayedUsername)?.let(sink::setSaveInfo)
        }
        return sink.build()
    }

    private fun <ID : Any, R> addLockedDataset(
        parsed: ParsedAutofillForm<ID>,
        result: SystemFillQueryResponse.Locked,
        ids: List<ID>,
        sink: AutofillResponseBuilder<ID, R>,
    ) {
        val subtitleRes = if (result.hasTargetVault) {
            R.string.autofill_unlock_subtitle_vault
        } else {
            R.string.autofill_unlock_subtitle_open
        }
        sink.addDataset(
            title = sink.string(R.string.autofill_unlock_title),
            subtitle = sink.string(subtitleRes),
            intentSpec = baseIntentSpec(
                targetActivity = AutofillActivity::class.java,
                parsed = parsed,
                targetLabel = null,
                entryToken = null,
            ),
            fieldIds = ids,
        )
    }

    private fun <ID : Any, R> addCandidateDatasets(
        parsed: ParsedAutofillForm<ID>,
        result: SystemFillQueryResponse.Candidates,
        ids: List<ID>,
        sink: AutofillResponseBuilder<ID, R>,
    ) {
        val fallbackTitle = sink.string(R.string.autofill_entry_fallback)
        for (item in result.items) {
            val targetClass = if (item.requiresConfirmation) {
                AutofillActivity::class.java
            } else {
                AutofillFastPathActivity::class.java
            }
            val title = item.primaryDisplay?.takeIf { it.isNotEmpty() } ?: fallbackTitle
            val subtitle = item.secondaryDisplay.orEmpty()
            sink.addDataset(
                title = title,
                subtitle = subtitle,
                intentSpec = baseIntentSpec(
                    targetActivity = targetClass,
                    parsed = parsed,
                    targetLabel = result.targetLabel,
                    entryToken = item.entryToken,
                ),
                fieldIds = ids,
            )
        }
        if (result.showAppSearch) {
            sink.addDataset(
                title = sink.string(R.string.autofill_search_action),
                subtitle = result.targetLabel,
                intentSpec = baseIntentSpec(
                    targetActivity = AutofillActivity::class.java,
                    parsed = parsed,
                    targetLabel = result.targetLabel,
                    entryToken = null,
                ),
                fieldIds = ids,
            )
        }
    }

    private fun androidResponseBuilder(request: FillRequest): AutofillResponseBuilder<AutofillId, FillResponse> {
        val specs = request.inlineSuggestionsRequest?.inlinePresentationSpecs.orEmpty()
        val maxInline = request.inlineSuggestionsRequest?.maxSuggestionCount ?: 0
        val builder = FillResponse.Builder()
        var datasetCount = 0
        var hasSaveInfo = false
        var inlineIndex = 0
        return object : AutofillResponseBuilder<AutofillId, FillResponse> {
            override fun string(resId: Int): String = getString(resId)

            override fun addDataset(
                title: String,
                subtitle: String,
                intentSpec: FillIntentSpec,
                fieldIds: List<AutofillId>,
            ) {
                val pending = PendingIntent.getActivity(
                    this@KeevaAutofillService,
                    intentSpec.requestCode,
                    intentSpec.toIntent(this@KeevaAutofillService),
                    intentSpec.flags,
                )
                val remoteViews = buildMenuRemoteViews(title, subtitle)
                var inlinePresentation: InlinePresentation? = null
                if (inlineIndex < maxInline && specs.isNotEmpty()) {
                    val spec = specs[minOf(inlineIndex, specs.lastIndex)]
                    if (UiVersions.getVersions(spec.style).contains(UiVersions.INLINE_UI_VERSION_1)) {
                        inlinePresentation = buildInlinePresentation(pending, title, subtitle, spec)
                        inlineIndex++
                    }
                }
                builder.addDataset(
                    buildAutofillDataset(
                        menuPresentation = remoteViews,
                        inlinePresentation = inlinePresentation,
                        authentication = pending.intentSender,
                        fieldIds = fieldIds,
                    ),
                )
                datasetCount++
            }

            override fun setSaveInfo(plan: AutofillSavePlan<AutofillId>) {
                val saveBuilder = if (plan.requiredId != null) {
                    SaveInfo.Builder(plan.saveType, arrayOf(plan.requiredId))
                } else {
                    SaveInfo.Builder(plan.saveType)
                }
                if (plan.optionalIds.isNotEmpty()) {
                    saveBuilder.setOptionalIds(plan.optionalIds.toTypedArray())
                }
                if (plan.flags != 0) {
                    saveBuilder.setFlags(plan.flags)
                }
                builder.setSaveInfo(saveBuilder.build())
                builder.setClientState(buildSaveClientState(plan))
                hasSaveInfo = true
            }

            override fun build(): FillResponse? =
                if (datasetCount > 0 || hasSaveInfo) builder.build() else null
        }
    }

    private fun buildSaveClientState(plan: AutofillSavePlan<AutofillId>): Bundle = Bundle().apply {
        if (plan.requiredId != null) {
            putString(KEY_SAVE_APP_ID, plan.appId)
            plan.webDomain?.let { putString(KEY_SAVE_WEB_DOMAIN, it) }
            plan.webScheme?.let { putString(KEY_SAVE_WEB_SCHEME, it) }
            putString(KEY_SAVE_KIND, plan.kind.wire)
            putParcelable(KEY_SAVE_PASSWORD_ID, plan.requiredId)
            plan.confirmPasswordId?.let { putParcelable(KEY_SAVE_CONFIRM_PASSWORD_ID, it) }
            plan.currentPasswordId?.let { putParcelable(KEY_SAVE_CURRENT_PASSWORD_ID, it) }
            plan.usernameId?.let { putParcelable(KEY_SAVE_USERNAME_ID, it) }
            plan.fallbackUsernameId?.let { putParcelable(KEY_SAVE_FALLBACK_USERNAME_ID, it) }
        } else if (plan.usernameId != null) {
            putString(KEY_DELAYED_APP_ID, plan.appId)
            plan.webDomain?.let { putString(KEY_DELAYED_WEB_DOMAIN, it) }
            plan.webScheme?.let { putString(KEY_DELAYED_WEB_SCHEME, it) }
            putParcelable(KEY_DELAYED_USERNAME_ID, plan.usernameId)
        }
    }

    private fun readSaveMetadataFromBundle(bundle: Bundle?): AutofillSaveMetadata<AutofillId>? {
        if (bundle == null) return null
        val appId = bundle.getString(KEY_SAVE_APP_ID)?.takeIf { it.isNotEmpty() } ?: return null
        val passwordId = AutofillIntentContract.getAutofillIdFromBundle(bundle, KEY_SAVE_PASSWORD_ID)
            ?: return null
        return AutofillSaveMetadata(
            appId = appId,
            webDomain = bundle.getString(KEY_SAVE_WEB_DOMAIN),
            webScheme = bundle.getString(KEY_SAVE_WEB_SCHEME),
            kind = CredentialCaptureKind.fromWire(bundle.getString(KEY_SAVE_KIND)),
            passwordId = passwordId,
            confirmPasswordId = AutofillIntentContract.getAutofillIdFromBundle(bundle, KEY_SAVE_CONFIRM_PASSWORD_ID),
            currentPasswordId = AutofillIntentContract.getAutofillIdFromBundle(bundle, KEY_SAVE_CURRENT_PASSWORD_ID),
            usernameId = AutofillIntentContract.getAutofillIdFromBundle(bundle, KEY_SAVE_USERNAME_ID),
            fallbackUsernameId = AutofillIntentContract.getAutofillIdFromBundle(bundle, KEY_SAVE_FALLBACK_USERNAME_ID),
        )
    }

    private fun readDelayedUsernameFromBundle(bundle: Bundle?): DelayedUsernameState<AutofillId>? {
        if (bundle == null) return null
        val appId = bundle.getString(KEY_DELAYED_APP_ID)?.takeIf { it.isNotEmpty() } ?: return null
        val usernameId = AutofillIntentContract.getAutofillIdFromBundle(bundle, KEY_DELAYED_USERNAME_ID)
            ?: return null
        return DelayedUsernameState(
            appId = appId,
            webDomain = bundle.getString(KEY_DELAYED_WEB_DOMAIN),
            webScheme = bundle.getString(KEY_DELAYED_WEB_SCHEME),
            usernameId = usernameId,
        )
    }

    private fun buildSaveIntentSpec(saveId: String): FillIntentSpec {
        val requestCode = nextRequestCode()
        return FillIntentSpec(
            targetActivity = AutofillActivity::class.java,
            requestCode = requestCode,
            flags = PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_MUTABLE,
            action = FillPendingIntentAllocator.intentAction(requestCode),
            identifier = FillPendingIntentAllocator.intentIdentifier(requestCode),
            mode = AutofillIntentContract.MODE_CREDENTIAL_SAVE,
            saveId = saveId,
        )
    }

    @SuppressLint("RestrictedApi")
    private fun buildInlinePresentation(
        pending: PendingIntent,
        title: String,
        subtitle: String,
        spec: InlinePresentationSpec,
    ): InlinePresentation {
        val sliceBuilder = InlineSuggestionUi.newContentBuilder(pending).setTitle(title)
        if (subtitle.isNotEmpty()) {
            sliceBuilder.setSubtitle(subtitle)
        }
        return InlinePresentation(sliceBuilder.build().slice, spec, false)
    }

    private fun buildMenuRemoteViews(title: String, subtitle: String): RemoteViews {
        val views = RemoteViews(packageName, R.layout.autofill_dataset_item)
        views.setTextViewText(R.id.autofill_title, title)
        views.setTextViewText(R.id.autofill_subtitle, subtitle)
        views.setViewVisibility(
            R.id.autofill_subtitle,
            if (subtitle.isEmpty()) View.GONE else View.VISIBLE,
        )
        return views
    }

    private fun <ID : Any> baseIntentSpec(
        targetActivity: Class<*>,
        parsed: ParsedAutofillForm<ID>,
        targetLabel: String?,
        entryToken: String?,
    ): FillIntentSpec {
        val requestCode = nextRequestCode()
        return FillIntentSpec(
            targetActivity = targetActivity,
            requestCode = requestCode,
            flags = PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_MUTABLE,
            action = FillPendingIntentAllocator.intentAction(requestCode),
            identifier = FillPendingIntentAllocator.intentIdentifier(requestCode),
            mode = AutofillIntentContract.MODE_AUTOFILL,
            appId = parsed.appId,
            webDomain = parsed.webDomain,
            webScheme = parsed.webScheme,
            fieldSet = parsed.fieldSet.wire,
            requireUsernameAndPassword = false,
            targetLabel = targetLabel,
            entryToken = entryToken,
            usernameId = parsed.usernameId as? AutofillId,
            passwordId = parsed.passwordId as? AutofillId,
            otpId = parsed.otpId as? AutofillId,
        )
    }

    companion object {
        private const val KEY_SAVE_APP_ID = "keeva.save.app_id"
        private const val KEY_SAVE_WEB_DOMAIN = "keeva.save.web_domain"
        private const val KEY_SAVE_WEB_SCHEME = "keeva.save.web_scheme"
        private const val KEY_SAVE_KIND = "keeva.save.kind"
        private const val KEY_SAVE_PASSWORD_ID = "keeva.save.password_id"
        private const val KEY_SAVE_CONFIRM_PASSWORD_ID = "keeva.save.confirm_password_id"
        private const val KEY_SAVE_CURRENT_PASSWORD_ID = "keeva.save.current_password_id"
        private const val KEY_SAVE_USERNAME_ID = "keeva.save.username_id"
        private const val KEY_SAVE_FALLBACK_USERNAME_ID = "keeva.save.fallback_username_id"
        private const val KEY_DELAYED_APP_ID = "keeva.delayed.app_id"
        private const val KEY_DELAYED_WEB_DOMAIN = "keeva.delayed.web_domain"
        private const val KEY_DELAYED_WEB_SCHEME = "keeva.delayed.web_scheme"
        private const val KEY_DELAYED_USERNAME_ID = "keeva.delayed.username_id"

        internal fun nextRequestCode(): Int = FillPendingIntentAllocator.nextRequestCode()

        internal fun <ID : Any> isCompatibleDelayedUsername(
            delayed: DelayedUsernameState<ID>,
            appId: String,
            webDomain: String?,
            webScheme: String?,
        ): Boolean {
            if (delayed.appId != appId) return false
            val delayedDomain = delayed.webDomain?.trim()?.takeIf { it.isNotEmpty() }
            val currentDomain = webDomain?.trim()?.takeIf { it.isNotEmpty() }
            if (delayedDomain == null && currentDomain == null) return true
            if (delayedDomain == null || currentDomain == null) return false
            val delayedScheme = delayed.webScheme?.trim()?.takeIf { it.isNotEmpty() }?.lowercase() ?: "https"
            val currentScheme = webScheme?.trim()?.takeIf { it.isNotEmpty() }?.lowercase() ?: "https"
            return delayedDomain.equals(currentDomain, ignoreCase = true) && delayedScheme == currentScheme
        }

        internal fun <ID : Any> buildDelayedPassthroughPlan(
            delayedUsername: DelayedUsernameState<ID>,
            currentAppId: String?,
            currentWebDomain: String?,
            currentWebScheme: String?,
        ): AutofillSavePlan<ID>? {
            if (currentAppId != delayedUsername.appId) return null
            val normalizedDomain = currentWebDomain?.trim()?.takeIf { it.isNotEmpty() }
            if (normalizedDomain != null &&
                !isCompatibleDelayedUsername(delayedUsername, currentAppId, normalizedDomain, currentWebScheme)
            ) {
                return null
            }
            return AutofillSavePlan(
                saveType = SaveInfo.SAVE_DATA_TYPE_GENERIC,
                requiredId = null,
                optionalIds = emptyList(),
                flags = SaveInfo.FLAG_DELAY_SAVE,
                appId = delayedUsername.appId,
                webDomain = delayedUsername.webDomain,
                webScheme = delayedUsername.webScheme,
                kind = CredentialCaptureKind.LOGIN,
                confirmPasswordId = null,
                currentPasswordId = null,
                usernameId = delayedUsername.usernameId,
                fallbackUsernameId = null,
            )
        }

        internal fun <ID : Any> buildSavePlan(
            parsed: ParsedAutofillForm<ID>,
            delayedUsername: DelayedUsernameState<ID>? = null,
        ): AutofillSavePlan<ID>? {
            val spec = parsed.saveSpec
            if (spec != null) {
                val compatible = delayedUsername?.takeIf {
                    isCompatibleDelayedUsername(it, parsed.appId, parsed.webDomain, parsed.webScheme)
                }
                val usernameId = spec.usernameId ?: compatible?.usernameId
                val fallbackUsernameId = compatible?.usernameId?.takeIf {
                    spec.usernameId != null && it != spec.usernameId
                }
                val saveType = if (usernameId != null) {
                    SaveInfo.SAVE_DATA_TYPE_PASSWORD or SaveInfo.SAVE_DATA_TYPE_USERNAME
                } else {
                    SaveInfo.SAVE_DATA_TYPE_PASSWORD
                }
                val optionalIds = listOfNotNull(
                    usernameId,
                    fallbackUsernameId,
                    spec.currentPasswordId,
                    spec.confirmPasswordId,
                ).distinct().filter { it != spec.passwordId }
                return AutofillSavePlan(
                    saveType = saveType,
                    requiredId = spec.passwordId,
                    optionalIds = optionalIds,
                    flags = 0,
                    appId = parsed.appId,
                    webDomain = parsed.webDomain,
                    webScheme = parsed.webScheme,
                    kind = parsed.kind,
                    confirmPasswordId = spec.confirmPasswordId,
                    currentPasswordId = spec.currentPasswordId,
                    usernameId = usernameId,
                    fallbackUsernameId = fallbackUsernameId,
                )
            }
            if (parsed.usernameId != null && parsed.passwordId == null && parsed.otpId == null) {
                return AutofillSavePlan(
                    saveType = SaveInfo.SAVE_DATA_TYPE_GENERIC,
                    requiredId = null,
                    optionalIds = listOf(parsed.usernameId),
                    flags = SaveInfo.FLAG_DELAY_SAVE,
                    appId = parsed.appId,
                    webDomain = parsed.webDomain,
                    webScheme = parsed.webScheme,
                    kind = CredentialCaptureKind.LOGIN,
                    confirmPasswordId = null,
                    currentPasswordId = null,
                    usernameId = parsed.usernameId,
                    fallbackUsernameId = null,
                )
            }
            return null
        }

        internal fun <ID : Any> extractSaveCaptureRequest(
            metadata: AutofillSaveMetadata<ID>,
            values: Map<ID, String>,
            fallbackUsername: String? = null,
        ): SystemAutofillSaveCaptureRequest? {
            val password = values[metadata.passwordId].orEmpty()
            if (password.isEmpty()) return null
            val username = metadata.usernameId?.let(values::get)?.takeIf { it.isNotBlank() }
                ?: metadata.fallbackUsernameId?.let(values::get)?.takeIf { it.isNotBlank() }
                ?: fallbackUsername?.takeIf { it.isNotBlank() }
                ?: ""
            val currentPassword = metadata.currentPasswordId?.let(values::get)?.takeIf { it.isNotEmpty() }
            val confirmPassword = metadata.confirmPasswordId?.let(values::get)?.takeIf { it.isNotEmpty() }
            return SystemAutofillSaveCaptureRequest(
                appId = metadata.appId,
                webDomain = metadata.webDomain,
                webScheme = metadata.webScheme,
                kind = metadata.kind,
                username = username,
                password = password,
                currentPassword = currentPassword,
                confirmPassword = confirmPassword,
            )
        }
    }
}
