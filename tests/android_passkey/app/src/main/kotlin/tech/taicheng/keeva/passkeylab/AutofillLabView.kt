package tech.taicheng.keeva.passkeylab

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.CancellationSignal
import android.provider.Settings
import android.text.InputType
import android.text.method.HideReturnsTransformationMethod
import android.text.method.PasswordTransformationMethod
import android.util.Log
import android.view.View
import android.view.autofill.AutofillManager
import android.widget.Button
import android.widget.EditText
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.credentials.CreateCredentialResponse
import androidx.credentials.CreatePasswordRequest
import androidx.credentials.CreatePasswordResponse
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetCredentialResponse
import androidx.credentials.GetPasswordOption
import androidx.credentials.GetPublicKeyCredentialOption
import androidx.credentials.PasswordCredential
import androidx.credentials.PublicKeyCredential
import androidx.credentials.exceptions.CreateCredentialException
import androidx.credentials.exceptions.GetCredentialException
import java.nio.ByteBuffer
import java.util.concurrent.Executor
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

internal object TotpVerifier {
    const val DEFAULT_SECRET = "JBSWY3DPEHPK3PXP"

    fun compute(secretBase32: String, stepOffset: Long = 0, nowMs: Long = System.currentTimeMillis()): String? {
        val key = decodeBase32(secretBase32) ?: return null
        if (key.isEmpty()) return null
        val counter = (nowMs / 30_000L) + stepOffset
        val msg = ByteBuffer.allocate(8).putLong(counter).array()
        val mac = Mac.getInstance("HmacSHA1")
        mac.init(SecretKeySpec(key, "HmacSHA1"))
        val hash = mac.doFinal(msg)
        val offset = hash[hash.size - 1].toInt() and 0x0F
        val binary = ((hash[offset].toInt() and 0x7F) shl 24) or
            ((hash[offset + 1].toInt() and 0xFF) shl 16) or
            ((hash[offset + 2].toInt() and 0xFF) shl 8) or
            (hash[offset + 3].toInt() and 0xFF)
        val otp = binary % 1_000_000
        return otp.toString().padStart(6, '0')
    }

    fun verify(secretBase32: String, candidate: String, nowMs: Long = System.currentTimeMillis()): Pair<Boolean, String> {
        val cleaned = candidate.filter { it.isDigit() }
        val current = compute(secretBase32, 0, nowMs) ?: return false to "invalid secret"
        if (cleaned.length != 6) return false to "expected 6 digits (live: $current)"
        val matched = listOf(-1L, 0L, 1L).any { offset ->
            compute(secretBase32, offset, nowMs) == cleaned
        }
        return matched to current
    }

    private fun decodeBase32(raw: String): ByteArray? {
        val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
        val cleaned = raw.trim().uppercase().replace("=", "").replace(" ", "")
        if (cleaned.isEmpty()) return null
        var buffer = 0
        var bitsLeft = 0
        val out = ArrayList<Byte>((cleaned.length * 5) / 8)
        for (ch in cleaned) {
            val value = alphabet.indexOf(ch)
            if (value < 0) return null
            buffer = (buffer shl 5) or value
            bitsLeft += 5
            if (bitsLeft >= 8) {
                out.add(((buffer shr (bitsLeft - 8)) and 0xFF).toByte())
                bitsLeft -= 8
            }
        }
        return out.toByteArray()
    }
}

internal data class AutofillLabHandle(
    val root: LinearLayout,
    val selectSection: (String) -> Boolean,
)

internal object AutofillLabSection {
    private const val TAG = "PasskeyLab"
    private val OTP_HINTS = listOf("2faAppOTPCode", "smsOTPCode", "one-time-code")

    fun build(
        activity: Activity,
        store: CredentialStore,
        executor: Executor,
        onStatus: (String) -> Unit,
    ): AutofillLabHandle {
        val root = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
        }
        val afm = activity.getSystemService(AutofillManager::class.java)

        // Info & Autofill Service status card
        val infoCard = card(activity)
        val statusText = TextView(activity).apply {
            textSize = 12f
            setTextColor(Color.DKGRAY)
        }
        fun refreshStatus() {
            val enabled = afm?.isEnabled ?: false
            val hasService = afm?.hasEnabledAutofillServices() ?: false
            statusText.text =
                "Package: ${activity.packageName}\n" +
                    "Tip: URL androidapp://${activity.packageName} or pick any Keeva entry\n" +
                    "Autofill enabled=$enabled, hasService=$hasService"
        }
        refreshStatus()
        infoCard.addView(sectionTitle(activity, "Autofill Environment"))
        infoCard.addView(statusText)
        val envButtons = row(activity)
        envButtons.addView(button(activity, "Refresh Status") {
            refreshStatus()
            onStatus(statusText.text.toString())
        })
        envButtons.addView(button(activity, "Autofill Settings") {
            openAutofillSettings(activity, onStatus)
        })
        infoCard.addView(envButtons)
        root.addView(infoCard)

        // Section 1: Standard Login (Username + Password)
        val loginCard = card(activity)
        loginCard.addView(sectionTitle(activity, "1. Standard Login (Username + Password)"))
        val loginUser = field(
            activity,
            hint = "Username / Email",
            autofillHint = View.AUTOFILL_HINT_USERNAME,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
        )
        val loginPass = field(
            activity,
            hint = "Password",
            autofillHint = View.AUTOFILL_HINT_PASSWORD,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD,
        )
        val loginResult = resultLabel(activity)
        var loginPassVisible = false
        loginCard.addView(loginUser)
        loginCard.addView(loginPass)
        val loginBtns = row(activity)
        loginBtns.addView(button(activity, "Autofill") {
            afm?.requestAutofill(loginUser)
            onStatus("Requested autofill on standard login username field.")
        })
        loginBtns.addView(button(activity, "Submit (Save)") {
            val u = loginUser.text?.toString().orEmpty()
            val p = loginPass.text?.toString().orEmpty()
            afm?.commit()
            val msg = "[COMMIT] AUTOFILL_LOGIN_SUBMIT user=$u passLen=${p.length}"
            Log.i(TAG, msg)
            loginResult.text = msg
            onStatus(msg)
        })
        loginBtns.addView(button(activity, "Verify") {
            val u = loginUser.text?.toString().orEmpty()
            val p = loginPass.text?.toString().orEmpty()
            val ok = u.isNotBlank() && p.isNotBlank()
            val msg = if (ok) {
                "[PASS] AUTOFILL_LOGIN_OK user=$u passLen=${p.length}"
            } else {
                "[FAIL] Missing username (len=${u.length}) or password (len=${p.length})"
            }
            Log.i(TAG, msg)
            loginResult.text = msg
            onStatus(msg)
        })
        val loginBtns2 = row(activity)
        loginBtns2.addView(button(activity, "Show/Hide") {
            loginPassVisible = !loginPassVisible
            loginPass.transformationMethod = if (loginPassVisible) {
                HideReturnsTransformationMethod.getInstance()
            } else {
                PasswordTransformationMethod.getInstance()
            }
            loginPass.setSelection(loginPass.text?.length ?: 0)
        })
        loginBtns2.addView(button(activity, "Clear") {
            loginUser.text?.clear()
            loginPass.text?.clear()
            loginResult.text = ""
        })
        loginCard.addView(loginBtns)
        loginCard.addView(loginBtns2)
        loginCard.addView(loginResult)

        // Section 2: Standalone OTP / 2FA (TOTP verification)
        val otpCard = card(activity)
        otpCard.addView(sectionTitle(activity, "2. Standalone OTP / 2FA (TOTP Verify)"))
        var otpHintIndex = 0
        val otpHintLabel = TextView(activity).apply {
            textSize = 12f
            setTextColor(Color.DKGRAY)
            text = "Current autofillHint: ${OTP_HINTS[otpHintIndex]}"
        }
        val otpField = field(
            activity,
            hint = "6-digit OTP code",
            autofillHint = OTP_HINTS[otpHintIndex],
            inputType = InputType.TYPE_CLASS_NUMBER,
        )
        val secretField = EditText(activity).apply {
            hint = "Base32 TOTP Secret"
            setText(TotpVerifier.DEFAULT_SECRET)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
            textSize = 13f
        }
        val otpResult = resultLabel(activity)
        otpCard.addView(otpHintLabel)
        otpCard.addView(otpField)
        otpCard.addView(secretField)
        val otpBtns = row(activity)
        otpBtns.addView(button(activity, "Switch Hint") {
            otpHintIndex = (otpHintIndex + 1) % OTP_HINTS.size
            val nextHint = OTP_HINTS[otpHintIndex]
            otpField.setAutofillHints(nextHint)
            otpHintLabel.text = "Current autofillHint: $nextHint"
            onStatus("OTP autofillHint switched to $nextHint")
        })
        otpBtns.addView(button(activity, "Autofill") {
            afm?.requestAutofill(otpField)
            onStatus("Requested autofill on standalone OTP field (${OTP_HINTS[otpHintIndex]}).")
        })
        otpBtns.addView(button(activity, "Verify TOTP") {
            val code = otpField.text?.toString().orEmpty()
            val secret = secretField.text?.toString().orEmpty()
            val (ok, detail) = TotpVerifier.verify(secret, code)
            val msg = if (ok) {
                "[PASS] TOTP_VERIFY_OK code=$code live=$detail"
            } else {
                "[FAIL] TOTP_VERIFY_FAIL code=$code ($detail)"
            }
            Log.i(TAG, msg)
            otpResult.text = msg
            onStatus(msg)
        })
        otpBtns.addView(button(activity, "Clear") {
            otpField.text?.clear()
            otpResult.text = ""
        })
        otpCard.addView(otpBtns)
        otpCard.addView(otpResult)

        // Section 3: Combined Login + OTP (3-field autofill)
        val comboCard = card(activity)
        comboCard.addView(sectionTitle(activity, "3. Combined Login + OTP (3 Fields)"))
        val comboUser = field(
            activity,
            hint = "Username / Email",
            autofillHint = View.AUTOFILL_HINT_USERNAME,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
        )
        val comboPass = field(
            activity,
            hint = "Password",
            autofillHint = View.AUTOFILL_HINT_PASSWORD,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD,
        )
        val comboOtp = field(
            activity,
            hint = "2FA / OTP Code",
            autofillHint = "2faAppOTPCode",
            inputType = InputType.TYPE_CLASS_NUMBER,
        )
        val comboResult = resultLabel(activity)
        comboCard.addView(comboUser)
        comboCard.addView(comboPass)
        comboCard.addView(comboOtp)
        val comboBtns = row(activity)
        comboBtns.addView(button(activity, "Autofill") {
            afm?.requestAutofill(comboUser)
            onStatus("Requested autofill on combined 3-field form.")
        })
        comboBtns.addView(button(activity, "Verify All 3") {
            val u = comboUser.text?.toString().orEmpty()
            val p = comboPass.text?.toString().orEmpty()
            val o = comboOtp.text?.toString().orEmpty()
            val (otpOk, otpDetail) = TotpVerifier.verify(TotpVerifier.DEFAULT_SECRET, o)
            val allOk = u.isNotBlank() && p.isNotBlank() && otpOk
            val msg = if (allOk) {
                "[PASS] AUTOFILL_COMBO_OK user=$u passLen=${p.length} otp=$o live=$otpDetail"
            } else {
                "[FAIL] userLen=${u.length} passLen=${p.length} otp=$o otpOk=$otpOk ($otpDetail)"
            }
            Log.i(TAG, msg)
            comboResult.text = msg
            onStatus(msg)
        })
        comboBtns.addView(button(activity, "Clear") {
            comboUser.text?.clear()
            comboPass.text?.clear()
            comboOtp.text?.clear()
            comboResult.text = ""
        })
        comboCard.addView(comboBtns)
        comboCard.addView(comboResult)

        // Section 4: Credential Manager Password (& Password + Passkey)
        val cmCard = card(activity)
        cmCard.addView(sectionTitle(activity, "4. Credential Manager (Password / Passkey)"))
        val cmResult = resultLabel(activity)
        val cmBtns = row(activity)
        cmBtns.addView(button(activity, "Get Password (CredMan)") {
            runCredManGet(activity, executor, includePasskey = false, store = store) { msg ->
                cmResult.text = msg
                onStatus(msg)
            }
        })
        cmBtns.addView(button(activity, "Get Password + Passkey") {
            runCredManGet(activity, executor, includePasskey = true, store = store) { msg ->
                cmResult.text = msg
                onStatus(msg)
            }
        })
        cmCard.addView(cmBtns)
        cmCard.addView(cmResult)

        // Section 5: Autofill Signup (New Account)
        val signupCard = card(activity)
        signupCard.addView(sectionTitle(activity, "5. Autofill Signup (New Account)"))
        val signupUser = field(
            activity,
            hint = "Username / Email",
            autofillHint = View.AUTOFILL_HINT_USERNAME,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
        )
        val signupNewPw = field(
            activity,
            hint = "New password",
            autofillHint = "newPassword",
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD,
        )
        val signupConfirmPw = field(
            activity,
            hint = "Confirm new password",
            autofillHint = "newPassword",
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD,
        )
        val signupResult = resultLabel(activity)
        signupCard.addView(signupUser)
        signupCard.addView(signupNewPw)
        signupCard.addView(signupConfirmPw)
        val signupBtns = row(activity)
        signupBtns.addView(button(activity, "Submit (Save)") {
            val u = signupUser.text?.toString().orEmpty()
            val np = signupNewPw.text?.toString().orEmpty()
            val cp = signupConfirmPw.text?.toString().orEmpty()
            afm?.commit()
            val msg = "[COMMIT] AUTOFILL_SIGNUP_SUBMIT user=$u newLen=${np.length} confirmMatch=${np == cp}"
            Log.i(TAG, msg)
            signupResult.text = msg
            onStatus(msg)
        })
        signupBtns.addView(button(activity, "Clear") {
            signupUser.text?.clear()
            signupNewPw.text?.clear()
            signupConfirmPw.text?.clear()
            signupResult.text = ""
        })
        signupCard.addView(signupBtns)
        signupCard.addView(signupResult)

        // Section 6: Autofill Change Password
        val changeCard = card(activity)
        changeCard.addView(sectionTitle(activity, "6. Autofill Change Password"))
        val changeUser = field(
            activity,
            hint = "Username (optional)",
            autofillHint = View.AUTOFILL_HINT_USERNAME,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
        )
        val changeCurrentPw = field(
            activity,
            hint = "Current password",
            autofillHint = View.AUTOFILL_HINT_PASSWORD,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD,
        )
        val changeNewPw = field(
            activity,
            hint = "New password",
            autofillHint = "newPassword",
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD,
        )
        val changeConfirmPw = field(
            activity,
            hint = "Confirm new password",
            autofillHint = "newPassword",
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD,
        )
        val changeResult = resultLabel(activity)
        changeCard.addView(changeUser)
        changeCard.addView(changeCurrentPw)
        changeCard.addView(changeNewPw)
        changeCard.addView(changeConfirmPw)
        val changeBtns = row(activity)
        changeBtns.addView(button(activity, "Submit (Save)") {
            val u = changeUser.text?.toString().orEmpty()
            val cur = changeCurrentPw.text?.toString().orEmpty()
            val np = changeNewPw.text?.toString().orEmpty()
            val cp = changeConfirmPw.text?.toString().orEmpty()
            afm?.commit()
            val msg = "[COMMIT] AUTOFILL_CHANGE_PW_SUBMIT user=$u curLen=${cur.length} newLen=${np.length} confirmMatch=${np == cp}"
            Log.i(TAG, msg)
            changeResult.text = msg
            onStatus(msg)
        })
        changeBtns.addView(button(activity, "Clear") {
            changeUser.text?.clear()
            changeCurrentPw.text?.clear()
            changeNewPw.text?.clear()
            changeConfirmPw.text?.clear()
            changeResult.text = ""
        })
        changeCard.addView(changeBtns)
        changeCard.addView(changeResult)

        // Section 7: CredMan Create Password
        val credSaveCard = card(activity)
        credSaveCard.addView(sectionTitle(activity, "7. CredMan Create Password"))
        val credUser = field(
            activity,
            hint = "Username",
            autofillHint = View.AUTOFILL_HINT_USERNAME,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
        ).apply {
            setText("synthetic-lab@example.invalid")
        }
        val credPass = field(
            activity,
            hint = "Password",
            autofillHint = View.AUTOFILL_HINT_PASSWORD,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD,
        )
        val credSaveResult = resultLabel(activity)
        credSaveCard.addView(credUser)
        credSaveCard.addView(credPass)
        val credSaveBtns = row(activity)
        credSaveBtns.addView(button(activity, "Save Password (CredMan)") {
            val user = credUser.text?.toString()?.trim().orEmpty()
            val pass = credPass.text?.toString().orEmpty()
            if (user.isEmpty() || pass.isEmpty()) {
                val msg = "[FAIL] Enter synthetic username and password first."
                credSaveResult.text = msg
                onStatus(msg)
                return@button
            }
            val cm = CredentialManager.create(activity)
            cm.createCredentialAsync(
                context = activity,
                request = CreatePasswordRequest(id = user, password = pass),
                cancellationSignal = CancellationSignal(),
                executor = executor,
                callback = object : CredentialManagerCallback<CreateCredentialResponse, CreateCredentialException> {
                    override fun onResult(result: CreateCredentialResponse) {
                        val ok = result is CreatePasswordResponse
                        val msg = "[PASS] CREDMAN_CREATE_PASSWORD_OK ok=$ok user=$user passLen=${pass.length} class=${result.javaClass.simpleName}"
                        Log.i(TAG, msg)
                        activity.runOnUiThread {
                            credSaveResult.text = msg
                            onStatus(msg)
                        }
                    }

                    override fun onError(e: CreateCredentialException) {
                        val msg = "[ERROR] CREDMAN_CREATE_PASSWORD class=${e.javaClass.simpleName} type=${e.type} msg=${e.errorMessage}"
                        Log.i(TAG, msg)
                        activity.runOnUiThread {
                            credSaveResult.text = msg
                            onStatus(msg)
                        }
                    }
                },
            )
        })
        credSaveBtns.addView(button(activity, "Clear") {
            credUser.text?.clear()
            credPass.text?.clear()
            credSaveResult.text = ""
        })
        credSaveCard.addView(credSaveBtns)
        credSaveCard.addView(credSaveResult)

        // Mount only the active card so AssistStructure never mixes fields across scenarios.
        val cards = listOf(
            Triple("login", "1. Login", loginCard),
            Triple("otp", "2. OTP", otpCard),
            Triple("combo", "3. Combo", comboCard),
            Triple("credman", "4. CredMan Get", cmCard),
            Triple("signup", "5. Signup", signupCard),
            Triple("change_pw", "6. Change PW", changeCard),
            Triple("credman_save", "7. CredMan Save", credSaveCard),
        )
        val selectorRow = LinearLayout(activity).apply {
            orientation = LinearLayout.HORIZONTAL
        }
        val selectorScroll = HorizontalScrollView(activity).apply {
            isHorizontalScrollBarEnabled = false
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                topMargin = 12
            }
            addView(selectorRow)
        }
        val stageContainer = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
        }
        val selectorButtons = mutableListOf<Button>()
        fun selectCard(index: Int) {
            afm?.cancel()
            stageContainer.removeAllViews()
            stageContainer.addView(cards[index].third)
            selectorButtons.forEachIndexed { idx, btn ->
                btn.isSelected = idx == index
                btn.setTypeface(null, if (idx == index) Typeface.BOLD else Typeface.NORMAL)
                btn.setTextColor(if (idx == index) Color.parseColor("#1D4ED8") else Color.DKGRAY)
            }
            onStatus("Active autofill scenario: ${cards[index].second}")
        }
        cards.forEachIndexed { idx, (_, label, _) ->
            val btn = button(activity, label) { selectCard(idx) }
            selectorButtons += btn
            selectorRow.addView(btn)
        }
        root.addView(selectorScroll)
        root.addView(stageContainer)
        selectCard(0)

        return AutofillLabHandle(
            root = root,
            selectSection = { id ->
                val idx = cards.indexOfFirst { it.first.equals(id, ignoreCase = true) }
                if (idx >= 0) {
                    selectCard(idx)
                    true
                } else {
                    false
                }
            },
        )
    }

    private fun runCredManGet(
        activity: Activity,
        executor: Executor,
        includePasskey: Boolean,
        store: CredentialStore,
        onResult: (String) -> Unit,
    ) {
        val options = buildList {
            add(GetPasswordOption())
            if (includePasskey) {
                val built = PasskeyTestCases.build("get_discoverable", store)
                if (built != null) {
                    add(GetPublicKeyCredentialOption(built.requestJson))
                }
            }
        }
        val cm = CredentialManager.create(activity)
        cm.getCredentialAsync(
            context = activity,
            request = GetCredentialRequest(options),
            cancellationSignal = CancellationSignal(),
            executor = executor,
            callback = object : CredentialManagerCallback<GetCredentialResponse, GetCredentialException> {
                override fun onResult(result: GetCredentialResponse) {
                    val msg = when (val cred = result.credential) {
                        is PasswordCredential ->
                            "[PASS] CREDMAN_PASSWORD id=${cred.id} passLen=${cred.password.length}"
                        is PublicKeyCredential ->
                            "[PASS] CREDMAN_PASSKEY returned (jsonLen=${cred.authenticationResponseJson.length})"
                        else ->
                            "[PASS] CREDMAN_OTHER class=${cred.javaClass.simpleName}"
                    }
                    Log.i(TAG, msg)
                    activity.runOnUiThread { onResult(msg) }
                }

                override fun onError(e: GetCredentialException) {
                    val msg = "[ERROR] class=${e.javaClass.simpleName} type=${e.type} msg=${e.errorMessage}"
                    Log.i(TAG, msg)
                    activity.runOnUiThread { onResult(msg) }
                }
            },
        )
    }

    private fun openAutofillSettings(activity: Activity, onStatus: (String) -> Unit) {
        val intent = Intent(Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE).apply {
            data = Uri.parse("package:${activity.packageName}")
        }
        try {
            activity.startActivity(intent)
        } catch (_: Throwable) {
            try {
                activity.startActivity(Intent(Settings.ACTION_SETTINGS))
            } catch (t: Throwable) {
                onStatus("Unable to open settings: ${t.message}")
            }
        }
    }

    private fun card(activity: Activity): LinearLayout = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(24, 20, 24, 20)
        background = GradientDrawable().apply {
            setColor(Color.parseColor("#F4F6F9"))
            cornerRadius = 18f
            setStroke(2, Color.parseColor("#DCE2EA"))
        }
        layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ).apply {
            topMargin = 16
        }
    }

    private fun sectionTitle(activity: Activity, text: String): TextView = TextView(activity).apply {
        this.text = text
        textSize = 14f
        typeface = Typeface.DEFAULT_BOLD
        setTextColor(Color.BLACK)
        setPadding(0, 0, 0, 8)
    }

    private fun field(
        activity: Activity,
        hint: String,
        autofillHint: String,
        inputType: Int,
    ): EditText = EditText(activity).apply {
        this.hint = hint
        this.inputType = inputType
        importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_YES
        setAutofillHints(autofillHint)
        textSize = 14f
    }

    private fun row(activity: Activity): LinearLayout = LinearLayout(activity).apply {
        orientation = LinearLayout.HORIZONTAL
        layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ).apply {
            topMargin = 8
        }
    }

    private fun button(activity: Activity, text: String, onClick: () -> Unit): Button =
        Button(activity).apply {
            this.text = text
            textSize = 12f
            isAllCaps = false
            setOnClickListener { onClick() }
        }

    private fun resultLabel(activity: Activity): TextView = TextView(activity).apply {
        textSize = 12f
        setTextColor(Color.DKGRAY)
        setPadding(0, 8, 0, 0)
    }
}
