package tech.taicheng.keeva

import android.app.assist.AssistStructure
import android.text.InputType
import android.view.View
import android.view.autofill.AutofillId

internal data class AutofillNodeSnapshot<ID : Any>(
    val id: ID?,
    val fieldHint: SystemFieldHint = SystemFieldHint(),
    val htmlTag: String? = null,
    val htmlAutocomplete: String? = null,
    val webDomain: String? = null,
    val webScheme: String? = null,
    val isFocused: Boolean = false,
) {
    fun toRawNode(): RawAssistNode = RawAssistNode(
        fieldHint = fieldHint,
        htmlTag = htmlTag,
        htmlAutocomplete = htmlAutocomplete,
        webDomain = webDomain,
        webScheme = webScheme,
        isFocused = isFocused,
    )

    companion object {
        fun <ID : Any> fromSdkFacts(
            id: ID?,
            autofillType: Int = View.AUTOFILL_TYPE_NONE,
            autofillHints: List<String> = emptyList(),
            htmlTag: String? = null,
            htmlInputType: String? = null,
            htmlAutocomplete: String? = null,
            htmlName: String? = null,
            htmlId: String? = null,
            htmlLabel: String? = null,
            uaAutofillHints: String? = null,
            viewHint: String? = null,
            viewIdEntry: String? = null,
            className: String? = null,
            contentDescription: String? = null,
            visibility: Int = View.VISIBLE,
            webDomain: String? = null,
            webScheme: String? = null,
            inputType: Int = 0,
            isFocused: Boolean = false,
        ): AutofillNodeSnapshot<ID> = AutofillNodeSnapshot(
            id = id,
            fieldHint = AssistStructureParser.extractFieldHint(
                hasAutofillId = id != null,
                autofillType = autofillType,
                autofillHints = autofillHints,
                htmlTag = htmlTag,
                htmlInputType = htmlInputType,
                htmlName = htmlName,
                htmlId = htmlId,
                htmlLabel = htmlLabel,
                uaAutofillHints = uaAutofillHints,
                viewHint = viewHint,
                viewIdEntry = viewIdEntry,
                className = className,
                contentDescription = contentDescription,
                visibility = visibility,
                inputType = inputType,
            ),
            htmlTag = htmlTag,
            htmlAutocomplete = htmlAutocomplete,
            webDomain = webDomain,
            webScheme = webScheme,
            isFocused = isFocused,
        )
    }
}

internal data class ParsedAutofillSaveSpec<ID : Any>(
    val passwordId: ID,
    val confirmPasswordId: ID? = null,
    val currentPasswordId: ID? = null,
    val usernameId: ID? = null,
)

internal data class ParsedAutofillForm<ID : Any>(
    val appId: String,
    val webDomain: String?,
    val webScheme: String?,
    val usernameId: ID?,
    val passwordId: ID?,
    val otpId: ID?,
    val fieldSet: SystemFillFieldSet,
    val kind: CredentialCaptureKind = CredentialCaptureKind.LOGIN,
    val currentPasswordId: ID? = null,
    val newPasswordId: ID? = null,
    val confirmPasswordId: ID? = null,
    val saveSpec: ParsedAutofillSaveSpec<ID>? = null,
)

internal interface AssistNodeSource<ID : Any> {
    val autofillId: ID?
    val autofillType: Int
    val autofillHints: List<String>
    val htmlTag: String?
    val htmlAttributes: List<Pair<String?, String?>>
    val inputType: Int
    val webDomain: String?
    val webScheme: String?
    val isFocused: Boolean
    val visibility: Int get() = View.VISIBLE
    val hint: String? get() = null
    val idEntry: String? get() = null
    val className: String? get() = null
    val contentDescription: String? get() = null
    val children: List<AssistNodeSource<ID>>
}

private class ViewNodeAdapter(
    private val node: AssistStructure.ViewNode,
) : AssistNodeSource<AutofillId> {
    override val autofillId: AutofillId? get() = node.autofillId
    override val autofillType: Int get() = node.autofillType
    override val autofillHints: List<String>
        get() = node.autofillHints?.filterNotNull().orEmpty()
    override val htmlTag: String? get() = node.htmlInfo?.tag
    override val htmlAttributes: List<Pair<String?, String?>>
        get() = node.htmlInfo?.attributes?.map { it.first to it.second }.orEmpty()
    override val inputType: Int get() = node.inputType
    override val webDomain: String? get() = node.webDomain
    override val webScheme: String? get() = node.webScheme
    override val isFocused: Boolean get() = node.isFocused
    override val visibility: Int get() = node.visibility
    override val hint: String? get() = node.hint
    override val idEntry: String? get() = node.idEntry
    override val className: String? get() = node.className
    override val contentDescription: String? get() = node.contentDescription?.toString()
    override val children: List<AssistNodeSource<AutofillId>>
        get() = buildList(node.childCount) {
            for (i in 0 until node.childCount) {
                node.getChildAt(i)?.let { add(ViewNodeAdapter(it)) }
            }
        }
}

internal object AssistStructureParser {
    fun parse(
        structure: AssistStructure,
        focusedId: AutofillId? = null,
        classifier: (String, List<RawAssistNode>) -> SystemClassifyAssistResponse =
            SystemAutofillNative::classifyAssist,
    ): ParsedAutofillForm<AutofillId>? {
        val packageName = structure.activityComponent?.packageName ?: return null
        val nodes = buildList {
            for (i in 0 until structure.windowNodeCount) {
                val window = structure.getWindowNodeAt(i)
                val root = window.rootViewNode ?: continue
                collectNodes(ViewNodeAdapter(root), this, focusedId = focusedId)
            }
        }
        return parseNodes(packageName, nodes, classifier)
    }

    private fun isEditTextClassName(className: String?): Boolean {
        val trimmed = className?.trim()?.takeIf { it.isNotEmpty() } ?: return false
        return trimmed == "android.widget.EditText" ||
            trimmed == "android.widget.AutoCompleteTextView" ||
            trimmed == "android.widget.MultiAutoCompleteTextView" ||
            trimmed.endsWith(".EditText") ||
            trimmed.endsWith("EditText")
    }

    internal fun extractFieldHint(
        hasAutofillId: Boolean,
        autofillType: Int = View.AUTOFILL_TYPE_NONE,
        autofillHints: List<String> = emptyList(),
        htmlTag: String? = null,
        htmlInputType: String? = null,
        htmlName: String? = null,
        htmlId: String? = null,
        htmlLabel: String? = null,
        uaAutofillHints: String? = null,
        viewHint: String? = null,
        viewIdEntry: String? = null,
        className: String? = null,
        contentDescription: String? = null,
        visibility: Int = View.VISIBLE,
        inputType: Int = 0,
    ): SystemFieldHint {
        val inputClass = inputType and InputType.TYPE_MASK_CLASS
        val variation = inputType and InputType.TYPE_MASK_VARIATION
        val isTextClass = inputClass == InputType.TYPE_CLASS_TEXT
        val isNumberClass = inputClass == InputType.TYPE_CLASS_NUMBER
        val isUnspecifiedClass = inputClass == 0
        val isEditTextClass = isEditTextClassName(className)
        val isPassword = ((isTextClass || isUnspecifiedClass) && (
            variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD
            )) ||
            (isTextClass && variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD) ||
            (isNumberClass && variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD)
        val isEmail = (isTextClass || isUnspecifiedClass) && (
            variation == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS ||
                variation == InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS
            )
        val isNumeric = isNumberClass
        val isMultiline = isTextClass && (inputType and InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0
        val isHidden = visibility != View.VISIBLE
        val isHtmlInputTag = htmlTag != null && (
            htmlTag.equals("input", ignoreCase = true) ||
                htmlTag.equals("textarea", ignoreCase = true) ||
                htmlTag.equals("select", ignoreCase = true)
            )
        val focusableInput = hasAutofillId && (
            autofillType != View.AUTOFILL_TYPE_NONE ||
                autofillHints.isNotEmpty() ||
                isHtmlInputTag ||
                inputType != 0 ||
                isEditTextClass
            )
        val combinedViewHint = listOfNotNull(
            viewHint?.trim()?.takeIf { it.isNotEmpty() },
            contentDescription?.trim()?.takeIf { it.isNotEmpty() },
        ).distinct().joinToString(" ").takeIf { it.isNotEmpty() }
        return SystemFieldHint(
            isPassword = isPassword,
            isEmail = isEmail,
            isNumeric = isNumeric,
            isMultiline = isMultiline,
            isHidden = isHidden,
            focusableInput = focusableInput,
            autofillHints = autofillHints,
            htmlInputType = htmlInputType,
            viewHint = combinedViewHint,
            viewIdEntry = viewIdEntry?.takeIf { it.isNotBlank() },
            htmlName = htmlName?.takeIf { it.isNotBlank() },
            htmlId = htmlId?.takeIf { it.isNotBlank() },
            htmlLabel = htmlLabel?.takeIf { it.isNotBlank() },
            uaAutofillHints = uaAutofillHints?.takeIf { it.isNotBlank() },
        )
    }

    /** Extracts raw Android SDK node facts in traversal order without origin dedup or business rules. */
    internal fun <ID : Any> collectNodes(
        node: AssistNodeSource<ID>,
        out: MutableList<AutofillNodeSnapshot<ID>>,
        inheritedDomain: String? = null,
        inheritedScheme: String? = null,
        focusedId: ID? = null,
    ) {
        var htmlInputType: String? = null
        var htmlAutocomplete: String? = null
        var htmlName: String? = null
        var htmlId: String? = null
        var uaAutofillHints: String? = null
        val labelParts = mutableListOf<String>()
        for ((key, value) in node.htmlAttributes) {
            val trimmed = value?.trim()?.takeIf { it.isNotEmpty() } ?: continue
            when (key?.lowercase()) {
                "type" -> htmlInputType = trimmed
                "autocomplete" -> htmlAutocomplete = trimmed
                "name" -> htmlName = trimmed
                "id" -> htmlId = trimmed
                "ua-autofill-hints" -> uaAutofillHints = trimmed
                "label", "placeholder", "aria-label" -> labelParts += trimmed
            }
        }
        val htmlLabel = labelParts.takeIf { it.isNotEmpty() }?.joinToString(" ")
        val fieldHint = extractFieldHint(
            hasAutofillId = node.autofillId != null,
            autofillType = node.autofillType,
            autofillHints = node.autofillHints,
            htmlTag = node.htmlTag,
            htmlInputType = htmlInputType,
            htmlName = htmlName,
            htmlId = htmlId,
            htmlLabel = htmlLabel,
            uaAutofillHints = uaAutofillHints,
            viewHint = node.hint,
            viewIdEntry = node.idEntry,
            className = node.className,
            contentDescription = node.contentDescription,
            visibility = node.visibility,
            inputType = node.inputType,
        )
        val ownDomain = node.webDomain?.takeIf { it.isNotBlank() }
        val ownScheme = node.webScheme?.takeIf { it.isNotBlank() }
        val nextDomain = ownDomain ?: inheritedDomain
        val nextScheme = ownScheme ?: inheritedScheme
        val isFocused = node.isFocused || (focusedId != null && node.autofillId == focusedId)
        val hasOriginFact = node.webDomain != null || node.webScheme != null
        if (fieldHint.focusableInput || hasOriginFact) {
            out += AutofillNodeSnapshot(
                id = node.autofillId,
                fieldHint = fieldHint,
                htmlTag = node.htmlTag,
                htmlAutocomplete = htmlAutocomplete,
                webDomain = node.webDomain ?: if (isFocused) nextDomain else null,
                webScheme = node.webScheme ?: if (isFocused) nextScheme else null,
                isFocused = isFocused,
            )
        }
        for (child in node.children) {
            collectNodes(child, out, nextDomain, nextScheme, focusedId)
        }
    }

    internal fun <ID : Any> parseNodes(
        packageName: String,
        nodes: List<AutofillNodeSnapshot<ID>>,
        classifier: (String, List<RawAssistNode>) -> SystemClassifyAssistResponse =
            SystemAutofillNative::classifyAssist,
    ): ParsedAutofillForm<ID>? {
        if (packageName.isBlank()) return null
        val rawNodes = nodes.map(AutofillNodeSnapshot<ID>::toRawNode)
        val classified = classifier(packageName, rawNodes) as? SystemClassifyAssistResponse.Classified
            ?: return null

        fun resolveId(index: Int?): ID? {
            if (index == null || index !in nodes.indices) return null
            return nodes[index].id
        }

        val usernameId = if (classified.usernameNode != null) {
            resolveId(classified.usernameNode) ?: return null
        } else {
            null
        }
        val passwordId = if (classified.passwordNode != null) {
            resolveId(classified.passwordNode) ?: return null
        } else {
            null
        }
        val otpId = if (classified.otpNode != null) {
            resolveId(classified.otpNode) ?: return null
        } else {
            null
        }

        val currentPasswordId = resolveId(classified.currentPasswordNode)
        val newPasswordId = resolveId(classified.newPasswordNode)
        val confirmPasswordId = resolveId(classified.confirmPasswordNode)
        val saveSpec = classified.saveSpec?.let { spec ->
            resolveId(spec.passwordNode)?.let { pwId ->
                ParsedAutofillSaveSpec(
                    passwordId = pwId,
                    confirmPasswordId = resolveId(spec.confirmPasswordNode),
                    currentPasswordId = resolveId(spec.currentPasswordNode),
                    usernameId = resolveId(spec.usernameNode),
                )
            }
        }

        return ParsedAutofillForm(
            appId = classified.appId,
            webDomain = classified.webDomain,
            webScheme = classified.webScheme,
            usernameId = usernameId,
            passwordId = passwordId,
            otpId = otpId,
            fieldSet = classified.fieldSet,
            kind = classified.kind,
            currentPasswordId = currentPasswordId,
            newPasswordId = newPasswordId,
            confirmPasswordId = confirmPasswordId,
            saveSpec = saveSpec,
        )
    }

    /** Extracts the first non-blank web origin pair reported by any node in the structure. */
    fun extractOrigin(structure: AssistStructure): Pair<String?, String?> {
        var firstDomain: String? = null
        var firstScheme: String? = null
        fun visit(node: AssistStructure.ViewNode) {
            if (firstDomain == null) {
                firstDomain = node.webDomain?.trim()?.takeIf { it.isNotEmpty() }
            }
            if (firstScheme == null) {
                firstScheme = node.webScheme?.trim()?.takeIf { it.isNotEmpty() }
            }
            if (firstDomain != null && firstScheme != null) return
            for (i in 0 until node.childCount) {
                node.getChildAt(i)?.let(::visit)
                if (firstDomain != null && firstScheme != null) return
            }
        }
        for (i in 0 until structure.windowNodeCount) {
            structure.getWindowNodeAt(i).rootViewNode?.let(::visit)
            if (firstDomain != null && firstScheme != null) break
        }
        return firstDomain to firstScheme
    }

    /** Merges submitted text value maps from oldest to newest without letting empty values clobber earlier text. */
    internal fun <ID : Any> mergeTextValues(maps: List<Map<ID, String>>): Map<ID, String> {
        val merged = LinkedHashMap<ID, String>()
        for (map in maps) {
            for ((id, text) in map) {
                if (text.isNotEmpty() || !merged.containsKey(id)) {
                    merged[id] = text
                }
            }
        }
        return merged
    }

    /** Extracts submitted text values across multiple `AssistStructure` contexts without logging secrets. */
    fun collectTextValues(structures: List<AssistStructure>): Map<AutofillId, String> =
        mergeTextValues(structures.map(::collectTextValues))

    /** Extracts submitted text values keyed by `AutofillId` without logging secrets. */
    fun collectTextValues(structure: AssistStructure): Map<AutofillId, String> {
        val values = LinkedHashMap<AutofillId, String>()
        fun visit(node: AssistStructure.ViewNode) {
            val id = node.autofillId
            if (id != null) {
                val fromValue = node.autofillValue
                    ?.takeIf { it.isText }
                    ?.textValue
                    ?.toString()
                val text = if (!fromValue.isNullOrEmpty()) {
                    fromValue
                } else if (
                    node.autofillType == View.AUTOFILL_TYPE_TEXT ||
                    node.htmlInfo?.tag?.equals("input", ignoreCase = true) == true
                ) {
                    node.text?.toString() ?: fromValue
                } else {
                    fromValue
                }
                if (text != null && (text.isNotEmpty() || values[id].isNullOrEmpty())) {
                    values[id] = text
                }
            }
            for (i in 0 until node.childCount) {
                node.getChildAt(i)?.let(::visit)
            }
        }
        for (i in 0 until structure.windowNodeCount) {
            structure.getWindowNodeAt(i).rootViewNode?.let(::visit)
        }
        return values
    }
}
