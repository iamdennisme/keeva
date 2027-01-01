package tech.taicheng.keeva

import org.json.JSONArray
import org.json.JSONObject

enum class SystemFillFieldSet(val wire: String) {
    USERNAME("username"),
    PASSWORD("password"),
    USERNAME_PASSWORD("usernamePassword"),
    TOTP("totp"),
    ;

    companion object {
        fun fromWire(value: String?): SystemFillFieldSet? =
            entries.firstOrNull { it.wire == value }
    }
}

enum class CredentialCaptureKind(val wire: String) {
    LOGIN("login"),
    SIGNUP("signup"),
    CHANGE_PASSWORD("changePassword"),
    ;

    companion object {
        fun fromWire(value: String?): CredentialCaptureKind =
            entries.firstOrNull { it.wire == value } ?: LOGIN
    }
}

data class SystemAssistSaveSpec(
    val passwordNode: Int,
    val confirmPasswordNode: Int? = null,
    val currentPasswordNode: Int? = null,
    val usernameNode: Int? = null,
)

enum class SystemFillMatchLevel(val wire: String) {
    APP("app"),
    HOST("host"),
    SITE("site"),
    MANUAL("manual"),
    ;

    companion object {
        fun fromWire(value: String?): SystemFillMatchLevel =
            entries.firstOrNull { it.wire == value } ?: MANUAL
    }
}

data class SystemFieldHint(
    val isPassword: Boolean = false,
    val isEmail: Boolean = false,
    val isNumeric: Boolean = false,
    val isMultiline: Boolean = false,
    val isHidden: Boolean = false,
    val focusableInput: Boolean = false,
    val autofillHints: List<String> = emptyList(),
    val htmlInputType: String? = null,
    val viewHint: String? = null,
    val viewIdEntry: String? = null,
    val htmlName: String? = null,
    val htmlId: String? = null,
    val htmlLabel: String? = null,
    val uaAutofillHints: String? = null,
)

data class RawAssistNode(
    val fieldHint: SystemFieldHint = SystemFieldHint(),
    val htmlTag: String? = null,
    val htmlAutocomplete: String? = null,
    val webDomain: String? = null,
    val webScheme: String? = null,
    val isFocused: Boolean = false,
)

sealed interface SystemClassifyAssistResponse {
    data class Classified(
        val appId: String,
        val webDomain: String?,
        val webScheme: String?,
        val usernameNode: Int?,
        val passwordNode: Int?,
        val otpNode: Int?,
        val fieldSet: SystemFillFieldSet,
        val kind: CredentialCaptureKind = CredentialCaptureKind.LOGIN,
        val currentPasswordNode: Int? = null,
        val newPasswordNode: Int? = null,
        val confirmPasswordNode: Int? = null,
        val saveSpec: SystemAssistSaveSpec? = null,
    ) : SystemClassifyAssistResponse

    data object None : SystemClassifyAssistResponse
    data object InvalidRequest : SystemClassifyAssistResponse
}

data class SystemFillQueryRequest(
    val appId: String? = null,
    val rawVerifiedOrigin: String? = null,
    val webDomain: String? = null,
    val webScheme: String? = null,
    val fieldSet: SystemFillFieldSet = SystemFillFieldSet.USERNAME_PASSWORD,
    val search: String? = null,
    val requireUsernameAndPassword: Boolean = false,
)

data class SystemFillCandidateItem(
    val entryToken: String,
    val title: String,
    val username: String,
    val primaryDisplay: String? = null,
    val secondaryDisplay: String? = null,
    val hasTotp: Boolean,
    val matchLevel: SystemFillMatchLevel,
    val requiresConfirmation: Boolean,
    val rememberAppId: String? = null,
)

sealed interface SystemFillQueryResponse {
    data class Locked(val hasTargetVault: Boolean) : SystemFillQueryResponse
    data class Candidates(
        val targetLabel: String,
        val showAppSearch: Boolean = false,
        val items: List<SystemFillCandidateItem>,
    ) : SystemFillQueryResponse

    data object InvalidRequest : SystemFillQueryResponse
}

sealed interface SystemFillConfirmResponse {
    data class Confirmed(val confirmationToken: String) : SystemFillConfirmResponse
    data class NeedsConfirmation(
        val targetLabel: String,
        val entryTitle: String,
    ) : SystemFillConfirmResponse

    data object Locked : SystemFillConfirmResponse
    data object InvalidToken : SystemFillConfirmResponse
    data object Expired : SystemFillConfirmResponse
    data object Unavailable : SystemFillConfirmResponse
}

sealed interface SystemFillReleaseResponse {
    data class Released(
        val username: String?,
        val password: String?,
        val totp: String?,
    ) : SystemFillReleaseResponse

    data class NeedsConfirmation(
        val targetLabel: String,
        val entryTitle: String,
        val rememberAppId: String? = null,
    ) : SystemFillReleaseResponse

    data object Locked : SystemFillReleaseResponse
    data object InvalidToken : SystemFillReleaseResponse
    data object Expired : SystemFillReleaseResponse
    data object Unavailable : SystemFillReleaseResponse
}

data class SystemAutofillStageUsernameRequest(
    val appId: String,
    val webDomain: String? = null,
    val webScheme: String? = null,
    val username: String,
)

data class SystemAutofillSaveCaptureRequest(
    val appId: String,
    val webDomain: String? = null,
    val webScheme: String? = null,
    val kind: CredentialCaptureKind = CredentialCaptureKind.LOGIN,
    val username: String = "",
    val password: String,
    val currentPassword: String? = null,
    val confirmPassword: String? = null,
)

data class SystemCredManSaveCaptureRequest(
    val appId: String,
    val rawVerifiedOrigin: String? = null,
    val username: String = "",
    val password: String,
)

sealed interface SystemCredentialCaptureResponse {
    data class Pending(val saveId: String, val locked: Boolean) : SystemCredentialCaptureResponse
    data object Noop : SystemCredentialCaptureResponse
    data object Invalid : SystemCredentialCaptureResponse
}

sealed interface SystemCredentialBeginCreateResponse {
    data object Locked : SystemCredentialBeginCreateResponse
    data object Ready : SystemCredentialBeginCreateResponse
    data class Blocked(val reason: String) : SystemCredentialBeginCreateResponse
}

sealed interface SystemCredentialTakeCompletedResponse {
    data class Completed(val updated: Boolean) : SystemCredentialTakeCompletedResponse
    data object Pending : SystemCredentialTakeCompletedResponse
}

internal interface SystemAutofillBackend {
    fun privilegedBrowserAllowlist(): String
    fun classifyAssist(packageName: String, nodes: List<RawAssistNode>): SystemClassifyAssistResponse
    fun query(request: SystemFillQueryRequest, nowMs: Long): SystemFillQueryResponse
    fun confirm(entryToken: String, rememberApp: Boolean = false, nowMs: Long): SystemFillConfirmResponse
    fun release(entryToken: String, confirmationToken: String?, nowMs: Long): SystemFillReleaseResponse
    fun clear()
    fun stageAutofillUsername(
        request: SystemAutofillStageUsernameRequest,
        nowMs: Long,
    ) = Unit
    fun captureAutofillSave(
        request: SystemAutofillSaveCaptureRequest,
        nowMs: Long,
    ): SystemCredentialCaptureResponse = SystemCredentialCaptureResponse.Invalid
    fun captureCredManSave(
        request: SystemCredManSaveCaptureRequest,
        nowMs: Long,
    ): SystemCredentialCaptureResponse = SystemCredentialCaptureResponse.Invalid
    fun credentialBeginCreateStatus(): SystemCredentialBeginCreateResponse =
        SystemCredentialBeginCreateResponse.Locked
    fun credentialTakeCompleted(saveId: String): SystemCredentialTakeCompletedResponse =
        SystemCredentialTakeCompletedResponse.Pending
    fun credentialClear() = Unit
}

internal object SystemAutofillProtocol {
    fun encodeClassifyAssistJson(packageName: String, nodes: List<RawAssistNode>): String {
        val nodesArray = JSONArray()
        for (node in nodes) {
            nodesArray.put(encodeAssistNode(node))
        }
        val json = JSONObject()
        json.put("packageName", packageName)
        json.put("nodes", nodesArray)
        return json.toString()
    }

    private fun encodeAssistNode(node: RawAssistNode): JSONObject {
        val hintsArray = JSONArray()
        for (hint in node.fieldHint.autofillHints) {
            hintsArray.put(hint)
        }
        val fieldHintJson = JSONObject()
        fieldHintJson.put("isPassword", node.fieldHint.isPassword)
        fieldHintJson.put("isEmail", node.fieldHint.isEmail)
        fieldHintJson.put("isNumeric", node.fieldHint.isNumeric)
        fieldHintJson.put("isMultiline", node.fieldHint.isMultiline)
        fieldHintJson.put("isHidden", node.fieldHint.isHidden)
        fieldHintJson.put("focusableInput", node.fieldHint.focusableInput)
        fieldHintJson.put("autofillHints", hintsArray)
        fieldHintJson.put("htmlInputType", node.fieldHint.htmlInputType ?: JSONObject.NULL)
        fieldHintJson.put("viewHint", node.fieldHint.viewHint ?: JSONObject.NULL)
        fieldHintJson.put("viewIdEntry", node.fieldHint.viewIdEntry ?: JSONObject.NULL)
        fieldHintJson.put("htmlName", node.fieldHint.htmlName ?: JSONObject.NULL)
        fieldHintJson.put("htmlId", node.fieldHint.htmlId ?: JSONObject.NULL)
        fieldHintJson.put("htmlLabel", node.fieldHint.htmlLabel ?: JSONObject.NULL)
        fieldHintJson.put("uaAutofillHints", node.fieldHint.uaAutofillHints ?: JSONObject.NULL)

        val row = JSONObject()
        row.put("fieldHint", fieldHintJson)
        row.put("htmlTag", node.htmlTag ?: JSONObject.NULL)
        row.put("htmlAutocomplete", node.htmlAutocomplete ?: JSONObject.NULL)
        row.put("webDomain", node.webDomain ?: JSONObject.NULL)
        row.put("webScheme", node.webScheme ?: JSONObject.NULL)
        row.put("isFocused", node.isFocused)
        return row
    }

    fun decodeClassifyAssistResponse(rawJson: String): SystemClassifyAssistResponse {
        return try {
            val json = JSONObject(rawJson)
            when (json.optString("status")) {
                "classified" -> {
                    val fieldSet = SystemFillFieldSet.fromWire(json.optNullableString("fieldSet"))
                        ?: return SystemClassifyAssistResponse.InvalidRequest
                    val appId = json.optString("appId", "")
                    if (appId.isEmpty()) return SystemClassifyAssistResponse.InvalidRequest
                    val saveSpecObj = json.optJSONObject("saveSpec")
                    val saveSpec = saveSpecObj?.optNullableInt("passwordNode")?.let { pwNode ->
                        SystemAssistSaveSpec(
                            passwordNode = pwNode,
                            confirmPasswordNode = saveSpecObj.optNullableInt("confirmPasswordNode"),
                            currentPasswordNode = saveSpecObj.optNullableInt("currentPasswordNode"),
                            usernameNode = saveSpecObj.optNullableInt("usernameNode"),
                        )
                    }
                    SystemClassifyAssistResponse.Classified(
                        appId = appId,
                        webDomain = json.optNullableString("webDomain"),
                        webScheme = json.optNullableString("webScheme"),
                        usernameNode = json.optNullableInt("usernameNode"),
                        passwordNode = json.optNullableInt("passwordNode"),
                        otpNode = json.optNullableInt("otpNode"),
                        fieldSet = fieldSet,
                        kind = CredentialCaptureKind.fromWire(json.optNullableString("kind")),
                        currentPasswordNode = json.optNullableInt("currentPasswordNode"),
                        newPasswordNode = json.optNullableInt("newPasswordNode"),
                        confirmPasswordNode = json.optNullableInt("confirmPasswordNode"),
                        saveSpec = saveSpec,
                    )
                }
                "none" -> SystemClassifyAssistResponse.None
                else -> SystemClassifyAssistResponse.InvalidRequest
            }
        } catch (_: Throwable) {
            SystemClassifyAssistResponse.InvalidRequest
        }
    }

    fun encodeQueryJson(request: SystemFillQueryRequest): String {
        val json = JSONObject()
        json.put("appId", request.appId ?: JSONObject.NULL)
        json.put("rawVerifiedOrigin", request.rawVerifiedOrigin ?: JSONObject.NULL)
        json.put("webDomain", request.webDomain ?: JSONObject.NULL)
        json.put("webScheme", request.webScheme ?: JSONObject.NULL)
        json.put("fieldSet", request.fieldSet.wire)
        json.put("search", request.search ?: JSONObject.NULL)
        json.put("requireUsernameAndPassword", request.requireUsernameAndPassword)
        return json.toString()
    }

    fun decodeQueryResponse(rawJson: String): SystemFillQueryResponse {
        return try {
            val json = JSONObject(rawJson)
            when (json.optString("status")) {
                "locked" -> SystemFillQueryResponse.Locked(
                    hasTargetVault = json.optBoolean("hasTargetVault", false),
                )
                "candidates" -> {
                    val itemsJson: JSONArray = json.optJSONArray("items") ?: JSONArray()
                    val items = buildList {
                        for (i in 0 until itemsJson.length()) {
                            val row = itemsJson.optJSONObject(i) ?: continue
                            val token = row.optString("entryToken", "")
                            if (token.isEmpty()) continue
                            add(
                                SystemFillCandidateItem(
                                    entryToken = token,
                                    title = row.optString("title", ""),
                                    username = row.optString("username", ""),
                                    primaryDisplay = row.optNullableString("primaryDisplay"),
                                    secondaryDisplay = row.optNullableString("secondaryDisplay"),
                                    hasTotp = row.optBoolean("hasTotp", false),
                                    matchLevel = SystemFillMatchLevel.fromWire(
                                        row.optString("matchLevel", "manual"),
                                    ),
                                    requiresConfirmation = row.optBoolean("requiresConfirmation", false),
                                    rememberAppId = row.optNullableString("rememberAppId"),
                                ),
                            )
                        }
                    }
                    SystemFillQueryResponse.Candidates(
                        targetLabel = json.optString("targetLabel", ""),
                        showAppSearch = json.optBoolean("showAppSearch", false),
                        items = items,
                    )
                }
                else -> SystemFillQueryResponse.InvalidRequest
            }
        } catch (_: Throwable) {
            SystemFillQueryResponse.InvalidRequest
        }
    }

    fun decodeConfirmResponse(rawJson: String): SystemFillConfirmResponse {
        return try {
            val json = JSONObject(rawJson)
            when (json.optString("status")) {
                "confirmed" -> {
                    val token = json.optString("confirmationToken", "")
                    if (token.isEmpty()) {
                        SystemFillConfirmResponse.Unavailable
                    } else {
                        SystemFillConfirmResponse.Confirmed(confirmationToken = token)
                    }
                }
                "needsConfirmation" -> SystemFillConfirmResponse.NeedsConfirmation(
                    targetLabel = json.optString("targetLabel", ""),
                    entryTitle = json.optString("entryTitle", ""),
                )
                "locked" -> SystemFillConfirmResponse.Locked
                "invalidToken" -> SystemFillConfirmResponse.InvalidToken
                "expired" -> SystemFillConfirmResponse.Expired
                else -> SystemFillConfirmResponse.Unavailable
            }
        } catch (_: Throwable) {
            SystemFillConfirmResponse.Unavailable
        }
    }

    fun decodeReleaseResponse(rawJson: String): SystemFillReleaseResponse {
        return try {
            val json = JSONObject(rawJson)
            when (json.optString("status")) {
                "released" -> SystemFillReleaseResponse.Released(
                    username = json.optNullableString("username"),
                    password = json.optNullableString("password"),
                    totp = json.optNullableString("totp"),
                )
                "needsConfirmation" -> SystemFillReleaseResponse.NeedsConfirmation(
                    targetLabel = json.optString("targetLabel", ""),
                    entryTitle = json.optString("entryTitle", ""),
                    rememberAppId = json.optNullableString("rememberAppId"),
                )
                "locked" -> SystemFillReleaseResponse.Locked
                "invalidToken" -> SystemFillReleaseResponse.InvalidToken
                "expired" -> SystemFillReleaseResponse.Expired
                else -> SystemFillReleaseResponse.Unavailable
            }
        } catch (_: Throwable) {
            SystemFillReleaseResponse.Unavailable
        }
    }

    fun encodeStageAutofillUsernameJson(request: SystemAutofillStageUsernameRequest): String {
        val json = JSONObject()
        json.put("appId", request.appId)
        json.put("webDomain", request.webDomain ?: JSONObject.NULL)
        json.put("webScheme", request.webScheme ?: JSONObject.NULL)
        json.put("username", request.username)
        return json.toString()
    }

    fun encodeCaptureAutofillSaveJson(request: SystemAutofillSaveCaptureRequest): String {
        val json = JSONObject()
        json.put("appId", request.appId)
        json.put("webDomain", request.webDomain ?: JSONObject.NULL)
        json.put("webScheme", request.webScheme ?: JSONObject.NULL)
        json.put("kind", request.kind.wire)
        json.put("username", request.username)
        json.put("password", request.password)
        json.put("currentPassword", request.currentPassword ?: JSONObject.NULL)
        json.put("confirmPassword", request.confirmPassword ?: JSONObject.NULL)
        return json.toString()
    }

    fun encodeCaptureCredManSaveJson(request: SystemCredManSaveCaptureRequest): String {
        val json = JSONObject()
        json.put("appId", request.appId)
        json.put("rawVerifiedOrigin", request.rawVerifiedOrigin ?: JSONObject.NULL)
        json.put("username", request.username)
        json.put("password", request.password)
        return json.toString()
    }

    fun decodeCredentialCaptureResponse(rawJson: String): SystemCredentialCaptureResponse {
        return try {
            val json = JSONObject(rawJson)
            when (json.optString("status")) {
                "pending" -> {
                    val saveId = json.optString("saveId", "")
                    if (saveId.isEmpty()) {
                        SystemCredentialCaptureResponse.Invalid
                    } else {
                        SystemCredentialCaptureResponse.Pending(
                            saveId = saveId,
                            locked = json.optBoolean("locked", true),
                        )
                    }
                }
                "noop" -> SystemCredentialCaptureResponse.Noop
                else -> SystemCredentialCaptureResponse.Invalid
            }
        } catch (_: Throwable) {
            SystemCredentialCaptureResponse.Invalid
        }
    }

    fun decodeCredentialBeginCreateResponse(rawJson: String): SystemCredentialBeginCreateResponse {
        return try {
            val json = JSONObject(rawJson)
            when (json.optString("status")) {
                "locked" -> SystemCredentialBeginCreateResponse.Locked
                "ready" -> SystemCredentialBeginCreateResponse.Ready
                "blocked" -> SystemCredentialBeginCreateResponse.Blocked(
                    reason = json.optString("reason", "unavailable"),
                )
                else -> SystemCredentialBeginCreateResponse.Blocked("unavailable")
            }
        } catch (_: Throwable) {
            SystemCredentialBeginCreateResponse.Blocked("unavailable")
        }
    }

    fun decodeCredentialTakeCompletedResponse(rawJson: String): SystemCredentialTakeCompletedResponse {
        return try {
            val json = JSONObject(rawJson)
            when (json.optString("status")) {
                "completed" -> SystemCredentialTakeCompletedResponse.Completed(
                    updated = json.optBoolean("updated", false),
                )
                else -> SystemCredentialTakeCompletedResponse.Pending
            }
        } catch (_: Throwable) {
            SystemCredentialTakeCompletedResponse.Pending
        }
    }

    private fun JSONObject.optNullableString(key: String): String? =
        if (has(key) && !isNull(key)) getString(key) else null

    private fun JSONObject.optNullableInt(key: String): Int? =
        if (has(key) && !isNull(key)) getInt(key) else null
}
