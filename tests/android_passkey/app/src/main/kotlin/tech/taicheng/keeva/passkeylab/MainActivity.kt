package tech.taicheng.keeva.passkeylab

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.os.CancellationSignal
import android.text.InputType
import android.util.Log
import android.view.View
import android.view.WindowInsets
import android.view.autofill.AutofillManager
import android.widget.Button
import android.widget.EditText
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.credentials.CreateCredentialResponse
import androidx.credentials.CreatePasswordRequest
import androidx.credentials.CreatePasswordResponse
import androidx.credentials.CreatePublicKeyCredentialRequest
import androidx.credentials.CreatePublicKeyCredentialResponse
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetCredentialResponse
import androidx.credentials.GetPublicKeyCredentialOption
import androidx.credentials.PublicKeyCredential
import androidx.credentials.exceptions.CreateCredentialCancellationException
import androidx.credentials.exceptions.CreateCredentialException
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import org.json.JSONObject
import java.util.concurrent.Executors

class MainActivity : Activity() {
    private lateinit var store: CredentialStore
    private lateinit var apkOrigin: String
    private lateinit var headerView: TextView
    private lateinit var detailView: TextView
    private lateinit var listContainer: LinearLayout
    private lateinit var autofillContainer: LinearLayout
    private val executor = Executors.newSingleThreadExecutor()
    private var activeSignal: CancellationSignal? = null
    private var selectedCategory: CaseCategory? = null
    private var showingAutofill = false
    private val statuses = mutableMapOf<String, String>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        store = CredentialStore(this)
        apkOrigin = WebAuthnVerifier.computeApkOrigin(this)

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(36, 56, 36, 36)
        }
        root.setOnApplyWindowInsetsListener { view, insets ->
            val bars = insets.getInsets(WindowInsets.Type.systemBars())
            view.setPadding(36 + bars.left, 24 + bars.top, 36 + bars.right, 24 + bars.bottom)
            insets
        }
        headerView = TextView(this).apply {
            textSize = 18f
            setTextColor(Color.BLACK)
        }
        detailView = TextView(this).apply {
            textSize = 12f
            setPadding(0, 16, 0, 16)
            setTextColor(Color.DKGRAY)
            text = "Ready. origin=$apkOrigin"
        }

        val tabs = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        tabs.addView(Button(this).apply {
            text = "Password & OTP"
            isAllCaps = false
            setOnClickListener {
                showingAutofill = true
                renderList()
            }
        })
        tabs.addView(Button(this).apply {
            text = "All"
            isAllCaps = false
            setOnClickListener {
                showingAutofill = false
                selectedCategory = null
                renderList()
            }
        })
        for (cat in CaseCategory.values()) {
            tabs.addView(Button(this).apply {
                text = cat.label
                isAllCaps = false
                setOnClickListener {
                    showingAutofill = false
                    selectedCategory = cat
                    renderList()
                }
            })
        }
        val tabScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            addView(tabs)
        }
        val actions = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        actions.addView(Button(this).apply {
            text = "Clear Stored Creds"
            isAllCaps = false
            setOnClickListener {
                store.clear()
                updateHeader()
                showDetail("Cleared stored credentials.")
            }
        })

        listContainer = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        autofillContainer = AutofillLabSection.build(
            activity = this,
            store = store,
            executor = executor,
            onStatus = ::showDetail,
        )
        autofillContainer.addView(buildPasswordSaveCards())
        root.addView(headerView)
        root.addView(tabScroll)
        root.addView(actions)
        root.addView(detailView)
        root.addView(autofillContainer)
        root.addView(listContainer)
        setContentView(ScrollView(this).apply { addView(root) })

        updateHeader()
        renderList()
        handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    override fun onDestroy() {
        activeSignal?.cancel()
        executor.shutdownNow()
        super.onDestroy()
    }

    private fun updateHeader() {
        headerView.text = "Keeva Passkey Lab (${store.list().size} stored)"
    }

    private fun showDetail(message: String) {
        runOnUiThread { detailView.text = message }
    }

    private fun renderList() {
        autofillContainer.visibility = if (showingAutofill) View.VISIBLE else View.GONE
        listContainer.visibility = if (showingAutofill) View.GONE else View.VISIBLE
        if (showingAutofill) return
        listContainer.removeAllViews()
        val items = PasskeyTestCases.specs.filter { selectedCategory == null || it.category == selectedCategory }
        for (spec in items) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(16, 12, 16, 12)
            }
            val badge = statuses[spec.id] ?: "IDLE"
            val label = TextView(this).apply {
                textSize = 13f
                setTextColor(Color.BLACK)
                text = "[$badge] ${spec.category.label} · ${spec.id}\n${spec.title}"
            }
            val runBtn = Button(this).apply {
                text = "Run ${spec.op.name}"
                setOnClickListener { runCase(spec.id) }
            }
            row.addView(label)
            row.addView(runBtn)
            listContainer.addView(row)
        }
    }

    private fun handleIntent(intent: Intent) {
        when (intent.getStringExtra("action")) {
            "clear_store" -> {
                store.clear()
                Log.i(TAG, "CLEARED_STORE")
                updateHeader()
                showDetail("CLEARED_STORE")
                return
            }
        }
        when (intent.getStringExtra("tab")) {
            "autofill" -> {
                showingAutofill = true
                renderList()
            }
        }
        val caseId = intent.getStringExtra("case")
        if (!caseId.isNullOrEmpty()) {
            showingAutofill = false
            runCase(caseId)
        }
    }

    private fun runCase(caseId: String) {
        val built = try {
            PasskeyTestCases.build(caseId, store)
        } catch (t: Throwable) {
            val msg = "BUILD_FAIL case=$caseId msg=${t.message}"
            Log.e(TAG, msg, t)
            statuses[caseId] = "FAIL"
            renderList()
            showDetail(msg)
            return
        }
        if (built == null) {
            val msg = "UNKNOWN_CASE case=$caseId"
            Log.e(TAG, msg)
            showDetail(msg)
            return
        }

        activeSignal?.cancel()
        val signal = CancellationSignal()
        activeSignal = signal

        statuses[caseId] = "RUNNING"
        renderList()
        Log.i(TAG, "START case=${built.id} op=${built.op} rp=${built.expectedRpId} expectError=${built.expectError}")
        Log.i(TAG, "REQUEST_JSON case=${built.id} json=${built.requestJson}")
        showDetail("Running ${built.id}...")

        val cm = CredentialManager.create(this)
        if (built.op == CaseOp.CREATE) {
            val req = try {
                CreatePublicKeyCredentialRequest(built.requestJson)
            } catch (t: Throwable) {
                Log.i(TAG, "BUILD_REQ_REJECTED case=${built.id} class=${t.javaClass.name} msg=${t.message}")
                finishCase(built.id, built.expectError, "BUILD_REQ_REJECTED ${t.javaClass.simpleName}: ${t.message}")
                return
            }
            cm.createCredentialAsync(
                context = this,
                request = req,
                cancellationSignal = signal,
                executor = executor,
                callback = object : CredentialManagerCallback<CreateCredentialResponse, CreateCredentialException> {
                    override fun onResult(result: CreateCredentialResponse) {
                        val pkResp = result as? CreatePublicKeyCredentialResponse
                        if (pkResp == null) {
                            finishCase(built.id, false, "Unexpected response class=${result.javaClass.name}")
                            return
                        }
                        if (built.expectError) {
                            finishCase(built.id, false, "Expected error but succeeded")
                            return
                        }
                        try {
                            val verified = WebAuthnVerifier.verifyRegistration(
                                expectedChallengeB64Url = built.expectedChallengeB64Url,
                                expectedRpId = built.expectedRpId,
                                expectedUsername = built.expectedUsername,
                                responseJson = pkResp.registrationResponseJson,
                                expectedPackage = packageName,
                                expectedApkOrigin = apkOrigin,
                            )
                            store.save(
                                StoredCredential(
                                    credentialId = verified.credentialId,
                                    rpId = verified.rpId,
                                    username = verified.username,
                                    publicKeySpkiB64 = verified.publicKeySpkiB64,
                                ),
                            )
                            runOnUiThread { updateHeader() }
                            val summary = JSONObject()
                                .put("case", built.id)
                                .put("credentialId", verified.credentialId)
                                .put("rpId", verified.rpId)
                                .put("aaguidHex", verified.aaguidHex)
                                .put("hasCrossOrigin", verified.hasCrossOrigin)
                                .put("clientExtensionResults", verified.clientExtensionResultsJson)
                                .put("checks", verified.checks.joinToString(","))
                            Log.i(TAG, "VERIFY_OK case=${built.id} summary=$summary")
                            finishCase(built.id, true, "VERIFY_OK $summary")
                        } catch (t: Throwable) {
                            Log.e(TAG, "VERIFY_FAIL case=${built.id} msg=${t.message}", t)
                            finishCase(built.id, false, "VERIFY_FAIL ${t.message}")
                        }
                    }

                    override fun onError(e: CreateCredentialException) {
                        val isCancel = e is CreateCredentialCancellationException
                        val ok = built.expectError && (!built.expectCancel || isCancel)
                        val info = "class=${e.javaClass.name} type=${e.type} msg=${e.errorMessage} isCancel=$isCancel"
                        Log.i(TAG, "ERROR case=${built.id} expected=${built.expectError} $info")
                        finishCase(built.id, ok, "ERROR $info")
                    }
                },
            )
        } else {
            val opt = try {
                GetPublicKeyCredentialOption(built.requestJson)
            } catch (t: Throwable) {
                Log.i(TAG, "BUILD_REQ_REJECTED case=${built.id} class=${t.javaClass.name} msg=${t.message}")
                finishCase(built.id, built.expectError, "BUILD_REQ_REJECTED ${t.javaClass.simpleName}: ${t.message}")
                return
            }
            cm.getCredentialAsync(
                context = this,
                request = GetCredentialRequest(listOf(opt)),
                cancellationSignal = signal,
                executor = executor,
                callback = object : CredentialManagerCallback<GetCredentialResponse, GetCredentialException> {
                    override fun onResult(result: GetCredentialResponse) {
                        val pkCred = result.credential as? PublicKeyCredential
                        if (pkCred == null) {
                            finishCase(built.id, false, "Unexpected credential class=${result.credential.javaClass.name}")
                            return
                        }
                        if (built.expectError) {
                            finishCase(built.id, false, "Expected error but succeeded")
                            return
                        }
                        try {
                            val respObj = JSONObject(pkCred.authenticationResponseJson)
                            val credId = respObj.getString("id")
                            val stored = store.findById(credId)
                                ?: error("Returned credentialId not found in local store: $credId")
                            val verified = WebAuthnVerifier.verifyAssertion(
                                expectedChallengeB64Url = built.expectedChallengeB64Url,
                                expectedRpId = built.expectedRpId,
                                responseJson = pkCred.authenticationResponseJson,
                                storedPublicKeySpkiB64 = stored.publicKeySpkiB64,
                                expectedPackage = packageName,
                                expectedApkOrigin = apkOrigin,
                            )
                            val summary = JSONObject()
                                .put("case", built.id)
                                .put("credentialId", verified.credentialId)
                                .put("rpId", verified.rpId)
                                .put("hasCrossOrigin", verified.hasCrossOrigin)
                                .put("signCount", verified.signCount)
                                .put("checks", verified.checks.joinToString(","))
                            Log.i(TAG, "VERIFY_OK case=${built.id} summary=$summary")
                            finishCase(built.id, true, "VERIFY_OK $summary")
                        } catch (t: Throwable) {
                            Log.e(TAG, "VERIFY_FAIL case=${built.id} msg=${t.message}", t)
                            finishCase(built.id, false, "VERIFY_FAIL ${t.message}")
                        }
                    }

                    override fun onError(e: GetCredentialException) {
                        val isCancel = e is GetCredentialCancellationException
                        val ok = built.expectError && (!built.expectCancel || isCancel)
                        val info = "class=${e.javaClass.name} type=${e.type} msg=${e.errorMessage} isCancel=$isCancel"
                        Log.i(TAG, "ERROR case=${built.id} expected=${built.expectError} $info")
                        finishCase(built.id, ok, "ERROR $info")
                    }
                },
            )
        }
    }

    private fun buildPasswordSaveCards(): LinearLayout {
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, 16, 0, 16)
        }
        container.addView(TextView(this).apply {
            textSize = 15f
            setTextColor(Color.BLACK)
            text = "Autofill Change Password"
        })
        val currentPw = EditText(this).apply {
            hint = "Current password"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            setAutofillHints(View.AUTOFILL_HINT_PASSWORD)
        }
        val newPw = EditText(this).apply {
            hint = "New password"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            setAutofillHints("newPassword")
        }
        val confirmPw = EditText(this).apply {
            hint = "Confirm new password"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            setAutofillHints("newPassword")
        }
        container.addView(currentPw)
        container.addView(newPw)
        container.addView(confirmPw)
        container.addView(Button(this).apply {
            text = "Submit Change Password"
            setOnClickListener {
                getSystemService(AutofillManager::class.java)?.commit()
                showDetail("Committed Autofill Change Password form (length=${newPw.text.length}).")
            }
        })

        container.addView(TextView(this).apply {
            textSize = 15f
            setTextColor(Color.BLACK)
            setPadding(0, 24, 0, 0)
            text = "CredMan Create Password"
        })
        val credUser = EditText(this).apply {
            hint = "Username"
            setText("synthetic-lab@example.invalid")
            setAutofillHints(View.AUTOFILL_HINT_USERNAME)
        }
        val credPass = EditText(this).apply {
            hint = "Password"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            setAutofillHints(View.AUTOFILL_HINT_PASSWORD)
        }
        container.addView(credUser)
        container.addView(credPass)
        container.addView(Button(this).apply {
            text = "Save Password via CredMan"
            setOnClickListener {
                val user = credUser.text.toString().trim()
                val pass = credPass.text.toString()
                if (user.isEmpty() || pass.isEmpty()) {
                    showDetail("Enter synthetic username and password first.")
                    return@setOnClickListener
                }
                val cm = CredentialManager.create(this@MainActivity)
                val signal = CancellationSignal()
                activeSignal?.cancel()
                activeSignal = signal
                cm.createCredentialAsync(
                    context = this@MainActivity,
                    request = CreatePasswordRequest(id = user, password = pass),
                    cancellationSignal = signal,
                    executor = executor,
                    callback = object : CredentialManagerCallback<CreateCredentialResponse, CreateCredentialException> {
                        override fun onResult(result: CreateCredentialResponse) {
                            val ok = result is CreatePasswordResponse
                            showDetail("CredMan CreatePassword result ok=$ok class=${result.javaClass.simpleName}")
                        }
                        override fun onError(e: CreateCredentialException) {
                            showDetail("CredMan CreatePassword error=${e.javaClass.simpleName} msg=${e.errorMessage}")
                        }
                    },
                )
            }
        })
        return container
    }

    private fun finishCase(caseId: String, passed: Boolean, message: String) {
        val label = if (passed) "PASS" else "FAIL"
        Log.i(TAG, "RESULT case=$caseId status=$label $message")
        runOnUiThread {
            statuses[caseId] = label
            renderList()
            showDetail("[$label] $caseId\n$message")
        }
    }

    companion object {
        const val TAG = "PasskeyLab"
    }
}
