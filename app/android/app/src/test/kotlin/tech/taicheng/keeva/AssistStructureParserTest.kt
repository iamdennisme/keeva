package tech.taicheng.keeva

import android.text.InputType
import android.view.View
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AssistStructureParserTest {
    private data class FakeAssistNode(
        override val autofillId: String? = null,
        override val autofillType: Int = View.AUTOFILL_TYPE_NONE,
        override val autofillHints: List<String> = emptyList(),
        override val htmlTag: String? = null,
        override val htmlAttributes: List<Pair<String?, String?>> = emptyList(),
        override val inputType: Int = 0,
        override val webDomain: String? = null,
        override val webScheme: String? = null,
        override val isFocused: Boolean = false,
        override val visibility: Int = View.VISIBLE,
        override val hint: String? = null,
        override val idEntry: String? = null,
        override val className: String? = null,
        override val contentDescription: String? = null,
        override val children: List<AssistNodeSource<String>> = emptyList(),
    ) : AssistNodeSource<String>

    @Test
    fun delegatesRawNodesAndMapsReturnedNodeIndicesToOsIds() {
        val nodes = listOf(
            AutofillNodeSnapshot.fromSdkFacts(
                id = "root",
                webDomain = "login.example.com",
                webScheme = "https",
            ),
            AutofillNodeSnapshot.fromSdkFacts(
                id = "user-id",
                autofillType = View.AUTOFILL_TYPE_TEXT,
                htmlTag = "input",
                htmlInputType = "email",
                htmlAutocomplete = "username",
                isFocused = false,
            ),
            AutofillNodeSnapshot.fromSdkFacts(
                id = "pass-id",
                autofillType = View.AUTOFILL_TYPE_TEXT,
                htmlTag = "input",
                htmlInputType = "password",
                htmlAutocomplete = "current-password",
                inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD,
                isFocused = true,
            ),
            AutofillNodeSnapshot.fromSdkFacts(
                id = "otp-id",
                autofillType = View.AUTOFILL_TYPE_TEXT,
                autofillHints = listOf("2faAppOTPCode"),
                inputType = InputType.TYPE_CLASS_NUMBER,
            ),
        )
        var capturedPackage: String? = null
        var capturedRawNodes: List<RawAssistNode>? = null
        val parsed = AssistStructureParser.parseNodes("com.android.chrome", nodes) { pkg, raw ->
            capturedPackage = pkg
            capturedRawNodes = raw
            SystemClassifyAssistResponse.Classified(
                appId = "com.android.chrome",
                webDomain = "login.example.com",
                webScheme = "https",
                usernameNode = 1,
                passwordNode = 2,
                otpNode = 3,
                fieldSet = SystemFillFieldSet.USERNAME_PASSWORD,
            )
        }!!

        val rawNodes = requireNotNull(capturedRawNodes)
        assertEquals("com.android.chrome", capturedPackage)
        assertEquals(4, rawNodes.size)
        assertFalse(rawNodes[0].fieldHint.focusableInput)
        assertEquals("email", rawNodes[1].fieldHint.htmlInputType)
        assertEquals("username", rawNodes[1].htmlAutocomplete)
        assertTrue(rawNodes[1].fieldHint.focusableInput)
        assertTrue(rawNodes[2].fieldHint.isPassword)
        assertTrue(rawNodes[2].isFocused)
        assertTrue(rawNodes[3].fieldHint.isNumeric)
        assertEquals(listOf("2faAppOTPCode"), rawNodes[3].fieldHint.autofillHints)

        assertEquals("com.android.chrome", parsed.appId)
        assertEquals("login.example.com", parsed.webDomain)
        assertEquals("https", parsed.webScheme)
        assertEquals("user-id", parsed.usernameId)
        assertEquals("pass-id", parsed.passwordId)
        assertEquals("otp-id", parsed.otpId)
        assertEquals(SystemFillFieldSet.USERNAME_PASSWORD, parsed.fieldSet)
    }

    @Test
    fun collectNodesEmitsAllOriginAndInputFactsWithoutOriginSeenOrSelfExclusion() {
        val tree = FakeAssistNode(
            autofillId = null,
            webDomain = "first.example.invalid",
            webScheme = "https",
            children = listOf(
                FakeAssistNode(
                    autofillId = null,
                    webDomain = "second.example.invalid",
                    webScheme = "http",
                    inputType = InputType.TYPE_CLASS_TEXT,
                ),
                FakeAssistNode(
                    autofillId = "pass-1",
                    autofillType = View.AUTOFILL_TYPE_TEXT,
                    htmlTag = "input",
                    htmlAttributes = listOf("type" to "password", "autocomplete" to "current-password"),
                    inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD,
                    isFocused = true,
                ),
                FakeAssistNode(
                    autofillId = "notes-1",
                    autofillType = View.AUTOFILL_TYPE_TEXT,
                    inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE,
                ),
            ),
        )
        val collected = mutableListOf<AutofillNodeSnapshot<String>>()
        AssistStructureParser.collectNodes(tree, collected)

        assertEquals(4, collected.size)
        assertEquals("first.example.invalid", collected[0].webDomain)
        assertFalse(collected[0].fieldHint.focusableInput)
        assertEquals("second.example.invalid", collected[1].webDomain)
        assertEquals("http", collected[1].webScheme)
        assertFalse(collected[1].fieldHint.focusableInput)

        assertTrue(collected[2].fieldHint.focusableInput)
        assertTrue(collected[2].fieldHint.isPassword)
        assertEquals("password", collected[2].fieldHint.htmlInputType)
        assertEquals("current-password", collected[2].htmlAutocomplete)

        assertTrue(collected[3].fieldHint.focusableInput)
        assertTrue(collected[3].fieldHint.isMultiline)
    }

    @Test
    fun collectNodesExtractsChromeUaHintsHtmlMetadataVisibilityAndFocusedOrigin() {
        val tree = FakeAssistNode(
            webDomain = "passport.baidu.com",
            webScheme = "https",
            children = listOf(
                FakeAssistNode(
                    autofillId = "hidden-pass",
                    autofillType = View.AUTOFILL_TYPE_TEXT,
                    htmlTag = "input",
                    htmlAttributes = listOf("type" to "password"),
                    visibility = View.GONE,
                ),
                FakeAssistNode(
                    autofillId = "user-1",
                    autofillType = View.AUTOFILL_TYPE_TEXT,
                    htmlTag = "input",
                    htmlAttributes = listOf(
                        "type" to "text",
                        "name" to "userName",
                        "id" to "TANGRAM__PSP_11__userName",
                        "placeholder" to "手机号/用户名/邮箱",
                        "ua-autofill-hints" to "SINGLE_USERNAME",
                    ),
                    hint = "账号",
                    idEntry = "login_user",
                    isFocused = true,
                ),
            ),
        )
        val collected = mutableListOf<AutofillNodeSnapshot<String>>()
        AssistStructureParser.collectNodes(tree, collected)

        assertEquals(3, collected.size)
        assertTrue(collected[1].fieldHint.isHidden)
        val userHint = collected[2].fieldHint
        assertFalse(userHint.isHidden)
        assertEquals("userName", userHint.htmlName)
        assertEquals("TANGRAM__PSP_11__userName", userHint.htmlId)
        assertEquals("手机号/用户名/邮箱", userHint.htmlLabel)
        assertEquals("SINGLE_USERNAME", userHint.uaAutofillHints)
        assertEquals("账号", userHint.viewHint)
        assertEquals("login_user", userHint.viewIdEntry)
        assertEquals("passport.baidu.com", collected[2].webDomain)
        assertEquals("https", collected[2].webScheme)
    }

    @Test
    fun extractFieldHintMapsAndroidSdkInputTypesAccurately() {
        val numericPin = AssistStructureParser.extractFieldHint(
            hasAutofillId = true,
            autofillType = View.AUTOFILL_TYPE_TEXT,
            inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD,
        )
        assertTrue(numericPin.isNumeric)
        assertTrue(numericPin.isPassword)
        assertFalse(numericPin.isEmail)
        assertFalse(numericPin.isMultiline)
        assertTrue(numericPin.focusableInput)

        val webEmail = AssistStructureParser.extractFieldHint(
            hasAutofillId = true,
            autofillType = View.AUTOFILL_TYPE_TEXT,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS,
        )
        assertTrue(webEmail.isEmail)
        assertFalse(webEmail.isPassword)
        assertTrue(webEmail.focusableInput)

        val visiblePassword = AssistStructureParser.extractFieldHint(
            hasAutofillId = true,
            autofillType = View.AUTOFILL_TYPE_TEXT,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
        )
        assertTrue(visiblePassword.isPassword)
        assertTrue(visiblePassword.focusableInput)
    }

    @Test
    fun mapsChangePasswordSaveSpecIndicesToOsIds() {
        val nodes = listOf(
            AutofillNodeSnapshot.fromSdkFacts(id = "curr", autofillType = View.AUTOFILL_TYPE_TEXT, htmlTag = "input", htmlInputType = "password"),
            AutofillNodeSnapshot.fromSdkFacts(id = "new", autofillType = View.AUTOFILL_TYPE_TEXT, htmlTag = "input", htmlInputType = "password"),
            AutofillNodeSnapshot.fromSdkFacts(id = "confirm", autofillType = View.AUTOFILL_TYPE_TEXT, htmlTag = "input", htmlInputType = "password"),
        )
        val parsed = AssistStructureParser.parseNodes("com.example.bank", nodes) { _, _ ->
            SystemClassifyAssistResponse.Classified(
                appId = "com.example.bank",
                webDomain = null,
                webScheme = null,
                usernameNode = null,
                passwordNode = 0,
                otpNode = null,
                fieldSet = SystemFillFieldSet.PASSWORD,
                kind = CredentialCaptureKind.CHANGE_PASSWORD,
                currentPasswordNode = 0,
                newPasswordNode = 1,
                confirmPasswordNode = 2,
                saveSpec = SystemAssistSaveSpec(
                    passwordNode = 1,
                    confirmPasswordNode = 2,
                    currentPasswordNode = 0,
                    usernameNode = null,
                ),
            )
        }!!
        assertEquals(CredentialCaptureKind.CHANGE_PASSWORD, parsed.kind)
        assertEquals("curr", parsed.passwordId)
        assertEquals("curr", parsed.currentPasswordId)
        assertEquals("new", parsed.newPasswordId)
        assertEquals("confirm", parsed.confirmPasswordId)
        assertEquals(
            ParsedAutofillSaveSpec(
                passwordId = "new",
                confirmPasswordId = "confirm",
                currentPasswordId = "curr",
                usernameId = null,
            ),
            parsed.saveSpec,
        )
    }

    @Test
    fun returnsNullWhenRustClassifierReturnsNoneOrInvalidOrOutOfRangeIndex() {
        val nodes = listOf(
            AutofillNodeSnapshot.fromSdkFacts(
                id = "pw",
                autofillType = View.AUTOFILL_TYPE_TEXT,
                autofillHints = listOf("password"),
            ),
        )
        assertNull(
            AssistStructureParser.parseNodes("tech.taicheng.keeva", nodes) { _, _ ->
                SystemClassifyAssistResponse.None
            },
        )
        assertNull(
            AssistStructureParser.parseNodes("com.example.app", nodes) { _, _ ->
                SystemClassifyAssistResponse.InvalidRequest
            },
        )
        assertNull(
            AssistStructureParser.parseNodes("com.example.app", nodes) { _, _ ->
                SystemClassifyAssistResponse.Classified(
                    appId = "com.example.app",
                    webDomain = null,
                    webScheme = null,
                    usernameNode = null,
                    passwordNode = 5,
                    otpNode = null,
                    fieldSet = SystemFillFieldSet.PASSWORD,
                )
            },
        )
    }

    @Test
    fun collectNodesExcludesFormContainersAndAppliesFillContextFocusedId() {
        val tree = FakeAssistNode(
            autofillId = "form-root",
            autofillType = View.AUTOFILL_TYPE_NONE,
            htmlTag = "form",
            htmlAttributes = listOf("name" to "login-form"),
            webDomain = "pypi.org",
            webScheme = "https",
            children = listOf(
                FakeAssistNode(
                    autofillId = "user-virtual",
                    autofillType = View.AUTOFILL_TYPE_TEXT,
                    htmlTag = "input",
                    htmlAttributes = listOf("type" to "text", "name" to "username"),
                    autofillHints = listOf("username"),
                    isFocused = false,
                ),
            ),
        )
        val collected = mutableListOf<AutofillNodeSnapshot<String>>()
        AssistStructureParser.collectNodes(tree, collected, focusedId = "user-virtual")

        assertEquals(2, collected.size)
        assertFalse(collected[0].fieldHint.focusableInput)
        assertTrue(collected[1].fieldHint.focusableInput)
        assertTrue(collected[1].isFocused)
        assertEquals("pypi.org", collected[1].webDomain)
        assertEquals("https", collected[1].webScheme)
    }

    @Test
    fun mergeTextValuesPreservesEarlierStepsAndPreventsEmptyOverwrite() {
        val step1 = mapOf("user-id" to "alice@example.invalid", "blank-id" to "")
        val step2 = mapOf("captcha-id" to "ok", "user-id" to "")
        val step3 = mapOf("pass-id" to "synthetic-pw", "blank-id" to "filled-later")

        val merged = AssistStructureParser.mergeTextValues(listOf(step1, step2, step3))
        assertEquals("alice@example.invalid", merged["user-id"])
        assertEquals("ok", merged["captcha-id"])
        assertEquals("synthetic-pw", merged["pass-id"])
        assertEquals("filled-later", merged["blank-id"])

        val overridden = AssistStructureParser.mergeTextValues(
            listOf(
                mapOf("user-id" to "first@example.invalid"),
                mapOf("user-id" to "second@example.invalid"),
            ),
        )
        assertEquals("second@example.invalid", overridden["user-id"])
    }

    @Test
    fun extractFieldHintRecognizesEditTextClassNamesForCompatNodes() {
        for (cls in listOf(
            "android.widget.EditText",
            "android.widget.AutoCompleteTextView",
            "android.widget.MultiAutoCompleteTextView",
            "androidx.appcompat.widget.AppCompatEditText",
            "com.example.CustomEditText",
        )) {
            val hint = AssistStructureParser.extractFieldHint(
                hasAutofillId = true,
                autofillType = View.AUTOFILL_TYPE_NONE,
                inputType = 0,
                htmlTag = null,
                className = cls,
            )
            assertTrue("Expected focusableInput=true for $cls", hint.focusableInput)
        }
        for (cls in listOf("android.widget.TextView", "com.example.EditTextLayout")) {
            val hint = AssistStructureParser.extractFieldHint(
                hasAutofillId = true,
                autofillType = View.AUTOFILL_TYPE_NONE,
                inputType = 0,
                htmlTag = null,
                className = cls,
            )
            assertFalse("Expected focusableInput=false for $cls", hint.focusableInput)
        }
    }

    @Test
    fun extractFieldHintCombinesAndDeduplicatesViewHintAndContentDescription() {
        val descOnly = AssistStructureParser.extractFieldHint(
            hasAutofillId = true,
            autofillType = View.AUTOFILL_TYPE_TEXT,
            viewHint = null,
            contentDescription = "Email address",
        )
        assertEquals("Email address", descOnly.viewHint)

        val duplicate = AssistStructureParser.extractFieldHint(
            hasAutofillId = true,
            autofillType = View.AUTOFILL_TYPE_TEXT,
            viewHint = "Password",
            contentDescription = "Password",
        )
        assertEquals("Password", duplicate.viewHint)

        val distinct = AssistStructureParser.extractFieldHint(
            hasAutofillId = true,
            autofillType = View.AUTOFILL_TYPE_TEXT,
            viewHint = "账号",
            contentDescription = "Email address",
        )
        assertEquals("账号 Email address", distinct.viewHint)
    }

    @Test
    fun extractFieldHintRecognizesCompatVariationsWithoutTextClass() {
        val passwordVar = AssistStructureParser.extractFieldHint(
            hasAutofillId = true,
            autofillType = View.AUTOFILL_TYPE_TEXT,
            inputType = InputType.TYPE_TEXT_VARIATION_PASSWORD,
        )
        assertTrue(passwordVar.isPassword)

        val webPasswordVar = AssistStructureParser.extractFieldHint(
            hasAutofillId = true,
            autofillType = View.AUTOFILL_TYPE_TEXT,
            inputType = InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD,
        )
        assertTrue(webPasswordVar.isPassword)

        val emailVar = AssistStructureParser.extractFieldHint(
            hasAutofillId = true,
            autofillType = View.AUTOFILL_TYPE_TEXT,
            inputType = InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
        )
        assertTrue(emailVar.isEmail)

        val webEmailVar = AssistStructureParser.extractFieldHint(
            hasAutofillId = true,
            autofillType = View.AUTOFILL_TYPE_TEXT,
            inputType = InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS,
        )
        assertTrue(webEmailVar.isEmail)

        val visiblePasswordNoClass = AssistStructureParser.extractFieldHint(
            hasAutofillId = true,
            autofillType = View.AUTOFILL_TYPE_TEXT,
            inputType = InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
        )
        assertFalse(visiblePasswordNoClass.isPassword)
    }
}
