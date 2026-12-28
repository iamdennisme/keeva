package tech.taicheng.keeva.passkeylab

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.security.SecureRandom
import java.util.Base64

enum class CaseCategory(val label: String) {
    CORE("Core"),
    COMPAT("Compat"),
    NEGATIVE("Negative"),
}

enum class CaseOp { CREATE, GET }

data class StoredCredential(
    val credentialId: String,
    val rpId: String,
    val username: String,
    val publicKeySpkiB64: String,
)

class CredentialStore(context: Context) {
    private val prefs = context.getSharedPreferences("passkey_lab_creds", Context.MODE_PRIVATE)

    fun list(): List<StoredCredential> {
        val raw = prefs.getString(KEY_ITEMS, "[]") ?: "[]"
        val arr = JSONArray(raw)
        return buildList {
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                add(
                    StoredCredential(
                        credentialId = obj.getString("credentialId"),
                        rpId = obj.getString("rpId"),
                        username = obj.getString("username"),
                        publicKeySpkiB64 = obj.getString("publicKeySpkiB64"),
                    ),
                )
            }
        }
    }

    fun findByRp(rpId: String): List<StoredCredential> {
        val target = rpId.trim().trimEnd('.').lowercase()
        return list().filter { it.rpId == target }
    }

    fun findById(credentialId: String): StoredCredential? =
        list().firstOrNull { it.credentialId == credentialId }

    fun save(item: StoredCredential) {
        val items = list().filterNot { it.credentialId == item.credentialId } + item
        val arr = JSONArray()
        for (c in items) {
            arr.put(
                JSONObject()
                    .put("credentialId", c.credentialId)
                    .put("rpId", c.rpId)
                    .put("username", c.username)
                    .put("publicKeySpkiB64", c.publicKeySpkiB64),
            )
        }
        prefs.edit().putString(KEY_ITEMS, arr.toString()).commit()
    }

    fun clear() {
        prefs.edit().remove(KEY_ITEMS).commit()
    }

    companion object {
        private const val KEY_ITEMS = "items"
    }
}

data class BuiltCase(
    val id: String,
    val title: String,
    val category: CaseCategory,
    val op: CaseOp,
    val requestJson: String,
    val expectedRpId: String,
    val expectedChallengeB64Url: String,
    val expectedUsername: String,
    val expectError: Boolean,
    val expectCancel: Boolean = false,
    val note: String? = null,
)

data class CaseSpec(
    val id: String,
    val title: String,
    val category: CaseCategory,
    val op: CaseOp,
    val expectError: Boolean = false,
    val expectCancel: Boolean = false,
    val note: String? = null,
)

object PasskeyTestCases {
    private val rng = SecureRandom()
    const val STANDARD_RP = "passkeylab.example.com"
    const val WHATSAPP_RP = "whatsapp.com"
    const val MULTI_RP = "multi.example.com"
    const val READONLY_RP = "readonly.example.com"

    val specs: List<CaseSpec> = listOf(
        CaseSpec("create_standard", "Standard Create + RP Verify", CaseCategory.CORE, CaseOp.CREATE),
        CaseSpec("get_discoverable", "Discoverable Get + ES256 Verify", CaseCategory.CORE, CaseOp.GET),
        CaseSpec("get_allow_list", "AllowList Get + ES256 Verify", CaseCategory.CORE, CaseOp.GET),
        CaseSpec("create_excluded", "Exclude Existing Credential", CaseCategory.CORE, CaseOp.CREATE, expectError = true),
        CaseSpec("create_multi_account", "Second Account on Same RP", CaseCategory.CORE, CaseOp.CREATE),
        CaseSpec("cold_restart_assert", "Cold Restart Get + ES256 Verify", CaseCategory.CORE, CaseOp.GET),
        CaseSpec("compat_whatsapp_probe_prf", "WhatsApp PRF Probe ({})", CaseCategory.COMPAT, CaseOp.CREATE),
        CaseSpec(
            "compat_whatsapp_prf_eval",
            "WhatsApp PRF Eval (backup shape)",
            CaseCategory.COMPAT,
            CaseOp.CREATE,
            note = "Verifies base passkey creation; flags missing clientExtensionResults.prf",
        ),
        CaseSpec("compat_unknown_extensions", "Unknown Extensions Create + credProps", CaseCategory.COMPAT, CaseOp.CREATE),
        CaseSpec("compat_null_optional_fields_create", "Explicit Null Optional Fields (Create)", CaseCategory.COMPAT, CaseOp.CREATE),
        CaseSpec("compat_null_optional_fields_get", "Explicit Null allowCredentials (Get)", CaseCategory.COMPAT, CaseOp.GET),
        CaseSpec("compat_b64_variants", "Standard Base64 & Padded Challenge", CaseCategory.COMPAT, CaseOp.CREATE),
        CaseSpec("compat_missing_optional_text", "Missing rp.name / Empty user.name", CaseCategory.COMPAT, CaseOp.CREATE),
        CaseSpec("compat_cancel_flow", "Cancel Flow Exception Type", CaseCategory.COMPAT, CaseOp.CREATE, expectError = true, expectCancel = true),
        CaseSpec("neg_rs256_only", "RS256-Only Rejected", CaseCategory.NEGATIVE, CaseOp.CREATE, expectError = true),
        CaseSpec("neg_cross_platform", "cross-platform Rejected", CaseCategory.NEGATIVE, CaseOp.CREATE, expectError = true),
        CaseSpec("neg_public_suffix_rpid", "Public Suffix rpId (com) Rejected", CaseCategory.NEGATIVE, CaseOp.CREATE, expectError = true),
        CaseSpec("neg_short_challenge", "Short Challenge (8B) Rejected", CaseCategory.NEGATIVE, CaseOp.CREATE, expectError = true),
        CaseSpec("neg_readonly_vault", "Read-Only Vault Blocks Create", CaseCategory.NEGATIVE, CaseOp.CREATE, expectError = true),
    )

    private fun randBytes(len: Int): ByteArray = ByteArray(len).also(rng::nextBytes)

    private fun b64Url(bytes: ByteArray): String =
        Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)

    private fun b64StdPadded(bytes: ByteArray): String =
        Base64.getEncoder().encodeToString(bytes)

    private fun stdAlgs(): JSONArray = JSONArray()
        .put(JSONObject().put("type", "public-key").put("alg", -7))
        .put(JSONObject().put("type", "public-key").put("alg", -257))

    fun build(id: String, store: CredentialStore): BuiltCase? {
        val spec = specs.firstOrNull { it.id == id } ?: return null
        val challengeBytes = randBytes(32)
        val challengeUrl = b64Url(challengeBytes)
        val userIdUrl = b64Url(randBytes(16))
        val salt = b64Url(randBytes(32))

        fun wrap(
            json: JSONObject,
            rpId: String,
            expectedChallenge: String = challengeUrl,
            username: String = "alice@example.com",
            expectError: Boolean = spec.expectError,
        ) = BuiltCase(
            id = spec.id,
            title = spec.title,
            category = spec.category,
            op = spec.op,
            requestJson = json.toString(),
            expectedRpId = rpId,
            expectedChallengeB64Url = expectedChallenge,
            expectedUsername = username,
            expectError = expectError,
            expectCancel = spec.expectCancel,
            note = spec.note,
        )

        return when (id) {
            "create_standard" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", STANDARD_RP).put("name", "Passkey Lab"))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "alice@example.com").put("displayName", "Alice Lab"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", stdAlgs())
                    .put("extensions", JSONObject().put("credProps", true)),
                rpId = STANDARD_RP,
            )
            "get_discoverable", "cold_restart_assert" -> wrap(
                JSONObject()
                    .put("rpId", STANDARD_RP)
                    .put("challenge", challengeUrl)
                    .put("userVerification", "preferred"),
                rpId = STANDARD_RP,
            )
            "get_allow_list" -> {
                val existing = store.findByRp(STANDARD_RP).firstOrNull()
                    ?: error("Run create_standard first: no stored credential for $STANDARD_RP")
                wrap(
                    JSONObject()
                        .put("rpId", STANDARD_RP)
                        .put("challenge", challengeUrl)
                        .put(
                            "allowCredentials",
                            JSONArray().put(
                                JSONObject().put("type", "public-key").put("id", existing.credentialId),
                            ),
                        ),
                    rpId = STANDARD_RP,
                    username = existing.username,
                )
            }
            "create_excluded" -> {
                val existing = store.findByRp(STANDARD_RP).firstOrNull()
                    ?: error("Run create_standard first: no stored credential for $STANDARD_RP")
                wrap(
                    JSONObject()
                        .put("rp", JSONObject().put("id", STANDARD_RP).put("name", "Passkey Lab"))
                        .put("user", JSONObject().put("id", userIdUrl).put("name", "alice-dup@example.com").put("displayName", "Alice Dup"))
                        .put("challenge", challengeUrl)
                        .put("pubKeyCredParams", stdAlgs())
                        .put(
                            "excludeCredentials",
                            JSONArray().put(
                                JSONObject().put("type", "public-key").put("id", existing.credentialId),
                            ),
                        ),
                    rpId = STANDARD_RP,
                    username = "alice-dup@example.com",
                )
            }
            "create_multi_account" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", MULTI_RP).put("name", "Multi Lab"))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "bob@example.com").put("displayName", "Bob Lab"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", stdAlgs()),
                rpId = MULTI_RP,
                username = "bob@example.com",
            )
            "compat_whatsapp_probe_prf" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", WHATSAPP_RP).put("name", "WhatsApp"))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "+15550100001").put("displayName", "Test User"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", stdAlgs())
                    .put(
                        "authenticatorSelection",
                        JSONObject()
                            .put("residentKey", "required")
                            .put("requireResidentKey", true)
                            .put("userVerification", "required"),
                    )
                    .put("attestation", "none")
                    .put("extensions", JSONObject().put("prf", JSONObject())),
                rpId = WHATSAPP_RP,
                username = "+15550100001",
            )
            "compat_whatsapp_prf_eval" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", WHATSAPP_RP).put("name", "WhatsApp"))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "+15550100002").put("displayName", "Backup User"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", stdAlgs())
                    .put(
                        "authenticatorSelection",
                        JSONObject()
                            .put("residentKey", "required")
                            .put("requireResidentKey", true)
                            .put("userVerification", "required"),
                    )
                    .put("attestation", "none")
                    .put(
                        "extensions",
                        JSONObject().put("prf", JSONObject().put("eval", JSONObject().put("first", salt))),
                    ),
                rpId = WHATSAPP_RP,
                username = "+15550100002",
            )
            "compat_unknown_extensions" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", "ext.example.com").put("name", "Ext Lab"))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "ext@example.com").put("displayName", "Ext User"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", stdAlgs())
                    .put(
                        "extensions",
                        JSONObject()
                            .put("credProps", true)
                            .put("uvm", true)
                            .put("largeBlob", JSONObject().put("support", "preferred"))
                            .put("customVendorExt", JSONObject().put("enabled", true)),
                    ),
                rpId = "ext.example.com",
                username = "ext@example.com",
            )
            "compat_null_optional_fields_create" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", "nulls.example.com").put("name", "Nulls Lab"))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "nulls@example.com").put("displayName", "Nulls User"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", JSONObject.NULL)
                    .put("excludeCredentials", JSONObject.NULL)
                    .put("authenticatorSelection", JSONObject.NULL),
                rpId = "nulls.example.com",
                username = "nulls@example.com",
            )
            "compat_null_optional_fields_get" -> wrap(
                JSONObject()
                    .put("rpId", STANDARD_RP)
                    .put("challenge", challengeUrl)
                    .put("allowCredentials", JSONObject.NULL)
                    .put("extensions", JSONObject().put("prf", JSONObject().put("eval", JSONObject().put("first", salt)))),
                rpId = STANDARD_RP,
            )
            "compat_b64_variants" -> {
                // Force bytes producing '+' and '/' in standard Base64 and '=' padding (20 bytes -> 28 chars with '==').
                val trickyChallenge = ByteArray(20) { i -> ((i * 37) xor 0xfb).toByte() }
                val stdChallenge = b64StdPadded(trickyChallenge)
                val stdUserId = b64StdPadded(ByteArray(16) { i -> (0xfe - i * 3).toByte() })
                wrap(
                    JSONObject()
                        .put("rp", JSONObject().put("id", "b64.example.com").put("name", "B64 Lab"))
                        .put("user", JSONObject().put("id", stdUserId).put("name", "b64@example.com").put("displayName", "B64 User"))
                        .put("challenge", stdChallenge)
                        .put("pubKeyCredParams", stdAlgs()),
                    rpId = "b64.example.com",
                    expectedChallenge = b64Url(trickyChallenge),
                    username = "b64@example.com",
                )
            }
            "compat_missing_optional_text" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", "PasskeyLab.Example.COM."))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "  ").put("displayName", "DisplayOnly User"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", stdAlgs()),
                rpId = STANDARD_RP,
                username = "DisplayOnly User",
            )
            "compat_cancel_flow" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", "cancel.example.com").put("name", "Cancel Lab"))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "cancel@example.com").put("displayName", "Cancel User"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", stdAlgs()),
                rpId = "cancel.example.com",
                username = "cancel@example.com",
            )
            "neg_rs256_only" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", STANDARD_RP).put("name", "Passkey Lab"))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "rs256@example.com").put("displayName", "RS256"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", JSONArray().put(JSONObject().put("type", "public-key").put("alg", -257))),
                rpId = STANDARD_RP,
                username = "rs256@example.com",
            )
            "neg_cross_platform" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", STANDARD_RP).put("name", "Passkey Lab"))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "xp@example.com").put("displayName", "CrossPlatform"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", stdAlgs())
                    .put("authenticatorSelection", JSONObject().put("authenticatorAttachment", "cross-platform")),
                rpId = STANDARD_RP,
                username = "xp@example.com",
            )
            "neg_public_suffix_rpid" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", "com").put("name", "Invalid RP"))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "psl@example.com").put("displayName", "PSL"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", stdAlgs()),
                rpId = "com",
                username = "psl@example.com",
            )
            "neg_short_challenge" -> {
                val shortChallenge = b64Url(randBytes(8))
                wrap(
                    JSONObject()
                        .put("rp", JSONObject().put("id", STANDARD_RP).put("name", "Passkey Lab"))
                        .put("user", JSONObject().put("id", userIdUrl).put("name", "short@example.com").put("displayName", "Short"))
                        .put("challenge", shortChallenge)
                        .put("pubKeyCredParams", stdAlgs()),
                    rpId = STANDARD_RP,
                    expectedChallenge = shortChallenge,
                    username = "short@example.com",
                )
            }
            "neg_readonly_vault" -> wrap(
                JSONObject()
                    .put("rp", JSONObject().put("id", READONLY_RP).put("name", "ReadOnly Lab"))
                    .put("user", JSONObject().put("id", userIdUrl).put("name", "ro@example.com").put("displayName", "ReadOnly"))
                    .put("challenge", challengeUrl)
                    .put("pubKeyCredParams", stdAlgs()),
                rpId = READONLY_RP,
                username = "ro@example.com",
            )
            else -> null
        }
    }
}
