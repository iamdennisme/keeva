package tech.taicheng.keeva

import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.UserNotAuthenticatedException
import android.system.ErrnoException
import android.system.OsConstants
import androidx.biometric.BiometricPrompt
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.security.GeneralSecurityException
import java.security.InvalidAlgorithmParameterException
import java.security.Key
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.KeyStoreException
import java.security.PrivateKey
import java.security.ProviderException
import java.security.PublicKey
import java.security.UnrecoverableKeyException
import java.security.cert.Certificate
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class SecureStoreTest {
    private lateinit var tempRoot: File
    private lateinit var keyBackend: FakeKeyBackend
    private lateinit var biometric: FakeBiometricAuthenticator
    private lateinit var dispatchedCount: MutableList<String>
    private lateinit var store: AndroidSecureStore

    @Before
    fun setUp() {
        tempRoot = Files.createTempDirectory("keeva-secure-store-test").toFile()
        keyBackend = FakeKeyBackend()
        biometric = FakeBiometricAuthenticator()
        dispatchedCount = mutableListOf()
        store = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { runnable -> runnable.run() },
            mainDispatcher = { block ->
                dispatchedCount.add("main")
                block()
            },
        )
    }

    @After
    fun tearDown() {
        tempRoot.deleteRecursively()
    }

    @Test
    fun putWithBiometryCurrentSetPromptsWithCryptoObjectAndZeroizesInput() {
        val secret = dek("synthetic-secret-bytes")
        val originalCopy = secret.copyOf()

        var putResult: Result<Unit>? = null
        store.put("acct-1", secret, "biometricProtected", "Enroll Fingerprint") { putResult = it }

        assertTrue(putResult!!.isSuccess)
        assertEquals(1, biometric.authCallCount)
        assertEquals("Enroll Fingerprint", biometric.lastPrompt)
        assertEquals("Synthetic Cancel", biometric.lastNegativeButtonText)
        assertTrue(biometric.lastCipher != null)
        assertTrue(secret.all { it == 0.toByte() })

        val storeDir = File(tempRoot, "secure_store")
        assertTrue(storeDir.isDirectory)
        assertEquals(1, storeDir.listFiles()?.size)
        assertFalse(originalCopy.contentEquals(secret))

        var readResult: Result<ByteArray>? = null
        store.get("acct-1", "Verify") { readResult = it }
        assertArrayEquals(originalCopy, requireNotNull(readResult).getOrThrow())
    }

    @Test
    fun putWithBiometryCurrentSetAndBlankPromptFailsUnavailableWithoutWritingAndZeroizesInput() {
        for (blankPrompt in listOf("", "  \t\n  ")) {
            val secret = dek("blank-prompt-secret")
            var putResult: Result<Unit>? = null
            store.put("acct-blank", secret, "biometricProtected", blankPrompt) { putResult = it }

            val err = requireNotNull(putResult).exceptionOrNull() as SecureStoreException
            assertEquals("unavailable", err.code)
            assertEquals(0, biometric.authCallCount)
            assertEquals(0, keyBackend.rsaDecryptInitCalls)
            assertTrue(secret.all { it == 0.toByte() })
        }
        var listResult: Result<List<String>>? = null
        store.list { listResult = it }
        assertEquals(emptyList<String>(), requireNotNull(listResult).getOrThrow())

        val existing = dek("existing-bio-secret")
        store.put("acct-blank-keep", existing.copyOf(), "biometricProtected", "Enroll") {}
        val authCallsAfterSeed = biometric.authCallCount
        val replacement = dek("should-not-overwrite")
        var rejectResult: Result<Unit>? = null
        store.put("acct-blank-keep", replacement, "biometricProtected", "   ") { rejectResult = it }
        assertEquals("unavailable", (requireNotNull(rejectResult).exceptionOrNull() as SecureStoreException).code)
        assertEquals(authCallsAfterSeed, biometric.authCallCount)
        assertTrue(replacement.all { it == 0.toByte() })

        var readBack: Result<ByteArray>? = null
        store.get("acct-blank-keep", "Verify") { readBack = it }
        assertArrayEquals(existing, requireNotNull(readBack).getOrThrow())

        val blankNegativeStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = biometric,
            negativeButtonText = "  ",
            workerExecutor = Executor { it.run() },
            mainDispatcher = { it() },
        )
        val negBytes = dek("blank-neg-secret")
        var negResult: Result<Unit>? = null
        blankNegativeStore.put("acct-blank-neg", negBytes, "biometricProtected", "Enroll") { negResult = it }
        assertEquals("failed", (requireNotNull(negResult).exceptionOrNull() as SecureStoreException).code)
        assertTrue(negBytes.all { it == 0.toByte() })
    }

    @Test
    fun putWithBiometryCurrentSetUserCancelOrFailureDoesNotWriteOrOverwriteAndZeroizesInput() {
        val cancelSysErr = AndroidBiometricAuthenticator.biometricSystemError(BiometricPrompt.ERROR_USER_CANCELED)
        biometric.enqueueFailure("cancelled", cancelSysErr)
        val freshSecret = dek("fresh-cancel-secret")
        var freshPut: Result<Unit>? = null
        store.put("acct-cancel-fresh", freshSecret, "biometricProtected", "Enroll") { freshPut = it }
        val freshErr = requireNotNull(freshPut).exceptionOrNull() as SecureStoreException
        assertEquals("cancelled", freshErr.code)
        assertEquals(cancelSysErr, freshErr.systemError)
        assertTrue(freshSecret.all { it == 0.toByte() })

        var listAfterCancel: Result<List<String>>? = null
        store.list { listAfterCancel = it }
        assertEquals(emptyList<String>(), requireNotNull(listAfterCancel).getOrThrow())
        var missingGet: Result<ByteArray>? = null
        store.get("acct-cancel-fresh", "Verify") { missingGet = it }
        assertEquals("notFound", (requireNotNull(missingGet).exceptionOrNull() as SecureStoreException).code)

        val initialBio = dek("initial-bio")
        store.put("acct-cancel-bio", initialBio.copyOf(), "biometricProtected", "Enroll") {}
        for (code in listOf("cancelled", "unavailable", "failed")) {
            biometric.enqueueFailure(code)
            val attempt = dek("overwrite-$code")
            var overwriteRes: Result<Unit>? = null
            store.put("acct-cancel-bio", attempt, "biometricProtected", "Re-enroll") { overwriteRes = it }
            assertEquals(code, (requireNotNull(overwriteRes).exceptionOrNull() as SecureStoreException).code)
            assertTrue(attempt.all { it == 0.toByte() })
        }
        var readBio: Result<ByteArray>? = null
        store.get("acct-cancel-bio", "Verify") { readBio = it }
        assertArrayEquals(initialBio, requireNotNull(readBio).getOrThrow())

        val initialDev = dek("initial-dev")
        store.put("acct-cancel-dev", initialDev.copyOf(), "deviceUnlocked", "") {}
        val deletedCountBeforeUpgrade = keyBackend.deletedAliases.size
        biometric.enqueueFailure("cancelled", cancelSysErr)
        val upgradeBytes = dek("upgrade-secret")
        var upgradeRes: Result<Unit>? = null
        store.put("acct-cancel-dev", upgradeBytes, "biometricProtected", "Upgrade") { upgradeRes = it }
        assertEquals("cancelled", (requireNotNull(upgradeRes).exceptionOrNull() as SecureStoreException).code)
        assertTrue(upgradeBytes.all { it == 0.toByte() })
        assertEquals(deletedCountBeforeUpgrade, keyBackend.deletedAliases.size)

        var readDev: Result<ByteArray>? = null
        store.get("acct-cancel-dev", "") { readDev = it }
        assertArrayEquals(initialDev, requireNotNull(readDev).getOrThrow())
    }

    @Test
    fun getWithBiometryCurrentSetAndEmptyPromptFailsUnavailableWithoutPrompting() {
        store.put("acct-empty-prompt", dek("payload"), "biometricProtected", "Enroll") {}
        val authCallsBeforeGet = biometric.authCallCount
        val decryptInitCallsBeforeGet = keyBackend.rsaDecryptInitCalls

        var result: Result<ByteArray>? = null
        store.get("acct-empty-prompt", "") { result = it }

        val outcome = result!!
        assertTrue(outcome.isFailure)
        val err = outcome.exceptionOrNull() as SecureStoreException
        assertEquals("unavailable", err.code)
        assertEquals(authCallsBeforeGet, biometric.authCallCount)
        assertEquals(decryptInitCallsBeforeGet, keyBackend.rsaDecryptInitCalls)
    }

    @Test
    fun getWithBiometryCurrentSetPromptsAndDecryptsViaFakeCryptoObject() {
        val expected = dek("synthetic-biometric-data")
        store.put("acct-bio", expected.copyOf(), "biometricProtected", "Enroll") {}

        var result: Result<ByteArray>? = null
        store.get("acct-bio", "Verify identity") { result = it }

        assertEquals(2, biometric.authCallCount)
        assertEquals("Verify identity", biometric.lastPrompt)
        assertEquals("Synthetic Cancel", biometric.lastNegativeButtonText)
        val outcome = result!!
        assertTrue(outcome.isSuccess)
        assertArrayEquals(expected, outcome.getOrThrow())
    }

    @Test
    fun getWithBiometryCurrentSetMapsBiometricFailures() {
        store.put("acct-fail", dek("payload"), "biometricProtected", "Enroll") {}

        for (code in listOf("cancelled", "unavailable", "failed")) {
            biometric.nextFailureCode = code
            var result: Result<ByteArray>? = null
            store.get("acct-fail", "Prompt") { result = it }

            val outcome = result!!
            assertTrue(outcome.isFailure)
            assertEquals(code, (outcome.exceptionOrNull() as SecureStoreException).code)
        }
    }

    @Test
    fun invalidatedRsaKeyDeletesAliasAndEnvelopeAndReturnsNotFound() {
        store.put("acct-inv", dek("old-data"), "biometricProtected", "Enroll") {}
        keyBackend.invalidateAllRsaKeys()
        val authCallsBeforeGet = biometric.authCallCount

        var getResult: Result<ByteArray>? = null
        store.get("acct-inv", "Prompt") { getResult = it }

        val outcome = getResult!!
        assertTrue(outcome.isFailure)
        assertEquals("notFound", (outcome.exceptionOrNull() as SecureStoreException).code)
        assertEquals(authCallsBeforeGet, biometric.authCallCount)
        assertTrue(keyBackend.deletedAliases.any { it.contains(AndroidSecureStore.sha256Hex("acct-inv")) })

        var listResult: Result<List<String>>? = null
        store.list { listResult = it }
        assertEquals(emptyList<String>(), listResult!!.getOrThrow())

        val replacement = dek("new-data")
        var putResult: Result<Unit>? = null
        store.put("acct-inv", replacement.copyOf(), "biometricProtected", "Re-enroll") { putResult = it }
        assertTrue(putResult!!.isSuccess)
        assertEquals(authCallsBeforeGet + 1, biometric.authCallCount)

        var secondGet: Result<ByteArray>? = null
        store.get("acct-inv", "Prompt") { secondGet = it }
        assertArrayEquals(replacement, secondGet!!.getOrThrow())
    }

    @Test
    fun getMissingAccountReturnsNotFoundWithoutPrompt() {
        var result: Result<ByteArray>? = null
        store.get("missing-acct", "Prompt") { result = it }

        val outcome = result!!
        assertTrue(outcome.isFailure)
        assertEquals("notFound", (outcome.exceptionOrNull() as SecureStoreException).code)
        assertEquals(0, biometric.authCallCount)
    }

    @Test
    fun deviceBoundPolicyWorksWithoutPrompt() {
        val first = dek("device-one")
        val second = dek("device-two")

        store.put("acct-dev", first.copyOf(), "deviceUnlocked", "") {}
        store.put("acct-dev", second.copyOf(), "deviceUnlocked", "") {}

        var result: Result<ByteArray>? = null
        store.get("acct-dev", "") { result = it }

        assertEquals(0, biometric.authCallCount)
        val outcome = result!!
        assertTrue(outcome.isSuccess)
        assertArrayEquals(second, outcome.getOrThrow())

        keyBackend.requireDeviceAuthForSymmetric = true
        var lockedResult: Result<ByteArray>? = null
        store.get("acct-dev", "") { lockedResult = it }
        assertEquals("unavailable", (lockedResult!!.exceptionOrNull() as SecureStoreException).code)
    }

    @Test
    fun listReturnsAccountsWithoutPromptingOrTouchingKeystoreAndIgnoresTempFiles() {
        store.put("../tricky/a", dek("one"), "biometricProtected", "Enroll") {}
        store.put("beta", dek("two"), "deviceUnlocked", "") {}
        File(File(tempRoot, "secure_store"), "leftover.dek.tmp").writeText("ignore")

        val authCallsBefore = biometric.authCallCount
        val decryptCallsBefore = keyBackend.rsaDecryptInitCalls + keyBackend.symmetricDecryptCalls
        var listResult: Result<List<String>>? = null
        store.list { listResult = it }

        assertEquals(authCallsBefore, biometric.authCallCount)
        assertEquals(decryptCallsBefore, keyBackend.rsaDecryptInitCalls + keyBackend.symmetricDecryptCalls)
        assertEquals(listOf("../tricky/a", "beta"), listResult!!.getOrThrow())
    }

    @Test
    fun deleteRemovesItemAndSucceedsWhenMissing() {
        store.put("acct-del", dek("data"), "biometricProtected", "Enroll") {}

        var deleteResult: Result<Unit>? = null
        store.delete("acct-del") { deleteResult = it }
        assertTrue(deleteResult!!.isSuccess)

        var getResult: Result<ByteArray>? = null
        store.get("acct-del", "Prompt") { getResult = it }
        assertEquals("notFound", (getResult!!.exceptionOrNull() as SecureStoreException).code)

        var missingDeleteResult: Result<Unit>? = null
        store.delete("never-existed") { missingDeleteResult = it }
        assertTrue(missingDeleteResult!!.isSuccess)
    }

    @Test
    fun unknownPolicyFailsUnavailableAndDispatchesCallbacksOnMainDispatcher() {
        var putResult: Result<Unit>? = null
        store.put("acct-bad", dek("data"), "unknownPolicy") { putResult = it }

        val outcome = putResult!!
        assertTrue(outcome.isFailure)
        assertEquals("unavailable", (outcome.exceptionOrNull() as SecureStoreException).code)
        assertFalse(dispatchedCount.isEmpty())
    }

    @Test
    fun biometricCapabilityDelegatesWithoutPromptingAndMapsHardwareAndErrors() {
        biometric.capabilityResult = "fingerprint"
        var capResult: Result<String>? = null
        store.biometricCapability { capResult = it }

        assertEquals("fingerprint", capResult!!.getOrThrow())
        assertEquals(0, biometric.authCallCount)

        assertEquals(
            "fingerprint",
            AndroidBiometricAuthenticator.mapCapabilityFeatures(hasFingerprint = true, hasFace = false),
        )
        assertEquals(
            "faceId",
            AndroidBiometricAuthenticator.mapCapabilityFeatures(hasFingerprint = false, hasFace = true),
        )
        assertEquals(
            "other",
            AndroidBiometricAuthenticator.mapCapabilityFeatures(hasFingerprint = true, hasFace = true),
        )
        assertEquals(
            "cancelled",
            AndroidBiometricAuthenticator.mapBiometricError(BiometricPrompt.ERROR_USER_CANCELED),
        )
        assertEquals(
            "cancelled",
            AndroidBiometricAuthenticator.mapBiometricError(BiometricPrompt.ERROR_NEGATIVE_BUTTON),
        )
        assertEquals(
            "unavailable",
            AndroidBiometricAuthenticator.mapBiometricError(BiometricPrompt.ERROR_NO_BIOMETRICS),
        )
        assertEquals(
            "unavailable",
            AndroidBiometricAuthenticator.mapBiometricError(BiometricPrompt.ERROR_LOCKOUT),
        )
        assertEquals(
            "failed",
            AndroidBiometricAuthenticator.mapBiometricError(BiometricPrompt.ERROR_UNABLE_TO_PROCESS),
        )
        assertEquals(
            mapOf("domain" to "android_biometric", "code" to BiometricPrompt.ERROR_LOCKOUT),
            AndroidBiometricAuthenticator.biometricSystemError(BiometricPrompt.ERROR_LOCKOUT),
        )
    }

    @Test
    fun biometricAndKeystoreErrorsAttachWhitelistedSystemDetailsAndPreservePosixPriority() {
        store.put("acct-bio-err", dek("secret"), "biometricProtected", "Enroll") {}
        biometric.nextFailureCode = "cancelled"
        biometric.nextFailureSystemError = AndroidBiometricAuthenticator.biometricSystemError(
            BiometricPrompt.ERROR_USER_CANCELED,
        )
        var bioGetResult: Result<ByteArray>? = null
        store.get("acct-bio-err", "Prompt") { bioGetResult = it }
        val bioErr = bioGetResult!!.exceptionOrNull() as SecureStoreException
        assertEquals("cancelled", bioErr.code)
        assertEquals(
            mapOf("domain" to "android_biometric", "code" to BiometricPrompt.ERROR_USER_CANCELED),
            bioErr.systemError,
        )

        val putExceptions = listOf(
            InvalidAlgorithmParameterException("invalid-param-secret") to 1,
            ProviderException("provider-secret") to 2,
            KeyStoreException("keystore-secret") to 3,
        )
        for ((failure, expectedCode) in putExceptions) {
            keyBackend.nextRsaGenerateException = failure
            var putResult: Result<Unit>? = null
            store.put("acct-ks-put", dek("secret"), "biometricProtected", "Enroll") { putResult = it }
            val error = putResult!!.exceptionOrNull() as SecureStoreException
            assertEquals("unavailable", error.code)
            assertEquals(mapOf("domain" to "android_keystore", "code" to expectedCode), error.systemError)
        }
        keyBackend.nextRsaGenerateException = null

        keyBackend.nextSymmetricEncryptException = UserNotAuthenticatedException()
        var devPutResult: Result<Unit>? = null
        store.put("acct-dev-auth", dek("secret"), "deviceUnlocked", "") {
            devPutResult = it
        }
        val devPutErr = devPutResult!!.exceptionOrNull() as SecureStoreException
        assertEquals("unavailable", devPutErr.code)
        assertEquals(mapOf("domain" to "android_keystore", "code" to 5), devPutErr.systemError)
        keyBackend.nextSymmetricEncryptException = null

        store.put("acct-inv", dek("secret"), "biometricProtected", "Enroll") {}
        keyBackend.invalidateAllRsaKeys()
        var invResult: Result<ByteArray>? = null
        store.get("acct-inv", "Prompt") { invResult = it }
        val invErr = invResult!!.exceptionOrNull() as SecureStoreException
        assertEquals("notFound", invErr.code)
        assertEquals(mapOf("domain" to "android_keystore", "code" to 4), invErr.systemError)

        store.put("acct-miss", dek("secret"), "biometricProtected", "Enroll") {}
        keyBackend.deleteKey("keeva.v1.bio." + sha256Hex("acct-miss"))
        var missResult: Result<ByteArray>? = null
        store.get("acct-miss", "Prompt") { missResult = it }
        val missErr = missResult!!.exceptionOrNull() as SecureStoreException
        assertEquals("notFound", missErr.code)
        assertEquals(mapOf("domain" to "android_keystore", "code" to 6), missErr.systemError)

        store.put("acct-dev-get", dek("secret"), "deviceUnlocked", "") {}
        keyBackend.requireDeviceAuthForSymmetric = true
        var devGetResult: Result<ByteArray>? = null
        store.get("acct-dev-get", "") { devGetResult = it }
        val devGetErr = devGetResult!!.exceptionOrNull() as SecureStoreException
        assertEquals("unavailable", devGetErr.code)
        assertEquals(mapOf("domain" to "android_keystore", "code" to 5), devGetErr.systemError)
        keyBackend.requireDeviceAuthForSymmetric = false

        keyBackend.nextSymmetricDecryptException = GeneralSecurityException("cipher-failed-secret")
        var genGetResult: Result<ByteArray>? = null
        store.get("acct-dev-get", "") { genGetResult = it }
        val genGetErr = genGetResult!!.exceptionOrNull() as SecureStoreException
        assertEquals("failed", genGetErr.code)
        assertEquals(mapOf("domain" to "android_keystore", "code" to 7), genGetErr.systemError)
        keyBackend.nextSymmetricDecryptException = null

        val errnoWrapped = IOException("io", ErrnoException("open", OsConstants.EACCES))
        assertEquals(
            mapOf("domain" to "posix", "code" to OsConstants.EACCES),
            AndroidSecureStore.mapUnexpectedSystemError(errnoWrapped),
        )
        assertNull(AndroidSecureStore.keystoreSystemError(IllegalStateException("plain")))
    }

    @Test
    fun atomicMoveUnsupportedFailsWithoutNonAtomicFallbackAndCleansTempFile() {
        val initial = dek("initial-secret")
        store.put("acct-atomic", initial.copyOf(), "deviceUnlocked") {}

        val failingStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { runnable -> runnable.run() },
            mainDispatcher = { block -> block() },
            atomicMover = { _, _ ->
                throw java.nio.file.AtomicMoveNotSupportedException("src", "dst", "unsupported")
            },
        )

        var putResult: Result<Unit>? = null
        failingStore.put("acct-atomic", dek("updated-secret"), "deviceUnlocked") {
            putResult = it
        }
        val failure = requireNotNull(putResult)
        assertTrue(failure.isFailure)
        assertEquals("failed", (failure.exceptionOrNull() as SecureStoreException).code)

        var getResult: Result<ByteArray>? = null
        store.get("acct-atomic", "") { getResult = it }
        assertArrayEquals(initial, getResult!!.getOrThrow())
        val leftoverTmps = File(tempRoot, "secure_store").listFiles { f -> f.name.endsWith(".tmp") } ?: emptyArray()
        assertEquals(0, leftoverTmps.size)
    }

    @Test
    fun failedBiometricOverwritePreservesExistingKeyAndReadableEnvelope() {
        val initial = dek("initial-biometric-secret")
        var firstPut: Result<Unit>? = null
        store.put("acct-bio-atomic", initial.copyOf(), "biometricProtected", "Enroll") { firstPut = it }
        assertTrue(requireNotNull(firstPut).isSuccess)

        val failingStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { runnable -> runnable.run() },
            mainDispatcher = { block -> block() },
            atomicMover = { _, _ ->
                throw java.nio.file.AtomicMoveNotSupportedException("src", "dst", "unsupported")
            },
        )

        var secondPut: Result<Unit>? = null
        failingStore.put("acct-bio-atomic", dek("replacement-secret"), "biometricProtected", "Enroll") {
            secondPut = it
        }
        val failure = requireNotNull(secondPut)
        assertTrue(failure.isFailure)
        assertEquals("failed", (failure.exceptionOrNull() as SecureStoreException).code)

        var getResult: Result<ByteArray>? = null
        store.get("acct-bio-atomic", "Prompt") { getResult = it }
        val readOutcome = requireNotNull(getResult)
        assertTrue(readOutcome.isSuccess)
        assertArrayEquals(initial, readOutcome.getOrThrow())
    }

    @Test
    fun repeatedBiometricPutReusesExistingValidKeyAndRebuildsInvalidatedKeyWithAuth() {
        val first = dek("bio-v1")
        val second = dek("bio-v2")
        store.put("acct-bio-reuse", first.copyOf(), "biometricProtected", "Enroll") {}
        val alias = "keeva.v1.bio." + sha256Hex("acct-bio-reuse")
        val initialPubKey = keyBackend.getOrCreateRsaPublicKey(alias)

        store.put("acct-bio-reuse", second.copyOf(), "biometricProtected", "Enroll") {}
        assertEquals(initialPubKey, keyBackend.getOrCreateRsaPublicKey(alias))

        var readSecond: Result<ByteArray>? = null
        store.get("acct-bio-reuse", "Prompt") { readSecond = it }
        assertArrayEquals(second, requireNotNull(readSecond).getOrThrow())

        keyBackend.invalidateAllRsaKeys()
        biometric.enqueueFailure("cancelled")
        val failedV3 = dek("bio-v3-cancelled")
        var cancelledPut: Result<Unit>? = null
        store.put("acct-bio-reuse", failedV3, "biometricProtected", "Re-enroll") {
            cancelledPut = it
        }
        assertEquals("cancelled", (requireNotNull(cancelledPut).exceptionOrNull() as SecureStoreException).code)
        assertTrue(failedV3.all { it == 0.toByte() })
        assertTrue(keyBackend.deletedAliases.contains(alias))
        var oldEnvelopeRead: Result<ByteArray>? = null
        store.get("acct-bio-reuse", "Prompt") { oldEnvelopeRead = it }
        assertEquals("failed", (requireNotNull(oldEnvelopeRead).exceptionOrNull() as SecureStoreException).code)

        val replacement = dek("bio-v4")
        var reEnrollPut: Result<Unit>? = null
        store.put("acct-bio-reuse", replacement.copyOf(), "biometricProtected", "Re-enroll") { reEnrollPut = it }
        assertTrue(requireNotNull(reEnrollPut).isSuccess)

        var readReplacement: Result<ByteArray>? = null
        store.get("acct-bio-reuse", "Prompt") { readReplacement = it }
        assertArrayEquals(replacement, requireNotNull(readReplacement).getOrThrow())
    }

    @Test
    fun formalAndroidKeyStoreBackendReusesValidRsaAliasGeneratesOnlyWhenMissingAndNeverOverwritesInvalid() {
        val rsaGen = KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }
        val ecGen = KeyPairGenerator.getInstance("EC").apply { initialize(256) }
        val aesGen = KeyGenerator.getInstance("AES").apply { init(256) }

        val aliases = mutableSetOf<String>()
        val certs = mutableMapOf<String, Certificate>()
        val keys = mutableMapOf<String, Key>()
        val generatedAliases = mutableListOf<String>()
        val deletedAliases = mutableListOf<String>()
        var getKeyError: Throwable? = null
        var cipherInitError: Throwable? = null
        var cipherVerifyCount = 0

        fun fakeCert(pubKey: PublicKey): Certificate = object : Certificate("X.509") {
            override fun getEncoded(): ByteArray = pubKey.encoded
            override fun verify(key: PublicKey?) = Unit
            override fun verify(key: PublicKey?, sigProvider: String?) = Unit
            override fun toString(): String = "SyntheticCert"
            override fun getPublicKey(): PublicKey = pubKey
        }

        val entryAccess = object : KeyStoreEntryAccess {
            override fun containsAlias(alias: String): Boolean = alias in aliases
            override fun getCertificate(alias: String): Certificate? = certs[alias]
            override fun getKey(alias: String): Key? {
                getKeyError?.let { throw it }
                return keys[alias]
            }

            override fun generateRsaPublicKey(alias: String): PublicKey {
                generatedAliases += alias
                val pair = rsaGen.generateKeyPair()
                aliases += alias
                certs[alias] = fakeCert(pair.public)
                keys[alias] = pair.private
                return pair.public
            }

            override fun generateDeviceBoundAesKey(alias: String): SecretKey = aesGen.generateKey()

            override fun deleteEntry(alias: String) {
                if (alias in aliases) {
                    deletedAliases += alias
                    aliases -= alias
                    certs -= alias
                    keys -= alias
                }
            }
        }

        val defaultFactory = AndroidKeyStoreBackend.defaultRsaDecryptCipherFactory()
        val backend = AndroidKeyStoreBackend(
            entryAccess = entryAccess,
            rsaDecryptCipherFactory = { privateKey ->
                cipherVerifyCount += 1
                cipherInitError?.let { throw it }
                defaultFactory(privateKey)
            },
        )

        val firstPub = backend.getOrCreateRsaPublicKey("alias-valid")
        assertEquals(listOf("alias-valid"), generatedAliases)
        assertTrue(aliases.contains("alias-valid"))

        val reusedPub = backend.getOrCreateRsaPublicKey("alias-valid")
        assertEquals(firstPub, reusedPub)
        assertEquals(1, generatedAliases.size)
        assertEquals(1, cipherVerifyCount)
        assertTrue(deletedAliases.isEmpty())

        val genCountBeforeInvalid = generatedAliases.size

        aliases += "alias-no-cert"
        keys["alias-no-cert"] = rsaGen.generateKeyPair().private
        assertThrowsKeyStoreFailure { backend.getOrCreateRsaPublicKey("alias-no-cert") }

        aliases += "alias-ec-cert"
        certs["alias-ec-cert"] = fakeCert(ecGen.generateKeyPair().public)
        keys["alias-ec-cert"] = rsaGen.generateKeyPair().private
        assertThrowsKeyStoreFailure { backend.getOrCreateRsaPublicKey("alias-ec-cert") }

        aliases += "alias-no-priv"
        certs["alias-no-priv"] = fakeCert(rsaGen.generateKeyPair().public)
        assertThrowsKeyStoreFailure { backend.getOrCreateRsaPublicKey("alias-no-priv") }

        aliases += "alias-secret-key"
        certs["alias-secret-key"] = fakeCert(rsaGen.generateKeyPair().public)
        keys["alias-secret-key"] = aesGen.generateKey()
        assertThrowsKeyStoreFailure { backend.getOrCreateRsaPublicKey("alias-secret-key") }

        getKeyError = UnrecoverableKeyException("corrupt")
        try {
            backend.getOrCreateRsaPublicKey("alias-valid")
            throw AssertionError("expected UnrecoverableKeyException")
        } catch (_: UnrecoverableKeyException) {
        } finally {
            getKeyError = null
        }

        for (cipherErr in listOf(
            KeyPermanentlyInvalidatedException(),
            UserNotAuthenticatedException(),
            KeyStoreException("ks"),
            ProviderException("provider"),
        )) {
            cipherInitError = cipherErr
            try {
                backend.getOrCreateRsaPublicKey("alias-valid")
                throw AssertionError("expected ${cipherErr::class.simpleName}")
            } catch (thrown: Throwable) {
                assertTrue(cipherErr::class.java.isInstance(thrown))
            } finally {
                cipherInitError = null
            }
        }

        assertEquals(genCountBeforeInvalid, generatedAliases.size)
        assertTrue(deletedAliases.isEmpty())

        val formalStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = backend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { runnable -> runnable.run() },
            mainDispatcher = { block -> block() },
        )
        val initialSecret = dek("formal-secret-v1")
        var okPut: Result<Unit>? = null
        formalStore.put("acct-formal", initialSecret.copyOf(), "biometricProtected", "Enroll") { okPut = it }
        assertTrue(requireNotNull(okPut).isSuccess)

        val expectedCases: List<Pair<() -> Unit, Int>> = listOf(
            Pair({ getKeyError = UnrecoverableKeyException("unrec") }, 7),
            Pair({ cipherInitError = UserNotAuthenticatedException() }, 5),
            Pair({ cipherInitError = KeyStoreException("ks") }, 3),
            Pair({ cipherInitError = ProviderException("prov") }, 2),
        )
        for ((inject, expectedCode) in expectedCases) {
            inject()
            var failPut: Result<Unit>? = null
            try {
                formalStore.put("acct-formal", dek("formal-secret-v2"), "biometricProtected", "Enroll") {
                    failPut = it
                }
            } finally {
                getKeyError = null
                cipherInitError = null
            }
            val err = requireNotNull(failPut).exceptionOrNull() as SecureStoreException
            assertEquals("unavailable", err.code)
            assertEquals(mapOf("domain" to "android_keystore", "code" to expectedCode), err.systemError)
        }
        assertTrue(deletedAliases.isEmpty())

        var readBack: Result<ByteArray>? = null
        formalStore.get("acct-formal", "Prompt") { readBack = it }
        assertArrayEquals(initialSecret, requireNotNull(readBack).getOrThrow())

        cipherInitError = KeyPermanentlyInvalidatedException()
        var invPut: Result<Unit>? = null
        try {
            formalStore.put("acct-formal", dek("formal-secret-v3"), "biometricProtected", "Enroll") {
                invPut = it
            }
        } finally {
            cipherInitError = null
        }
        val invPutErr = requireNotNull(invPut).exceptionOrNull() as SecureStoreException
        assertEquals("unavailable", invPutErr.code)
        assertEquals(mapOf("domain" to "android_keystore", "code" to 4), invPutErr.systemError)
        assertTrue(deletedAliases.contains("keeva.v1.bio." + sha256Hex("acct-formal")))
    }

    private fun assertThrowsKeyStoreFailure(block: () -> Unit) {
        try {
            block()
            throw AssertionError("expected KeyStoreException")
        } catch (_: KeyStoreException) {
        }
    }

    @Test
    fun putRejectsNon32ByteDekAndZeroizesInput() {
        val shortDek = ByteArray(16) { (it + 1).toByte() }
        var shortResult: Result<Unit>? = null
        store.put("acct-short", shortDek, "deviceUnlocked") { shortResult = it }
        assertEquals("invalidArgument", (requireNotNull(shortResult).exceptionOrNull() as SecureStoreException).code)
        assertTrue(shortDek.all { it == 0.toByte() })

        val longDek = ByteArray(48) { (it + 1).toByte() }
        var longResult: Result<Unit>? = null
        store.put("acct-long", longDek, "biometricProtected", "Enroll") { longResult = it }
        assertEquals("invalidArgument", (requireNotNull(longResult).exceptionOrNull() as SecureStoreException).code)
        assertTrue(longDek.all { it == 0.toByte() })
        assertEquals(0, biometric.authCallCount)
    }

    @Test
    fun listSkipsCorruptDekAndBiometricCapabilityReturnsEmptyWhenUnavailableAndKeystoreErrorsSurface() {
        store.put("acct-good", dek("good"), "deviceUnlocked") {}
        val storeDir = File(tempRoot, "secure_store").apply { mkdirs() }
        File(storeDir, "corrupt.dek").writeBytes(byteArrayOf(0x00, 0x01, 0x02))
        var listResult: Result<List<String>>? = null
        store.list { listResult = it }
        val listOutcome = requireNotNull(listResult)
        assertTrue(listOutcome.isSuccess)
        assertEquals(listOf("acct-good"), listOutcome.getOrThrow())

        biometric.capabilityResult = ""
        var emptyCapResult: Result<String>? = null
        store.biometricCapability { emptyCapResult = it }
        assertEquals("", requireNotNull(emptyCapResult).getOrThrow())
        biometric.capabilityResult = "fingerprint"

        biometric.nextCapabilityException = SecurityException("denied")
        var capResult: Result<String>? = null
        store.biometricCapability { capResult = it }
        val capOutcome = requireNotNull(capResult)
        assertTrue(capOutcome.isFailure)
        assertEquals("failed", (capOutcome.exceptionOrNull() as SecureStoreException).code)
        biometric.nextCapabilityException = null

        store.put("acct-bio-ks", dek("secret"), "biometricProtected", "Enroll") {}
        keyBackend.nextRsaDecryptException = KeyStoreException("keystore-unavailable")
        var bioErrResult: Result<ByteArray>? = null
        store.get("acct-bio-ks", "Prompt") { bioErrResult = it }
        val bioErr = bioErrResult!!.exceptionOrNull() as SecureStoreException
        assertEquals("unavailable", bioErr.code)
        assertEquals(mapOf("domain" to "android_keystore", "code" to 3), bioErr.systemError)
    }

    @Test
    fun closeWithInFlightBiometricSettlesCancelledOnceAndIgnoresLateCallbacksWithoutMainRejection() {
        val realExecutor = Executors.newSingleThreadExecutor()
        val pendingBio = FakeBiometricAuthenticator(deferCallback = true)
        val authStarted = CountDownLatch(2)
        val mainDispatches = mutableListOf<Runnable>()
        val storeWithRealExecutor = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = object : BiometricAuthenticator {
                override fun capability(): String = pendingBio.capability()
                override fun authenticate(
                    prompt: String,
                    negativeButtonText: String,
                    cipher: Cipher,
                    callback: (BiometricAuthResult) -> Unit,
                ): BiometricAuthHandle {
                    val handle = pendingBio.authenticate(prompt, negativeButtonText, cipher, callback)
                    authStarted.countDown()
                    return handle
                }
            },
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = realExecutor,
            mainDispatcher = { block ->
                mainDispatches += Runnable(block)
                block()
            },
        )
        try {
            val seedLatch = CountDownLatch(1)
            pendingBio.enqueueSuccess()
            storeWithRealExecutor.put("acct-close-race", dek("synthetic-data"), "biometricProtected", "Enroll") {
                seedLatch.countDown()
            }
            assertTrue(seedLatch.await(5, TimeUnit.SECONDS))

            val results = mutableListOf<Result<ByteArray>>()
            storeWithRealExecutor.get("acct-close-race", "Verify") { results += it }
            assertTrue(authStarted.await(5, TimeUnit.SECONDS))

            storeWithRealExecutor.close()
            assertEquals(1, pendingBio.cancelCount)
            pendingBio.deliverDeferredSuccess()
            pendingBio.deliverDeferredFailure("failed")

            assertEquals(1, results.size)
            val err = results.single().exceptionOrNull() as SecureStoreException
            assertEquals("cancelled", err.code)
        } finally {
            realExecutor.shutdownNow()
        }
    }

    @Test
    fun closeCancelsActiveBiometricHandleOnMainDispatcherAndHandlesConcurrentAuthReturn() {
        val queuedMain = ArrayDeque<Runnable>()
        val cancelThreads = mutableListOf<String>()
        val mainExecutor = Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "synthetic-main-thread")
        }
        val deferredBio = FakeBiometricAuthenticator(
            deferCallback = true,
            onCancel = { cancelThreads += Thread.currentThread().name },
        )
        val storeWithQueuedMain = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = deferredBio,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { it.run() },
            mainDispatcher = { block -> queuedMain.addLast(Runnable(block)) },
        )
        try {
            deferredBio.enqueueSuccess()
            storeWithQueuedMain.put("acct-main-cancel", dek("secret"), "biometricProtected", "Enroll") {}
            while (queuedMain.isNotEmpty()) queuedMain.removeFirst().run()

            val getResults = mutableListOf<Result<ByteArray>>()
            storeWithQueuedMain.get("acct-main-cancel", "Prompt") { getResults += it }
            assertEquals(1, queuedMain.size)
            queuedMain.removeFirst().run()
            assertEquals(2, deferredBio.authCallCount)

            val closeLatch = CountDownLatch(1)
            Thread {
                storeWithQueuedMain.close()
                closeLatch.countDown()
            }.start()
            assertTrue(closeLatch.await(5, TimeUnit.SECONDS))
            assertTrue("handle.cancel() must not run directly on caller background thread", cancelThreads.isEmpty())

            val drainedOnMain = CountDownLatch(1)
            mainExecutor.execute {
                while (queuedMain.isNotEmpty()) queuedMain.removeFirst().run()
                drainedOnMain.countDown()
            }
            assertTrue(drainedOnMain.await(5, TimeUnit.SECONDS))
            assertEquals(listOf("synthetic-main-thread"), cancelThreads)
            assertEquals(1, getResults.size)
            assertEquals("cancelled", (getResults.single().exceptionOrNull() as SecureStoreException).code)
        } finally {
            mainExecutor.shutdownNow()
        }
    }

    @Test
    fun discardedPlaintextFromSettledCancelledGetIsImmediatelyZeroized() {
        val realExecutor = Executors.newSingleThreadExecutor()
        val decryptEntered = CountDownLatch(1)
        val allowDecryptReturn = CountDownLatch(1)
        var capturedPlaintext: ByteArray? = null
        val wrappedBackend = object : KeyBackend by keyBackend {
            override fun decryptWithSymmetricKey(
                alias: String,
                iv: ByteArray,
                ciphertext: ByteArray,
                aad: ByteArray?,
            ): ByteArray {
                val plain = keyBackend.decryptWithSymmetricKey(alias, iv, ciphertext, aad)
                capturedPlaintext = plain
                decryptEntered.countDown()
                assertTrue(allowDecryptReturn.await(5, TimeUnit.SECONDS))
                return plain
            }
        }
        val barrierStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = wrappedBackend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = realExecutor,
            mainDispatcher = { block -> block() },
        )
        try {
            val seedLatch = CountDownLatch(1)
            barrierStore.put("acct-wipe-discard", dek("synthetic-wipe-secret"), "deviceUnlocked") {
                seedLatch.countDown()
            }
            assertTrue(seedLatch.await(5, TimeUnit.SECONDS))

            val getResults = mutableListOf<Result<ByteArray>>()
            barrierStore.get("acct-wipe-discard", "") { getResults += it }
            assertTrue(decryptEntered.await(5, TimeUnit.SECONDS))

            barrierStore.close()
            allowDecryptReturn.countDown()
            realExecutor.shutdown()
            assertTrue(realExecutor.awaitTermination(5, TimeUnit.SECONDS))

            assertEquals(1, getResults.size)
            assertEquals("cancelled", (getResults.single().exceptionOrNull() as SecureStoreException).code)
            val plain = requireNotNull(capturedPlaintext)
            assertTrue(plain.isNotEmpty())
            assertTrue("Discarded plaintext ByteArray must be wiped on settle CAS failure", plain.all { it == 0.toByte() })
        } finally {
            allowDecryptReturn.countDown()
            realExecutor.shutdownNow()
        }
    }

    @Test
    fun closeBetweenWorkerSettleAndQueuedMainDeliveryZeroizesPlaintextAndDeliversCancelledOnce() {
        val queuedMain = ArrayDeque<Runnable>()
        var capturedPlaintext: ByteArray? = null
        val wrappedBackend = object : KeyBackend by keyBackend {
            override fun decryptWithSymmetricKey(
                alias: String,
                iv: ByteArray,
                ciphertext: ByteArray,
                aad: ByteArray?,
            ): ByteArray {
                val plain = keyBackend.decryptWithSymmetricKey(alias, iv, ciphertext, aad)
                capturedPlaintext = plain
                return plain
            }
        }
        val queuedMainStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = wrappedBackend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { it.run() },
            mainDispatcher = { block -> queuedMain.addLast(Runnable(block)) },
        )
        queuedMainStore.put("acct-queued-close", dek("synthetic-queued-secret"), "deviceUnlocked") {}
        assertEquals(1, queuedMain.size)
        queuedMain.removeFirst().run()

        val getResults = mutableListOf<Result<ByteArray>>()
        queuedMainStore.get("acct-queued-close", "") { getResults += it }
        assertEquals(1, queuedMain.size)
        assertTrue(getResults.isEmpty())

        queuedMainStore.close()
        while (queuedMain.isNotEmpty()) {
            queuedMain.removeFirst().run()
        }

        assertEquals(1, getResults.size)
        assertTrue(getResults.single().isFailure)
        assertEquals("cancelled", (getResults.single().exceptionOrNull() as SecureStoreException).code)
        val plain = requireNotNull(capturedPlaintext)
        assertTrue(plain.isNotEmpty())
        assertTrue("Queued plaintext must be wiped if store closes before main delivery", plain.all { it == 0.toByte() })
    }

    @Test
    fun entrypointsAfterCloseSettleCancelledOnceAndZeroizePutBytes() {
        val realExecutor = Executors.newSingleThreadExecutor()
        val storeWithRealExecutor = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = realExecutor,
            mainDispatcher = { block -> block() },
        )
        storeWithRealExecutor.close()
        storeWithRealExecutor.close()

        val secret = dek("after-close-secret")
        val putResults = mutableListOf<Result<Unit>>()
        val getResults = mutableListOf<Result<ByteArray>>()
        val deleteResults = mutableListOf<Result<Unit>>()
        val listResults = mutableListOf<Result<List<String>>>()
        val capResults = mutableListOf<Result<String>>()

        storeWithRealExecutor.put("acct-closed", secret, "biometricProtected", "Enroll") { putResults += it }
        storeWithRealExecutor.get("acct-closed", "Prompt") { getResults += it }
        storeWithRealExecutor.delete("acct-closed") { deleteResults += it }
        storeWithRealExecutor.list { listResults += it }
        storeWithRealExecutor.biometricCapability { capResults += it }

        assertTrue(secret.all { it == 0.toByte() })
        assertEquals("cancelled", (putResults.single().exceptionOrNull() as SecureStoreException).code)
        assertEquals("cancelled", (getResults.single().exceptionOrNull() as SecureStoreException).code)
        assertEquals("cancelled", (deleteResults.single().exceptionOrNull() as SecureStoreException).code)
        assertEquals("cancelled", (listResults.single().exceptionOrNull() as SecureStoreException).code)
        assertEquals("cancelled", (capResults.single().exceptionOrNull() as SecureStoreException).code)
    }

    @Test
    fun rejectedExecutionWhileOpenSettlesFailedOnceAcrossAllEntrypointsAndPostAuthResume() {
        val rejectingExecutor = Executor { throw RejectedExecutionException("pool-full") }
        val storeRejecting = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = rejectingExecutor,
            mainDispatcher = { block -> block() },
        )

        val secret = dek("rejected-secret")
        val putResults = mutableListOf<Result<Unit>>()
        val getResults = mutableListOf<Result<ByteArray>>()
        val deleteResults = mutableListOf<Result<Unit>>()
        val listResults = mutableListOf<Result<List<String>>>()
        val capResults = mutableListOf<Result<String>>()

        storeRejecting.put("acct-rej", secret, "deviceUnlocked") { putResults += it }
        storeRejecting.get("acct-rej", "") { getResults += it }
        storeRejecting.delete("acct-rej") { deleteResults += it }
        storeRejecting.list { listResults += it }
        storeRejecting.biometricCapability { capResults += it }

        assertTrue(secret.all { it == 0.toByte() })
        assertEquals("failed", (putResults.single().exceptionOrNull() as SecureStoreException).code)
        assertEquals("failed", (getResults.single().exceptionOrNull() as SecureStoreException).code)
        assertEquals("failed", (deleteResults.single().exceptionOrNull() as SecureStoreException).code)
        assertEquals("failed", (listResults.single().exceptionOrNull() as SecureStoreException).code)
        assertEquals("failed", (capResults.single().exceptionOrNull() as SecureStoreException).code)

        store.put("acct-post-auth-rej", dek("secret"), "biometricProtected", "Enroll") {}
        var submitCount = 0
        val pendingBio = FakeBiometricAuthenticator(deferCallback = true)
        val failOnSecondSubmitStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = pendingBio,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { runnable ->
                submitCount += 1
                if (submitCount >= 2) {
                    throw RejectedExecutionException("shutting-down")
                }
                runnable.run()
            },
            mainDispatcher = { block -> block() },
        )
        val postAuthResults = mutableListOf<Result<ByteArray>>()
        failOnSecondSubmitStore.get("acct-post-auth-rej", "Prompt") { postAuthResults += it }
        pendingBio.deliverDeferredSuccess()
        assertEquals(1, postAuthResults.size)
        assertEquals("failed", (postAuthResults.single().exceptionOrNull() as SecureStoreException).code)
    }

    @Test
    fun writesThinDekRecordWithCanonicalAadAndRejectsTamperedFields() {
        val storeDir = File(tempRoot, "secure_store").apply { mkdirs() }

        val bioAccount = "acct-dek-bio"
        val bioDek = dek("synthetic-dek-bio")
        store.put(bioAccount, bioDek.copyOf(), "biometricProtected", "Enroll") {}
        val bioFile = File(storeDir, sha256Hex(bioAccount) + ".dek")
        assertTrue(bioFile.isFile)
        val bioRaw = bioFile.readBytes()
        assertEquals(AndroidSecureStore.POLICY_BYTE_BIOMETRIC_PROTECTED, bioRaw[0])
        assertFalse(bioRaw.size >= 4 && bioRaw[0] == 0x4B.toByte() && bioRaw[1] == 0x4C.toByte() && bioRaw[2] == 0x53.toByte() && bioRaw[3] == 0x53.toByte())

        val devAccount = "acct-dek-dev"
        val devDek = dek("synthetic-dek-dev")
        store.put(devAccount, devDek.copyOf(), "deviceUnlocked") {}
        val devFile = File(storeDir, sha256Hex(devAccount) + ".dek")
        assertTrue(devFile.isFile)
        val devRaw = devFile.readBytes()
        assertEquals(AndroidSecureStore.POLICY_BYTE_DEVICE_UNLOCKED, devRaw[0])

        val tamperedPolicyByte = devRaw.copyOf().apply { this[0] = 0x7F }
        devFile.writeBytes(tamperedPolicyByte)
        var badPolicyRead: Result<ByteArray>? = null
        store.get(devAccount, "") { badPolicyRead = it }
        assertEquals("failed", (requireNotNull(badPolicyRead).exceptionOrNull() as SecureStoreException).code)
        devFile.writeBytes(devRaw)

        val tamperedDevAccount = devRaw.copyOf().apply { this[5] = 'X'.code.toByte() }
        devFile.writeBytes(tamperedDevAccount)
        var tamperedDevRead: Result<ByteArray>? = null
        store.get(devAccount, "") { tamperedDevRead = it }
        assertEquals("notFound", (requireNotNull(tamperedDevRead).exceptionOrNull() as SecureStoreException).code)
        devFile.writeBytes(devRaw)

        val expectedAad = encodeTestAad(AndroidSecureStore.POLICY_BYTE_DEVICE_UNLOCKED, devAccount)
        val devParts = decodeTestRecordParts(devRaw)
        assertArrayEquals(
            devDek,
            keyBackend.decryptWithSymmetricKey("keeva.v1.dev." + sha256Hex(devAccount), devParts.iv, devParts.wrappedKey, expectedAad),
        )
        try {
            keyBackend.decryptWithSymmetricKey(
                "keeva.v1.dev." + sha256Hex(devAccount),
                devParts.iv,
                devParts.wrappedKey,
                encodeTestAad(AndroidSecureStore.POLICY_BYTE_BIOMETRIC_PROTECTED, devAccount),
            )
            throw AssertionError("expected AEADBadTagException on mismatched policy AAD")
        } catch (_: javax.crypto.AEADBadTagException) {
        }
        try {
            keyBackend.decryptWithSymmetricKey(
                "keeva.v1.dev." + sha256Hex(devAccount),
                devParts.iv,
                devParts.wrappedKey,
                encodeTestAad(AndroidSecureStore.POLICY_BYTE_DEVICE_UNLOCKED, "acct-dek-dev-other"),
            )
            throw AssertionError("expected AEADBadTagException on mismatched account AAD")
        } catch (_: javax.crypto.AEADBadTagException) {
        }

        devFile.writeBytes(
            encodeTestRecord(
                AndroidSecureStore.POLICY_BYTE_DEVICE_UNLOCKED,
                "acct-dek-dev-other",
                devParts.iv,
                devParts.wrappedKey,
            ),
        )
        var swappedAccountRead: Result<ByteArray>? = null
        store.get(devAccount, "") { swappedAccountRead = it }
        assertEquals("notFound", (requireNotNull(swappedAccountRead).exceptionOrNull() as SecureStoreException).code)
        devFile.writeBytes(devRaw)

        val bioParts = decodeTestRecordParts(bioRaw)
        assertEquals(0, bioParts.iv.size)
        assertTrue(bioParts.wrappedKey.isNotEmpty())
        bioFile.writeBytes(
            encodeTestRecord(
                AndroidSecureStore.POLICY_BYTE_DEVICE_UNLOCKED,
                bioAccount,
                bioParts.iv,
                bioParts.wrappedKey,
            ),
        )
        var crossPolicyRead: Result<ByteArray>? = null
        store.get(bioAccount, "Prompt") { crossPolicyRead = it }
        assertEquals("notFound", (requireNotNull(crossPolicyRead).exceptionOrNull() as SecureStoreException).code)
        bioFile.writeBytes(bioRaw)

        var bioOk: Result<ByteArray>? = null
        store.get(bioAccount, "Prompt") { bioOk = it }
        assertArrayEquals(bioDek, requireNotNull(bioOk).getOrThrow())

        var devOk: Result<ByteArray>? = null
        store.get(devAccount, "") { devOk = it }
        assertArrayEquals(devDek, requireNotNull(devOk).getOrThrow())
    }

    @Test
    fun unrecoverableKeyAndEntryExceptionsOnGetFailUnavailableWithCode7WithoutDeletingAlias() {
        val rsaGen = KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }
        val aesGen = KeyGenerator.getInstance("AES").apply { init(256) }
        val aliases = mutableSetOf<String>()
        val certs = mutableMapOf<String, Certificate>()
        val keys = mutableMapOf<String, Key>()
        val deletedAliases = mutableListOf<String>()
        var getKeyError: Throwable? = null

        fun fakeCert(pubKey: PublicKey): Certificate = object : Certificate("X.509") {
            override fun getEncoded(): ByteArray = pubKey.encoded
            override fun verify(key: PublicKey?) = Unit
            override fun verify(key: PublicKey?, sigProvider: String?) = Unit
            override fun toString(): String = "SyntheticCert"
            override fun getPublicKey(): PublicKey = pubKey
        }

        val entryAccess = object : KeyStoreEntryAccess {
            override fun containsAlias(alias: String): Boolean = alias in aliases
            override fun getCertificate(alias: String): Certificate? = certs[alias]
            override fun getKey(alias: String): Key? {
                getKeyError?.let { throw it }
                return keys[alias]
            }

            override fun generateRsaPublicKey(alias: String): PublicKey {
                val pair = rsaGen.generateKeyPair()
                aliases += alias
                certs[alias] = fakeCert(pair.public)
                keys[alias] = pair.private
                return pair.public
            }

            override fun generateDeviceBoundAesKey(alias: String): SecretKey {
                val key = aesGen.generateKey()
                aliases += alias
                keys[alias] = key
                return key
            }

            override fun deleteEntry(alias: String) {
                if (alias in aliases) {
                    deletedAliases += alias
                    aliases -= alias
                    certs -= alias
                    keys -= alias
                }
            }
        }

        val backend = AndroidKeyStoreBackend(entryAccess = entryAccess)
        val formalStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = backend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { it.run() },
            mainDispatcher = { it() },
        )

        val bioSecret = dek("bio-unrec-secret")
        val devSecret = dek("dev-unrec-secret")
        formalStore.put("acct-unrec-bio", bioSecret.copyOf(), "biometricProtected", "Enroll") {}
        formalStore.put("acct-unrec-dev", devSecret.copyOf(), "deviceUnlocked", "") {}
        val authCallsBeforeErrors = biometric.authCallCount

        for (failure in listOf(
            java.security.UnrecoverableKeyException("unrecoverable-key"),
            java.security.UnrecoverableEntryException("unrecoverable-entry"),
        )) {
            getKeyError = failure
            try {
                var bioRes: Result<ByteArray>? = null
                formalStore.get("acct-unrec-bio", "Prompt") { bioRes = it }
                val bioErr = requireNotNull(bioRes).exceptionOrNull() as SecureStoreException
                assertEquals("unavailable", bioErr.code)
                assertEquals(mapOf("domain" to "android_keystore", "code" to 7), bioErr.systemError)

                var devRes: Result<ByteArray>? = null
                formalStore.get("acct-unrec-dev", "") { devRes = it }
                val devErr = requireNotNull(devRes).exceptionOrNull() as SecureStoreException
                assertEquals("unavailable", devErr.code)
                assertEquals(mapOf("domain" to "android_keystore", "code" to 7), devErr.systemError)

                var devPutRes: Result<Unit>? = null
                formalStore.put("acct-unrec-dev", dek("new"), "deviceUnlocked") {
                    devPutRes = it
                }
                val devPutErr = requireNotNull(devPutRes).exceptionOrNull() as SecureStoreException
                assertEquals("unavailable", devPutErr.code)
                assertEquals(mapOf("domain" to "android_keystore", "code" to 7), devPutErr.systemError)
            } finally {
                getKeyError = null
            }
        }

        assertTrue("Aliases must not be deleted on UnrecoverableKey/EntryException", deletedAliases.isEmpty())
        assertEquals(authCallsBeforeErrors, biometric.authCallCount)

        var bioOk: Result<ByteArray>? = null
        formalStore.get("acct-unrec-bio", "Prompt") { bioOk = it }
        assertArrayEquals(bioSecret, requireNotNull(bioOk).getOrThrow())

        var devOk: Result<ByteArray>? = null
        formalStore.get("acct-unrec-dev", "") { devOk = it }
        assertArrayEquals(devSecret, requireNotNull(devOk).getOrThrow())
    }

    @Test
    fun listSkipsCorruptDekFilesAndReadsAccountHeaderBoundedWithoutPayload() {
        store.put("acct-valid-1", dek("secret-1"), "deviceUnlocked") {}
        val storeDir = File(tempRoot, "secure_store")

        val invalidUtf8Header = byteArrayOf(
            AndroidSecureStore.POLICY_BYTE_DEVICE_UNLOCKED,
            0, 0, 0, 2, // len = 2
            0xFF.toByte(), 0xFE.toByte(),
        )
        val corruptUtf8File = File(storeDir, "corrupt-utf8.dek").apply { writeBytes(invalidUtf8Header) }
        var utf8List: Result<List<String>>? = null
        store.list { utf8List = it }
        val utf8Outcome = requireNotNull(utf8List)
        assertTrue(utf8Outcome.isSuccess)
        assertEquals(listOf("acct-valid-1"), utf8Outcome.getOrThrow())
        corruptUtf8File.delete()

        val emptyAccountHeader = byteArrayOf(
            AndroidSecureStore.POLICY_BYTE_DEVICE_UNLOCKED,
            0, 0, 0, 0,
        )
        val emptyAcctFile = File(storeDir, "empty-acct.dek").apply { writeBytes(emptyAccountHeader) }
        var emptyAcctList: Result<List<String>>? = null
        store.list { emptyAcctList = it }
        val emptyAcctOutcome = requireNotNull(emptyAcctList)
        assertTrue(emptyAcctOutcome.isSuccess)
        assertEquals(listOf("acct-valid-1"), emptyAcctOutcome.getOrThrow())
        emptyAcctFile.delete()

        val badPolicyHeader = byteArrayOf(0x09, 0, 0, 0, 1, 'a'.code.toByte())
        val badPolicyFile = File(storeDir, "bad-policy.dek").apply { writeBytes(badPolicyHeader) }
        var badPolicyList: Result<List<String>>? = null
        store.list { badPolicyList = it }
        assertEquals(listOf("acct-valid-1"), requireNotNull(badPolicyList).getOrThrow())
        badPolicyFile.delete()

        val fullRecord = encodeTestRecord(
            policyByte = AndroidSecureStore.POLICY_BYTE_DEVICE_UNLOCKED,
            account = "acct-bounded",
            iv = ByteArray(12),
            wrappedKey = ByteArray(48) { 0x5A },
        )
        val expectedHeaderBytes = 1 + 4 + "acct-bounded".toByteArray(Charsets.UTF_8).size
        var bytesRead = 0
        val guardedStream = object : java.io.InputStream() {
            private var pos = 0
            override fun read(): Int {
                if (pos >= expectedHeaderBytes) {
                    throw AssertionError("readAccountHeader must not read past account header (pos=$pos)")
                }
                bytesRead += 1
                return fullRecord[pos++].toInt() and 0xFF
            }

            override fun read(b: ByteArray, off: Int, len: Int): Int {
                if (pos >= expectedHeaderBytes) {
                    throw AssertionError("readAccountHeader must not read past account header (pos=$pos)")
                }
                val allowed = minOf(len, expectedHeaderBytes - pos)
                System.arraycopy(fullRecord, pos, b, off, allowed)
                pos += allowed
                bytesRead += allowed
                return allowed
            }
        }
        assertEquals("acct-bounded", AndroidSecureStore.readAccountHeader(guardedStream))
        assertEquals(expectedHeaderBytes, bytesRead)
    }

    @Test
    fun trimsPromptRejectsBlankPromptUnavailableAndMapsEmptyAccountToInvalidArgument() {
        val secret = dek("prompt-trim-secret")
        store.put("acct-prompt", secret.copyOf(), "biometricProtected", "  Enroll Trim \n") {}
        assertEquals("Enroll Trim", biometric.lastPrompt)
        val authCallsBeforeGet = biometric.authCallCount
        val decryptInitCallsBeforeGet = keyBackend.rsaDecryptInitCalls

        var wsGet: Result<ByteArray>? = null
        store.get("acct-prompt", "  \t\n  ") { wsGet = it }
        assertEquals("unavailable", (requireNotNull(wsGet).exceptionOrNull() as SecureStoreException).code)
        assertEquals(authCallsBeforeGet, biometric.authCallCount)
        assertEquals(decryptInitCallsBeforeGet, keyBackend.rsaDecryptInitCalls)

        var paddedGet: Result<ByteArray>? = null
        store.get("acct-prompt", "  Verify Identity \n") { paddedGet = it }
        assertArrayEquals(secret, requireNotNull(paddedGet).getOrThrow())
        assertEquals("Verify Identity", biometric.lastPrompt)

        val wipedBytes = dek("wipe-me")
        var emptyPut: Result<Unit>? = null
        store.put("", wipedBytes, "deviceUnlocked") { emptyPut = it }
        assertEquals("invalidArgument", (requireNotNull(emptyPut).exceptionOrNull() as SecureStoreException).code)
        assertTrue(wipedBytes.all { it == 0.toByte() })

        var emptyGet: Result<ByteArray>? = null
        store.get("", "Prompt") { emptyGet = it }
        assertEquals("invalidArgument", (requireNotNull(emptyGet).exceptionOrNull() as SecureStoreException).code)

        var emptyDelete: Result<Unit>? = null
        store.delete("") { emptyDelete = it }
        assertEquals("invalidArgument", (requireNotNull(emptyDelete).exceptionOrNull() as SecureStoreException).code)
    }

    @Test
    fun nonInteractiveGetFailsUnavailableForBiometricEnvelopeWithoutPrompting() {
        val secret = dek("synthetic-bio-secret")
        var putResult: Result<Unit>? = null
        store.put("acct-bio-noninteractive", secret, AndroidSecureStore.POLICY_BIOMETRIC_PROTECTED, "Verify") {
            putResult = it
        }
        assertTrue(requireNotNull(putResult).isSuccess)
        val promptsBefore = biometric.authCallCount

        var getResult: Result<ByteArray>? = null
        store.get("acct-bio-noninteractive", "Verify", interactive = false) {
            getResult = it
        }
        val err = requireNotNull(getResult).exceptionOrNull() as SecureStoreException
        assertEquals("unavailable", err.code)
        assertEquals(promptsBefore, biometric.authCallCount)
    }

    @Test
    fun fastReadListingDoesNotBlockBehindSlowKeygenAndWritesSerializePerAlias() {
        val readPool = Executors.newFixedThreadPool(2)
        val writePool = Executors.newFixedThreadPool(2)
        val slowKeygenEntered = CountDownLatch(1)
        val releaseSlowKeygen = CountDownLatch(1)
        val activeWritesForSameAlias = java.util.concurrent.atomic.AtomicInteger(0)
        val maxConcurrentSameAlias = java.util.concurrent.atomic.AtomicInteger(0)
        val writeOrder = java.util.Collections.synchronizedList(mutableListOf<String>())

        val backend = object : KeyBackend by keyBackend {
            override fun getOrCreateRsaPublicKey(alias: String): PublicKey {
                if (alias.contains(sha256Hex("acct-slow-gen"))) {
                    slowKeygenEntered.countDown()
                    assertTrue(releaseSlowKeygen.await(5, TimeUnit.SECONDS))
                }
                return keyBackend.getOrCreateRsaPublicKey(alias)
            }

            override fun encryptWithSymmetricKey(
                alias: String,
                plaintext: ByteArray,
                aad: ByteArray?,
            ): SymmetricCiphertext {
                val concurrency = activeWritesForSameAlias.incrementAndGet()
                maxConcurrentSameAlias.updateAndGet { maxOf(it, concurrency) }
                try {
                    val label = if (plaintext.contentEquals(dek("first-write"))) "first-write" else "second-write"
                    writeOrder += label
                    if (label == "first-write") {
                        Thread.sleep(80)
                    }
                    return keyBackend.encryptWithSymmetricKey(alias, plaintext, aad)
                } finally {
                    activeWritesForSameAlias.decrementAndGet()
                }
            }
        }

        val concurrentStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = backend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = readPool,
            writeExecutor = writePool,
            mainDispatcher = { it() },
        )
        try {
            val seedLatch = CountDownLatch(1)
            concurrentStore.put("acct-existing", dek("seed"), "biometricProtected", "Enroll") {
                seedLatch.countDown()
            }
            assertTrue(seedLatch.await(5, TimeUnit.SECONDS))

            val slowPutLatch = CountDownLatch(1)
            concurrentStore.put("acct-slow-gen", dek("slow"), "biometricProtected", "Enroll") {
                slowPutLatch.countDown()
            }
            assertTrue(slowKeygenEntered.await(5, TimeUnit.SECONDS))

            val listLatch = CountDownLatch(1)
            var listed: List<String>? = null
            concurrentStore.list {
                listed = it.getOrNull()
                listLatch.countDown()
            }
            val capLatch = CountDownLatch(1)
            var cap: String? = null
            concurrentStore.biometricCapability {
                cap = it.getOrNull()
                capLatch.countDown()
            }
            assertTrue("list() must not block behind slow keygen", listLatch.await(2, TimeUnit.SECONDS))
            assertTrue("biometricCapability() must not block behind slow keygen", capLatch.await(2, TimeUnit.SECONDS))
            assertEquals(listOf("acct-existing"), listed)
            assertEquals("fingerprint", cap)

            releaseSlowKeygen.countDown()
            assertTrue(slowPutLatch.await(5, TimeUnit.SECONDS))

            val w1 = CountDownLatch(1)
            val w2 = CountDownLatch(1)
            concurrentStore.put("acct-ordered", dek("first-write"), "deviceUnlocked") {
                w1.countDown()
            }
            concurrentStore.put("acct-ordered", dek("second-write"), "deviceUnlocked") {
                w2.countDown()
            }
            assertTrue(w1.await(5, TimeUnit.SECONDS))
            assertTrue(w2.await(5, TimeUnit.SECONDS))

            assertEquals(1, maxConcurrentSameAlias.get())
            assertEquals(listOf("first-write", "second-write"), writeOrder)
            var finalRead: Result<ByteArray>? = null
            val readLatch = CountDownLatch(1)
            concurrentStore.get("acct-ordered", "") {
                finalRead = it
                readLatch.countDown()
            }
            assertTrue(readLatch.await(5, TimeUnit.SECONDS))
            assertArrayEquals(dek("second-write"), requireNotNull(finalRead).getOrThrow())
        } finally {
            releaseSlowKeygen.countDown()
            concurrentStore.close()
            assertTrue(readPool.isShutdown)
            assertTrue(writePool.isShutdown)
        }
    }

    @Test
    fun putWithBiometryCurrentSetCloseDuringAuthCancelsHandleWipesImmediatelyAndIgnoresLateSuccess() {
        val initialBio = dek("prior-bio-secret")
        store.put("acct-close-put", initialBio.copyOf(), "biometricProtected", "Enroll") {}

        val realExecutor = Executors.newSingleThreadExecutor()
        val pendingBio = FakeBiometricAuthenticator(deferCallback = true)
        val authStarted = CountDownLatch(1)
        val storeWithRealExecutor = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = object : BiometricAuthenticator {
                override fun capability(): String = pendingBio.capability()
                override fun authenticate(
                    prompt: String,
                    negativeButtonText: String,
                    cipher: Cipher,
                    callback: (BiometricAuthResult) -> Unit,
                ): BiometricAuthHandle {
                    val handle = pendingBio.authenticate(prompt, negativeButtonText, cipher, callback)
                    authStarted.countDown()
                    return handle
                }
            },
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = realExecutor,
            mainDispatcher = { block -> block() },
        )
        try {
            val replacement = dek("replacement-before-close")
            val replacementCopy = replacement.copyOf()
            val results = mutableListOf<Result<Unit>>()
            storeWithRealExecutor.put("acct-close-put", replacement, "biometricProtected", "Re-enroll") {
                results += it
            }
            assertTrue(authStarted.await(5, TimeUnit.SECONDS))
            assertTrue("Bytes must stay alive until auth ends", replacement.contentEquals(replacementCopy))

            storeWithRealExecutor.close()
            assertEquals(1, pendingBio.cancelCount)
            assertTrue("Bytes must wipe immediately on close even before callback", replacement.all { it == 0.toByte() })

            pendingBio.deliverDeferredSuccess()
            pendingBio.deliverDeferredFailure("failed")
            assertEquals(1, results.size)
            assertEquals("cancelled", (results.single().exceptionOrNull() as SecureStoreException).code)

            var readBack: Result<ByteArray>? = null
            store.get("acct-close-put", "Verify") { readBack = it }
            assertArrayEquals(initialBio, requireNotNull(readBack).getOrThrow())
        } finally {
            realExecutor.shutdownNow()
        }

        val queuedMain = ArrayDeque<Runnable>()
        val cancelThreads = mutableListOf<String>()
        val mainExecutor = Executors.newSingleThreadExecutor { Thread(it, "synthetic-put-main") }
        val deferredBio = FakeBiometricAuthenticator(
            deferCallback = true,
            onCancel = { cancelThreads += Thread.currentThread().name },
        )
        val queuedStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = deferredBio,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { it.run() },
            mainDispatcher = { block -> queuedMain.addLast(Runnable(block)) },
        )
        try {
            val freshBytes = dek("fresh-queued-close")
            val putResults = mutableListOf<Result<Unit>>()
            queuedStore.put("acct-close-fresh", freshBytes, "biometricProtected", "Enroll") { putResults += it }
            assertEquals(1, queuedMain.size)
            queuedMain.removeFirst().run()
            assertEquals(1, deferredBio.authCallCount)

            val closeLatch = CountDownLatch(1)
            Thread {
                queuedStore.close()
                closeLatch.countDown()
            }.start()
            assertTrue(closeLatch.await(5, TimeUnit.SECONDS))
            assertTrue("Bytes must wipe immediately when close() runs", freshBytes.all { it == 0.toByte() })
            assertTrue(cancelThreads.isEmpty())

            val drained = CountDownLatch(1)
            mainExecutor.execute {
                while (queuedMain.isNotEmpty()) queuedMain.removeFirst().run()
                drained.countDown()
            }
            assertTrue(drained.await(5, TimeUnit.SECONDS))
            assertEquals(listOf("synthetic-put-main"), cancelThreads)
            assertEquals(1, putResults.size)
            assertEquals("cancelled", (putResults.single().exceptionOrNull() as SecureStoreException).code)

            deferredBio.deliverDeferredSuccess()
            var missingGet: Result<ByteArray>? = null
            store.get("acct-close-fresh", "Verify") { missingGet = it }
            assertEquals("notFound", (requireNotNull(missingGet).exceptionOrNull() as SecureStoreException).code)
        } finally {
            mainExecutor.shutdownNow()
        }

        val preLaunchQueue = ArrayDeque<Runnable>()
        val preLaunchBio = FakeBiometricAuthenticator()
        val preLaunchStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = preLaunchBio,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { it.run() },
            mainDispatcher = { block -> preLaunchQueue.addLast(Runnable(block)) },
        )
        val preLaunchBytes = dek("pre-launch-close")
        val preLaunchResults = mutableListOf<Result<Unit>>()
        preLaunchStore.put("acct-pre-launch", preLaunchBytes, "biometricProtected", "Enroll") {
            preLaunchResults += it
        }
        preLaunchStore.close()
        assertTrue(preLaunchBytes.all { it == 0.toByte() })
        while (preLaunchQueue.isNotEmpty()) preLaunchQueue.removeFirst().run()
        assertEquals(0, preLaunchBio.authCallCount)
        assertEquals("cancelled", (preLaunchResults.single().exceptionOrNull() as SecureStoreException).code)
    }

    @Test
    fun putWithBiometryCurrentSetPostAuthExecutorRejectionWipesBytesAndFailsWithoutWriting() {
        var submitCount = 0
        val pendingBio = FakeBiometricAuthenticator(deferCallback = true)
        val rejectingPostAuthStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = pendingBio,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { runnable ->
                submitCount += 1
                if (submitCount >= 2) {
                    throw RejectedExecutionException("shutting-down")
                }
                runnable.run()
            },
            mainDispatcher = { block -> block() },
        )
        val secret = dek("post-auth-rej-put")
        val results = mutableListOf<Result<Unit>>()
        rejectingPostAuthStore.put("acct-put-post-rej", secret, "biometricProtected", "Enroll") { results += it }
        assertTrue(results.isEmpty())
        pendingBio.deliverDeferredSuccess()

        assertEquals(1, results.size)
        assertEquals("failed", (results.single().exceptionOrNull() as SecureStoreException).code)
        assertTrue(secret.all { it == 0.toByte() })

        var listResult: Result<List<String>>? = null
        store.list { listResult = it }
        assertEquals(emptyList<String>(), requireNotNull(listResult).getOrThrow())
    }

    @Test
    fun putWithBiometryCurrentSetPolicyTransitionDeletesDeviceAliasOnlyAfterPublication() {
        val devSecret = dek("device-bound-initial")
        store.put("acct-trans", devSecret.copyOf(), "deviceUnlocked", "") {}
        val devAlias = "keeva.v1.dev." + sha256Hex("acct-trans")

        val failingStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { it.run() },
            mainDispatcher = { it() },
            atomicMover = { _, _ ->
                throw java.nio.file.AtomicMoveNotSupportedException("src", "dst", "unsupported")
            },
        )
        var failedPut: Result<Unit>? = null
        failingStore.put("acct-trans", dek("bio-fail-pub"), "biometricProtected", "Upgrade") {
            failedPut = it
        }
        assertEquals("failed", (requireNotNull(failedPut).exceptionOrNull() as SecureStoreException).code)
        assertFalse(keyBackend.deletedAliases.contains(devAlias))

        var devRead: Result<ByteArray>? = null
        store.get("acct-trans", "") { devRead = it }
        assertArrayEquals(devSecret, requireNotNull(devRead).getOrThrow())

        val bioSecret = dek("bio-upgraded")
        var okPut: Result<Unit>? = null
        store.put("acct-trans", bioSecret.copyOf(), "biometricProtected", "Upgrade") { okPut = it }
        assertTrue(requireNotNull(okPut).isSuccess)
        assertTrue(keyBackend.deletedAliases.contains(devAlias))

        var bioRead: Result<ByteArray>? = null
        store.get("acct-trans", "Verify") { bioRead = it }
        assertArrayEquals(bioSecret, requireNotNull(bioRead).getOrThrow())
    }

    @Test
    fun putWithBiometryCurrentSetDoesNotHoldLockAcrossUiWaitAndSerializesFinalWrite() {
        val readPool = Executors.newFixedThreadPool(2)
        val writePool = Executors.newFixedThreadPool(2)
        val pendingBio = FakeBiometricAuthenticator(deferCallback = true)
        val authStarted = CountDownLatch(1)
        val devWriteEntered = CountDownLatch(1)
        val releaseDevWrite = CountDownLatch(1)
        val writeEvents = java.util.Collections.synchronizedList(mutableListOf<String>())

        val wrappedBackend = object : KeyBackend by keyBackend {
            override fun encryptWithSymmetricKey(
                alias: String,
                plaintext: ByteArray,
                aad: ByteArray?,
            ): SymmetricCiphertext {
                if (alias.contains(sha256Hex("acct-ui-lock"))) {
                    writeEvents += "dev-start"
                    devWriteEntered.countDown()
                    assertTrue(releaseDevWrite.await(5, TimeUnit.SECONDS))
                    writeEvents += "dev-end"
                }
                return keyBackend.encryptWithSymmetricKey(alias, plaintext, aad)
            }
        }
        val concurrentStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = wrappedBackend,
            biometricAuthenticator = object : BiometricAuthenticator {
                override fun capability(): String = pendingBio.capability()
                override fun authenticate(
                    prompt: String,
                    negativeButtonText: String,
                    cipher: Cipher,
                    callback: (BiometricAuthResult) -> Unit,
                ): BiometricAuthHandle {
                    val handle = pendingBio.authenticate(prompt, negativeButtonText, cipher, callback)
                    authStarted.countDown()
                    return handle
                }
            },
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = readPool,
            writeExecutor = writePool,
            mainDispatcher = { it() },
            atomicMover = { src, dst ->
                if (dst.fileName.toString().startsWith(sha256Hex("acct-ui-lock"))) {
                    val existing = if (java.nio.file.Files.exists(dst)) {
                        AndroidSecureStore.decodeDekRecord(dst.toFile()).policy
                    } else {
                        "none"
                    }
                    writeEvents += "move-from-$existing"
                }
                SecureStoreDefaults.atomicMover()(src, dst)
            },
        )
        try {
            val bioDone = CountDownLatch(1)
            concurrentStore.put("acct-ui-lock", dek("bio-secret"), "biometricProtected", "Enroll") {
                bioDone.countDown()
            }
            assertTrue(authStarted.await(5, TimeUnit.SECONDS))

            val devDone = CountDownLatch(1)
            concurrentStore.put("acct-ui-lock", dek("dev-secret"), "deviceUnlocked", "") {
                devDone.countDown()
            }
            assertTrue("Alias lock must not be held across UI wait", devWriteEntered.await(2, TimeUnit.SECONDS))

            pendingBio.deliverDeferredSuccess()
            Thread.sleep(60)
            assertEquals(listOf("dev-start"), writeEvents)

            releaseDevWrite.countDown()
            assertTrue(devDone.await(5, TimeUnit.SECONDS))
            assertTrue(bioDone.await(5, TimeUnit.SECONDS))
            assertEquals(listOf("dev-start", "dev-end", "move-from-none", "move-from-deviceUnlocked"), writeEvents)
        } finally {
            releaseDevWrite.countDown()
            concurrentStore.close()
        }
    }

    private fun dek(label: String): ByteArray =
        java.security.MessageDigest.getInstance("SHA-256").digest(label.toByteArray(Charsets.UTF_8))

    private fun encodeTestAad(policyByte: Byte, account: String): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        java.io.DataOutputStream(out).use { dos ->
            dos.writeByte(policyByte.toInt())
            val accountBytes = account.toByteArray(Charsets.UTF_8)
            dos.writeInt(accountBytes.size)
            dos.write(accountBytes)
        }
        return out.toByteArray()
    }

    private data class TestRecordParts(
        val iv: ByteArray,
        val wrappedKey: ByteArray,
    )

    private fun decodeTestRecordParts(raw: ByteArray): TestRecordParts {
        val dis = java.io.DataInputStream(java.io.ByteArrayInputStream(raw))
        dis.readUnsignedByte()
        fun readChunk(): ByteArray {
            val len = dis.readInt()
            return ByteArray(len).also { dis.readFully(it) }
        }
        readChunk()
        return TestRecordParts(iv = readChunk(), wrappedKey = readChunk())
    }

    private fun encodeTestRecord(
        policyByte: Byte,
        account: String,
        iv: ByteArray,
        wrappedKey: ByteArray,
    ): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        java.io.DataOutputStream(out).use { dos ->
            dos.writeByte(policyByte.toInt())
            for (chunk in listOf(
                account.toByteArray(Charsets.UTF_8),
                iv,
                wrappedKey,
            )) {
                dos.writeInt(chunk.size)
                dos.write(chunk)
            }
        }
        return out.toByteArray()
    }

    private fun sha256Hex(value: String): String {
        val digest = java.security.MessageDigest.getInstance("SHA-256")
            .digest(value.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }

    private class FakeKeyBackend : KeyBackend {
        private val rsaKeys = mutableMapOf<String, KeyPair>()
        private val aesKeys = mutableMapOf<String, SecretKey>()
        private val invalidatedAliases = mutableSetOf<String>()
        val deletedAliases = mutableListOf<String>()
        var rsaDecryptInitCalls = 0
        var symmetricDecryptCalls = 0
        var requireDeviceAuthForSymmetric = false
        var nextRsaGenerateException: Throwable? = null
        var nextRsaDecryptException: Throwable? = null
        var nextSymmetricEncryptException: Throwable? = null
        var nextSymmetricDecryptException: Throwable? = null

        fun invalidateAllRsaKeys() {
            invalidatedAliases.addAll(rsaKeys.keys)
        }

        override fun getOrCreateRsaPublicKey(alias: String): PublicKey {
            nextRsaGenerateException?.let { throw it }
            if (alias in invalidatedAliases) {
                throw KeyPermanentlyInvalidatedException()
            }
            rsaKeys[alias]?.let { return it.public }
            val generator = KeyPairGenerator.getInstance("RSA")
            generator.initialize(2048)
            val pair = generator.generateKeyPair()
            rsaKeys[alias] = pair
            return pair.public
        }

        override fun createRsaDecryptCipher(alias: String): Cipher {
            rsaDecryptInitCalls += 1
            nextRsaDecryptException?.let { throw it }
            if (alias in invalidatedAliases) {
                throw KeyPermanentlyInvalidatedException()
            }
            val pair = rsaKeys[alias] ?: throw KeyMissingException()
            val cipher = Cipher.getInstance(AndroidKeyStoreBackend.RSA_OAEP_TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, pair.private, AndroidKeyStoreBackend.rsaOaepSpec())
            return cipher
        }

        override fun encryptWithSymmetricKey(
            alias: String,
            plaintext: ByteArray,
            aad: ByteArray?,
        ): SymmetricCiphertext {
            nextSymmetricEncryptException?.let { throw it }
            val key = aesKeys.getOrPut(alias) {
                KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
            }
            val cipher = Cipher.getInstance(AndroidKeyStoreBackend.AES_GCM_TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, key)
            if (aad != null && aad.isNotEmpty()) {
                cipher.updateAAD(aad)
            }
            return SymmetricCiphertext(iv = cipher.iv, ciphertext = cipher.doFinal(plaintext))
        }

        override fun decryptWithSymmetricKey(
            alias: String,
            iv: ByteArray,
            ciphertext: ByteArray,
            aad: ByteArray?,
        ): ByteArray {
            symmetricDecryptCalls += 1
            nextSymmetricDecryptException?.let { throw it }
            if (requireDeviceAuthForSymmetric) {
                throw UserNotAuthenticatedException()
            }
            val key = aesKeys[alias] ?: throw KeyMissingException()
            val cipher = Cipher.getInstance(AndroidKeyStoreBackend.AES_GCM_TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
            if (aad != null && aad.isNotEmpty()) {
                cipher.updateAAD(aad)
            }
            return cipher.doFinal(ciphertext)
        }

        override fun deleteKey(alias: String) {
            rsaKeys.remove(alias)
            aesKeys.remove(alias)
            invalidatedAliases.remove(alias)
            deletedAliases.add(alias)
        }
    }

    private sealed interface FakeAuthOutcome {
        data object Succeed : FakeAuthOutcome
        data class Fail(
            val code: String,
            val systemError: Map<String, Any>? = null,
        ) : FakeAuthOutcome
        data object Defer : FakeAuthOutcome
    }

    private class FakeBiometricAuthenticator(
        private val deferCallback: Boolean = false,
        private val onCancel: () -> Unit = {},
    ) : BiometricAuthenticator {
        var capabilityResult = "fingerprint"
        var nextCapabilityException: Throwable? = null
        var authCallCount = 0
        var cancelCount = 0
        var lastPrompt: String? = null
        var lastNegativeButtonText: String? = null
        var lastCipher: Cipher? = null
        var nextFailureCode: String? = null
        var nextFailureSystemError: Map<String, Any>? = null
        private val queuedOutcomes = ArrayDeque<FakeAuthOutcome>()
        private var pendingCipher: Cipher? = null
        private var pendingCallback: ((BiometricAuthResult) -> Unit)? = null

        fun enqueueSuccess() {
            queuedOutcomes.addLast(FakeAuthOutcome.Succeed)
        }

        fun enqueueFailure(code: String, systemError: Map<String, Any>? = null) {
            queuedOutcomes.addLast(FakeAuthOutcome.Fail(code, systemError))
        }

        fun enqueueDeferred() {
            queuedOutcomes.addLast(FakeAuthOutcome.Defer)
        }

        override fun capability(): String {
            nextCapabilityException?.let { throw it }
            return capabilityResult
        }

        override fun authenticate(
            prompt: String,
            negativeButtonText: String,
            cipher: Cipher,
            callback: (BiometricAuthResult) -> Unit,
        ): BiometricAuthHandle {
            authCallCount += 1
            lastPrompt = prompt
            lastNegativeButtonText = negativeButtonText
            lastCipher = cipher
            val step = queuedOutcomes.removeFirstOrNull()
            val isDeferred = when (step) {
                is FakeAuthOutcome.Defer -> true
                is FakeAuthOutcome.Succeed, is FakeAuthOutcome.Fail -> false
                null -> deferCallback
            }
            if (isDeferred) {
                pendingCipher = cipher
                pendingCallback = callback
                return BiometricAuthHandle {
                    cancelCount += 1
                    onCancel()
                }
            }
            when (step) {
                is FakeAuthOutcome.Fail -> callback(BiometricAuthResult.Failed(step.code, step.systemError))
                is FakeAuthOutcome.Succeed -> callback(BiometricAuthResult.Succeeded(cipher))
                else -> {
                    val failure = nextFailureCode
                    val systemError = nextFailureSystemError
                    nextFailureCode = null
                    nextFailureSystemError = null
                    if (failure != null) {
                        callback(BiometricAuthResult.Failed(failure, systemError))
                    } else {
                        callback(BiometricAuthResult.Succeeded(cipher))
                    }
                }
            }
            return BiometricAuthHandle {
                cancelCount += 1
                onCancel()
            }
        }

        fun deliverDeferredSuccess() {
            val cb = pendingCallback ?: return
            val cipher = pendingCipher ?: return
            cb(BiometricAuthResult.Succeeded(cipher))
        }

        fun deliverDeferredFailure(code: String) {
            val cb = pendingCallback ?: return
            cb(BiometricAuthResult.Failed(code))
        }
    }

    @Test
    fun deliverOnMainFalseCompletesDirectlyOnWorkerThreadWithoutMainDispatcher() {
        val worker = Executors.newSingleThreadExecutor { r -> Thread(r, "test-store-worker") }
        val mainCalls = java.util.concurrent.atomic.AtomicInteger(0)
        val callbackThread = java.util.concurrent.atomic.AtomicReference<String?>()
        val directStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = keyBackend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = worker,
            mainDispatcher = { block ->
                mainCalls.incrementAndGet()
                block()
            },
            deliverOnMain = false,
        )
        try {
            val putDone = CountDownLatch(1)
            val expected = dek("worker-delivery")
            directStore.put("acct-worker", expected.copyOf(), "deviceUnlocked") {
                callbackThread.set(Thread.currentThread().name)
                putDone.countDown()
            }
            assertTrue(putDone.await(5, TimeUnit.SECONDS))
            assertEquals("test-store-worker", callbackThread.get())
            assertEquals(0, mainCalls.get())

            val getDone = CountDownLatch(1)
            var got: ByteArray? = null
            directStore.get("acct-worker", "") { result ->
                callbackThread.set(Thread.currentThread().name)
                got = result.getOrNull()
                getDone.countDown()
            }
            assertTrue(getDone.await(5, TimeUnit.SECONDS))
            assertEquals("test-store-worker", callbackThread.get())
            assertArrayEquals(expected, got)
            assertEquals(0, mainCalls.get())
        } finally {
            worker.shutdownNow()
        }
    }

    @Test
    fun deviceBoundAesKeyOmitsUnlockedDeviceRequiredWhileBiometricKeyRequiresStrongAuth() {
        val appDir = File(requireNotNull(System.getProperty("user.dir")))
        val source = File(
            appDir,
            "src/main/kotlin/tech/taicheng/keeva/AndroidKeystoreCrypto.kt",
        ).readText()
        val devKeyStart = source.indexOf("override fun generateDeviceBoundAesKey(")
        val devKeyEnd = source.indexOf("override fun deleteEntry(", startIndex = devKeyStart)
        assertTrue(devKeyStart >= 0 && devKeyEnd > devKeyStart)
        val devKeyBody = source.substring(devKeyStart, devKeyEnd)
            .lineSequence()
            .filterNot { it.trimStart().startsWith("//") }
            .joinToString("\n")
        assertFalse(devKeyBody.contains("setUnlockedDeviceRequired"))
        assertTrue(devKeyBody.contains("BLOCK_MODE_GCM"))
        assertTrue(devKeyBody.contains("ENCRYPTION_PADDING_NONE"))

        val rsaKeyStart = source.indexOf("override fun generateRsaPublicKey(")
        assertTrue(rsaKeyStart >= 0 && devKeyStart > rsaKeyStart)
        val rsaKeyBody = source.substring(rsaKeyStart, devKeyStart)
        assertTrue(rsaKeyBody.contains("setUserAuthenticationRequired(true)"))
        assertTrue(rsaKeyBody.contains("AUTH_BIOMETRIC_STRONG"))
    }

    @Test
    fun encryptWithSymmetricKeyRecoversLegacyUnusableKeyCleansOrphanAndPreservesAliasOnTransientFailure() {
        val aesGen = KeyGenerator.getInstance("AES").apply { init(256) }
        val aliases = mutableSetOf<String>()
        val keys = mutableMapOf<String, Key>()
        val deletedAliases = mutableListOf<String>()
        val generatedAliases = mutableListOf<String>()
        var encryptHook: ((SecretKey) -> Cipher)? = null
        val defaultEncryptFactory = AndroidKeyStoreBackend.defaultSymmetricEncryptCipherFactory()

        val entryAccess = object : KeyStoreEntryAccess {
            override fun containsAlias(alias: String): Boolean = alias in aliases
            override fun getCertificate(alias: String): Certificate? = null
            override fun getKey(alias: String): Key? = keys[alias]
            override fun generateRsaPublicKey(alias: String): PublicKey =
                throw UnsupportedOperationException()

            override fun generateDeviceBoundAesKey(alias: String): SecretKey {
                generatedAliases += alias
                val key = aesGen.generateKey()
                aliases += alias
                keys[alias] = key
                return key
            }

            override fun deleteEntry(alias: String) {
                if (alias in aliases) {
                    deletedAliases += alias
                    aliases -= alias
                    keys -= alias
                }
            }
        }

        val backend = AndroidKeyStoreBackend(
            entryAccess = entryAccess,
            symmetricEncryptCipherFactory = { key ->
                encryptHook?.invoke(key) ?: defaultEncryptFactory(key)
            },
        )
        val plaintext = dek("synthetic-dek-value")
        val aad = "synthetic-aad".encodeToByteArray()

        // Case 1 & 2: existing key fails with UserNotAuthenticatedException (direct or wrapped) or
        // KeyPermanentlyInvalidatedException -> delete old alias, generate fresh key, succeed.
        for (legacyFailure in listOf(
            UserNotAuthenticatedException(),
            ProviderException("wrapped-auth", UserNotAuthenticatedException()),
            KeyPermanentlyInvalidatedException(),
        )) {
            val alias = "keeva.v1.dev.legacy-${legacyFailure::class.simpleName}"
            val oldKey = aesGen.generateKey()
            aliases += alias
            keys[alias] = oldKey
            val deletedBefore = deletedAliases.size
            val generatedBefore = generatedAliases.size

            encryptHook = { key ->
                if (key === oldKey) {
                    throw legacyFailure
                }
                defaultEncryptFactory(key)
            }
            val encrypted = backend.encryptWithSymmetricKey(alias, plaintext, aad)
            assertEquals(deletedBefore + 1, deletedAliases.size)
            assertEquals(alias, deletedAliases.last())
            assertEquals(generatedBefore + 1, generatedAliases.size)
            val decrypted = backend.decryptWithSymmetricKey(alias, encrypted.iv, encrypted.ciphertext, aad)
            assertArrayEquals(plaintext, decrypted)
        }

        // Case 3: newly generated key fails on ENCRYPT_MODE init -> orphan alias is deleted.
        val orphanAlias = "keeva.v1.dev.orphan"
        encryptHook = { throw ProviderException("fresh-init-failed") }
        val orphanError = runCatching {
            backend.encryptWithSymmetricKey(orphanAlias, plaintext, aad)
        }.exceptionOrNull()
        assertTrue(orphanError is ProviderException)
        assertFalse(orphanAlias in aliases)
        assertFalse(orphanAlias in keys)
        assertTrue(orphanAlias in generatedAliases)
        assertTrue(orphanAlias in deletedAliases)

        // Case 4: existing key fails with transient ProviderException or KeyStoreException ->
        // alias is preserved and exception propagates.
        val stableAlias = "keeva.v1.dev.stable"
        val stableKey = aesGen.generateKey()
        aliases += stableAlias
        keys[stableAlias] = stableKey
        for (transientFailure in listOf(
            ProviderException("transient-provider"),
            KeyStoreException("transient-keystore"),
        )) {
            val deletedBefore = deletedAliases.size
            val generatedBefore = generatedAliases.size
            encryptHook = { throw transientFailure }
            val thrown = runCatching {
                backend.encryptWithSymmetricKey(stableAlias, plaintext, aad)
            }.exceptionOrNull()
            assertTrue(transientFailure::class.java.isInstance(thrown))
            assertEquals(deletedBefore, deletedAliases.size)
            assertEquals(generatedBefore, generatedAliases.size)
            assertTrue(stableAlias in aliases)
            assertTrue(keys[stableAlias] === stableKey)
        }
    }

    @Test
    fun freshPutSkipsOppositeKeyCleanupAndPostCommitCleanupFailureDoesNotFailPut() {
        val freshSecret = dek("fresh-dev-secret")
        var freshRes: Result<Unit>? = null
        store.put("acct-fresh-dev", freshSecret.copyOf(), "deviceUnlocked", "") { freshRes = it }
        assertTrue(requireNotNull(freshRes).isSuccess)
        assertTrue(keyBackend.deletedAliases.isEmpty())

        val throwingDeleteBackend = object : KeyBackend by keyBackend {
            val attemptedDeletes = mutableListOf<String>()
            override fun deleteKey(alias: String) {
                attemptedDeletes += alias
                throw ProviderException("cleanup-transient-failure")
            }
        }
        val resilientStore = AndroidSecureStore(
            storageRootProvider = { tempRoot },
            keyBackend = throwingDeleteBackend,
            biometricAuthenticator = biometric,
            negativeButtonText = "Synthetic Cancel",
            workerExecutor = Executor { it.run() },
            mainDispatcher = { it() },
        )

        var bioSeedRes: Result<Unit>? = null
        resilientStore.put("acct-downgrade", dek("bio-seed"), "biometricProtected", "Enroll") {
            bioSeedRes = it
        }
        assertTrue(requireNotNull(bioSeedRes).isSuccess)
        assertTrue(throwingDeleteBackend.attemptedDeletes.isEmpty())

        val downgraded = dek("dev-downgraded")
        var downgradeRes: Result<Unit>? = null
        resilientStore.put("acct-downgrade", downgraded.copyOf(), "deviceUnlocked", "") {
            downgradeRes = it
        }
        assertTrue(requireNotNull(downgradeRes).isSuccess)
        assertEquals(
            listOf("keeva.v1.bio." + sha256Hex("acct-downgrade")),
            throwingDeleteBackend.attemptedDeletes,
        )

        var readBack: Result<ByteArray>? = null
        resilientStore.get("acct-downgrade", "") { readBack = it }
        assertArrayEquals(downgraded, requireNotNull(readBack).getOrThrow())
    }
}
