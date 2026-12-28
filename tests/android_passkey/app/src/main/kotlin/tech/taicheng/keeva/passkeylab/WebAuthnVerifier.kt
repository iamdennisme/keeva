package tech.taicheng.keeva.passkeylab

import android.content.Context
import android.content.pm.PackageManager
import org.json.JSONObject
import java.nio.ByteBuffer
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.Signature
import java.security.spec.X509EncodedKeySpec
import java.util.Base64

data class VerifiedRegistration(
    val credentialId: String,
    val rpId: String,
    val username: String,
    val publicKeySpkiB64: String,
    val aaguidHex: String,
    val hasCrossOrigin: Boolean,
    val clientExtensionResultsJson: String,
    val checks: List<String>,
)

data class VerifiedAssertion(
    val credentialId: String,
    val rpId: String,
    val hasCrossOrigin: Boolean,
    val signCount: Long,
    val checks: List<String>,
)

private sealed interface CborValue {
    data class Unsigned(val value: Long) : CborValue
    data class Negative(val value: Long) : CborValue
    data class Bytes(val value: ByteArray) : CborValue
    data class Text(val value: String) : CborValue
    data class Map(val entries: List<Pair<CborValue, CborValue>>) : CborValue
    data class Array(val items: List<CborValue>) : CborValue
    data class Bool(val value: Boolean) : CborValue
    data object Null : CborValue
}

private class CborDecoder(private val data: ByteArray) {
    private var pos = 0

    fun decode(): CborValue {
        val value = readValue()
        require(pos == data.size) { "Trailing CBOR bytes: ${data.size - pos}" }
        return value
    }

    private fun readByte(): Int {
        require(pos < data.size) { "Unexpected end of CBOR data" }
        return data[pos++].toInt() and 0xff
    }

    private fun readBytes(len: Int): ByteArray {
        require(len >= 0 && pos + len <= data.size) { "CBOR length out of bounds: $len" }
        val out = data.copyOfRange(pos, pos + len)
        pos += len
        return out
    }

    private fun readArg(additional: Int): Long = when {
        additional < 24 -> additional.toLong()
        additional == 24 -> readByte().toLong()
        additional == 25 -> {
            val b = readBytes(2)
            (((b[0].toInt() and 0xff) shl 8) or (b[1].toInt() and 0xff)).toLong()
        }
        additional == 26 -> {
            val b = readBytes(4)
            ByteBuffer.wrap(b).int.toLong() and 0xffffffffL
        }
        additional == 27 -> {
            val b = readBytes(8)
            ByteBuffer.wrap(b).long
        }
        else -> error("Unsupported CBOR additional info: $additional")
    }

    private fun readValue(): CborValue {
        val initial = readByte()
        val major = initial ushr 5
        val additional = initial and 0x1f
        return when (major) {
            0 -> CborValue.Unsigned(readArg(additional))
            1 -> CborValue.Negative(-1L - readArg(additional))
            2 -> CborValue.Bytes(readBytes(readArg(additional).toInt()))
            3 -> CborValue.Text(String(readBytes(readArg(additional).toInt()), Charsets.UTF_8))
            4 -> {
                val count = readArg(additional).toInt()
                CborValue.Array(List(count) { readValue() })
            }
            5 -> {
                val count = readArg(additional).toInt()
                CborValue.Map(List(count) { readValue() to readValue() })
            }
            7 -> when (additional) {
                20 -> CborValue.Bool(false)
                21 -> CborValue.Bool(true)
                22 -> CborValue.Null
                else -> error("Unsupported CBOR simple value: $additional")
            }
            else -> error("Unsupported CBOR major type: $major")
        }
    }
}

object WebAuthnVerifier {
    private const val FLAG_UP = 0x01
    private const val FLAG_UV = 0x04
    private const val FLAG_BE = 0x08
    private const val FLAG_BS = 0x10
    private const val FLAG_AT = 0x40

    private val P256_SPKI_PREFIX = byteArrayOf(
        0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86.toByte(), 0x48, 0xce.toByte(),
        0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a, 0x86.toByte(), 0x48, 0xce.toByte(), 0x3d,
        0x03, 0x01, 0x07, 0x03, 0x42, 0x00,
    )

    fun b64UrlEncode(bytes: ByteArray): String =
        Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)

    fun b64UrlDecode(encoded: String): ByteArray =
        Base64.getUrlDecoder().decode(encoded.trim().trimEnd('='))

    fun sha256(bytes: ByteArray): ByteArray =
        MessageDigest.getInstance("SHA-256").digest(bytes)

    fun computeApkOrigin(context: Context): String {
        val pkgInfo = context.packageManager.getPackageInfo(
            context.packageName,
            PackageManager.GET_SIGNING_CERTIFICATES,
        )
        val signingInfo = requireNotNull(pkgInfo.signingInfo) { "Missing signingInfo" }
        val signers = signingInfo.apkContentsSigners
        require(!signers.isNullOrEmpty()) { "Missing apkContentsSigners" }
        val digest = sha256(signers[0].toByteArray())
        return "android:apk-key-hash:${b64UrlEncode(digest)}"
    }

    fun verifyRegistration(
        expectedChallengeB64Url: String,
        expectedRpId: String,
        expectedUsername: String,
        responseJson: String,
        expectedPackage: String,
        expectedApkOrigin: String,
    ): VerifiedRegistration {
        val checks = mutableListOf<String>()
        val root = JSONObject(responseJson)
        val id = root.getString("id")
        val rawId = root.getString("rawId")
        val type = root.getString("type")
        require(type == "public-key") { "Expected type=public-key, got $type" }
        require(id.isNotEmpty() && id == rawId) { "id/rawId mismatch" }
        checks += "envelope"

        val response = root.getJSONObject("response")
        val clientDataBytes = b64UrlDecode(response.getString("clientDataJSON"))
        val clientData = JSONObject(String(clientDataBytes, Charsets.UTF_8))
        val cdType = clientData.getString("type")
        val cdChallenge = clientData.getString("challenge")
        val cdOrigin = clientData.getString("origin")
        val cdPkg = clientData.optString("androidPackageName", "")
        val hasCrossOrigin = clientData.has("crossOrigin")
        require(cdType == "webauthn.create") { "Expected webauthn.create, got $cdType" }
        require(cdChallenge == expectedChallengeB64Url) {
            "challenge mismatch: expected=$expectedChallengeB64Url got=$cdChallenge"
        }
        require(cdOrigin == expectedApkOrigin) {
            "origin mismatch: expected=$expectedApkOrigin got=$cdOrigin"
        }
        require(cdPkg == expectedPackage) {
            "androidPackageName mismatch: expected=$expectedPackage got=$cdPkg"
        }
        checks += "clientDataJSON"

        val alg = response.getInt("publicKeyAlgorithm")
        require(alg == -7) { "Expected publicKeyAlgorithm=-7, got $alg" }
        val spkiBytes = b64UrlDecode(response.getString("publicKey"))
        val attestBytes = b64UrlDecode(response.getString("attestationObject"))
        val authDataField = b64UrlDecode(response.getString("authenticatorData"))

        val attestMap = CborDecoder(attestBytes).decode() as? CborValue.Map
            ?: error("attestationObject must be CBOR map")
        val fmt = (attestMap.textEntry("fmt") as? CborValue.Text)?.value
        require(fmt == "none") { "Expected fmt=none, got $fmt" }
        val attStmt = attestMap.textEntry("attStmt") as? CborValue.Map
        require(attStmt != null && attStmt.entries.isEmpty()) { "attStmt must be empty map" }
        val authData = (attestMap.textEntry("authData") as? CborValue.Bytes)?.value
            ?: error("Missing authData in attestationObject")
        require(authData.contentEquals(authDataField)) {
            "attestationObject.authData != response.authenticatorData"
        }
        checks += "attestationObject"

        val normalizedRp = expectedRpId.trim().trimEnd('.').lowercase()
        require(authData.size >= 55) { "authData too short: ${authData.size}" }
        val rpIdHash = authData.copyOfRange(0, 32)
        val expectedRpHash = sha256(normalizedRp.toByteArray(Charsets.UTF_8))
        require(rpIdHash.contentEquals(expectedRpHash)) { "rpIdHash mismatch for $normalizedRp" }
        val flags = authData[32].toInt() and 0xff
        val requiredFlags = FLAG_UP or FLAG_UV or FLAG_BE or FLAG_BS or FLAG_AT
        require((flags and requiredFlags) == requiredFlags) {
            "Unexpected registration flags: 0x${flags.toString(16)}"
        }
        val aaguidHex = authData.copyOfRange(37, 53).joinToString("") { "%02x".format(it) }
        val credLen = ((authData[53].toInt() and 0xff) shl 8) or (authData[54].toInt() and 0xff)
        require(authData.size > 55 + credLen) { "Truncated credentialId in authData" }
        val credIdBytes = authData.copyOfRange(55, 55 + credLen)
        require(b64UrlEncode(credIdBytes) == id) { "authData credentialId != response.id" }
        checks += "authData"

        val coseBytes = authData.copyOfRange(55 + credLen, authData.size)
        val coseMap = CborDecoder(coseBytes).decode() as? CborValue.Map
            ?: error("COSE key must be CBOR map")
        require((coseMap.intEntry(1) as? CborValue.Unsigned)?.value == 2L) { "COSE kty != EC2" }
        require((coseMap.intEntry(3) as? CborValue.Negative)?.value == -7L) { "COSE alg != ES256" }
        require((coseMap.intEntry(-1) as? CborValue.Unsigned)?.value == 1L) { "COSE crv != P-256" }
        val x = (coseMap.intEntry(-2) as? CborValue.Bytes)?.value
            ?: error("Missing COSE x")
        val y = (coseMap.intEntry(-3) as? CborValue.Bytes)?.value
            ?: error("Missing COSE y")
        require(x.size == 32 && y.size == 32) { "Invalid P-256 coordinate length" }

        val expectedSpki = ByteArray(P256_SPKI_PREFIX.size + 1 + 32 + 32)
        System.arraycopy(P256_SPKI_PREFIX, 0, expectedSpki, 0, P256_SPKI_PREFIX.size)
        expectedSpki[P256_SPKI_PREFIX.size] = 0x04
        System.arraycopy(x, 0, expectedSpki, P256_SPKI_PREFIX.size + 1, 32)
        System.arraycopy(y, 0, expectedSpki, P256_SPKI_PREFIX.size + 33, 32)
        require(spkiBytes.contentEquals(expectedSpki)) {
            "response.publicKey SPKI does not match COSE key"
        }
        KeyFactory.getInstance("EC").generatePublic(X509EncodedKeySpec(spkiBytes))
        checks += "coseAndSpkiMatch"

        val extJson = root.optJSONObject("clientExtensionResults")?.toString() ?: "{}"
        return VerifiedRegistration(
            credentialId = id,
            rpId = normalizedRp,
            username = expectedUsername,
            publicKeySpkiB64 = b64UrlEncode(spkiBytes),
            aaguidHex = aaguidHex,
            hasCrossOrigin = hasCrossOrigin,
            clientExtensionResultsJson = extJson,
            checks = checks,
        )
    }

    fun verifyAssertion(
        expectedChallengeB64Url: String,
        expectedRpId: String,
        responseJson: String,
        storedPublicKeySpkiB64: String,
        expectedPackage: String,
        expectedApkOrigin: String,
    ): VerifiedAssertion {
        val checks = mutableListOf<String>()
        val root = JSONObject(responseJson)
        val id = root.getString("id")
        val rawId = root.getString("rawId")
        val type = root.getString("type")
        require(type == "public-key") { "Expected type=public-key, got $type" }
        require(id.isNotEmpty() && id == rawId) { "id/rawId mismatch" }
        checks += "envelope"

        val response = root.getJSONObject("response")
        val clientDataBytes = b64UrlDecode(response.getString("clientDataJSON"))
        val clientData = JSONObject(String(clientDataBytes, Charsets.UTF_8))
        val cdType = clientData.getString("type")
        val cdChallenge = clientData.getString("challenge")
        val cdOrigin = clientData.getString("origin")
        val cdPkg = clientData.optString("androidPackageName", "")
        val hasCrossOrigin = clientData.has("crossOrigin")
        require(cdType == "webauthn.get") { "Expected webauthn.get, got $cdType" }
        require(cdChallenge == expectedChallengeB64Url) {
            "challenge mismatch: expected=$expectedChallengeB64Url got=$cdChallenge"
        }
        require(cdOrigin == expectedApkOrigin) {
            "origin mismatch: expected=$expectedApkOrigin got=$cdOrigin"
        }
        require(cdPkg == expectedPackage) {
            "androidPackageName mismatch: expected=$expectedPackage got=$cdPkg"
        }
        checks += "clientDataJSON"

        val authData = b64UrlDecode(response.getString("authenticatorData"))
        val normalizedRp = expectedRpId.trim().trimEnd('.').lowercase()
        require(authData.size >= 37) { "assertion authData too short: ${authData.size}" }
        val rpIdHash = authData.copyOfRange(0, 32)
        val expectedRpHash = sha256(normalizedRp.toByteArray(Charsets.UTF_8))
        require(rpIdHash.contentEquals(expectedRpHash)) { "rpIdHash mismatch for $normalizedRp" }
        val flags = authData[32].toInt() and 0xff
        val requiredFlags = FLAG_UP or FLAG_UV
        require((flags and requiredFlags) == requiredFlags) {
            "Unexpected assertion flags: 0x${flags.toString(16)}"
        }
        val signCount = ByteBuffer.wrap(authData.copyOfRange(33, 37)).int.toLong() and 0xffffffffL
        checks += "authData"

        val sigBytes = b64UrlDecode(response.getString("signature"))
        val spkiBytes = b64UrlDecode(storedPublicKeySpkiB64)
        val pubKey = KeyFactory.getInstance("EC").generatePublic(X509EncodedKeySpec(spkiBytes))
        val cdHash = sha256(clientDataBytes)
        val signedPayload = ByteArray(authData.size + cdHash.size)
        System.arraycopy(authData, 0, signedPayload, 0, authData.size)
        System.arraycopy(cdHash, 0, signedPayload, authData.size, cdHash.size)
        val verifier = Signature.getInstance("SHA256withECDSA")
        verifier.initVerify(pubKey)
        verifier.update(signedPayload)
        require(verifier.verify(sigBytes)) { "ES256 signature verification failed" }
        checks += "ecdsaP256Verified"

        return VerifiedAssertion(
            credentialId = id,
            rpId = normalizedRp,
            hasCrossOrigin = hasCrossOrigin,
            signCount = signCount,
            checks = checks,
        )
    }

    private fun CborValue.Map.textEntry(key: String): CborValue? =
        entries.firstOrNull { (k, _) -> k is CborValue.Text && k.value == key }?.second

    private fun CborValue.Map.intEntry(key: Long): CborValue? =
        entries.firstOrNull { (k, _) ->
            when (k) {
                is CborValue.Unsigned -> k.value == key
                is CborValue.Negative -> k.value == key
                else -> false
            }
        }?.second
}
