package tech.taicheng.keeva

import android.content.Context
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.UserNotAuthenticatedException
import android.util.Log
import androidx.fragment.app.FragmentActivity
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.EOFException
import java.io.File
import java.io.FileInputStream
import java.io.FileNotFoundException
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import java.nio.file.NoSuchFileException
import java.nio.file.Path
import java.security.GeneralSecurityException
import java.security.MessageDigest
import java.security.ProviderException
import java.security.PublicKey
import java.util.UUID
import java.util.concurrent.Executor
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher

internal class AndroidSecureStore internal constructor(
    private val storageRootProvider: () -> File,
    private val keyBackend: KeyBackend,
    private val biometricAuthenticator: BiometricAuthenticator,
    private val negativeButtonText: String,
    workerExecutor: Executor = SecureStoreDefaults.readExecutor(),
    writeExecutor: Executor = workerExecutor,
    private val mainDispatcher: (() -> Unit) -> Unit = SecureStoreDefaults.mainDispatcher(),
    private val atomicMover: (Path, Path) -> Unit = SecureStoreDefaults.atomicMover(),
    deliverOnMain: Boolean = true,
) : SecureStorePort {
    constructor(
        context: Context,
        activityProvider: () -> FragmentActivity?,
        supportDirProvider: () -> File,
    ) : this(
        storageRootProvider = supportDirProvider,
        keyBackend = AndroidKeyStoreBackend(),
        biometricAuthenticator = AndroidBiometricAuthenticator(
            context = context.applicationContext,
            activityProvider = activityProvider,
        ),
        negativeButtonText = context.applicationContext.getString(R.string.secure_store_cancel),
        workerExecutor = SecureStoreDefaults.readExecutor(),
        writeExecutor = SecureStoreDefaults.writeExecutor(),
        deliverOnMain = false,
    )

    private val runner = SecureStoreOperationRunner(
        readExecutor = workerExecutor,
        writeExecutor = writeExecutor,
        mainDispatcher = mainDispatcher,
        deliverOnMain = deliverOnMain,
    )

    override fun put(
        account: String,
        bytes: ByteArray,
        policy: String,
        prompt: String,
        callback: (Result<Unit>) -> Unit,
    ) {
        val secret = SecretBuffer(bytes)
        runner.submit(
            callback = callback,
            aliasKey = writeOrderKey(account),
            onAbandoned = { secret.wipeNow() },
        ) { op ->
            try {
                startPut(account, policy, prompt, secret, op)
            } catch (t: SecureStoreException) {
                secret.wipeNow()
                op.settle(Result.failure(t))
            } catch (t: Throwable) {
                secret.wipeNow()
                op.settle(Result.failure(mapUnexpectedFailure(t)))
            }
        }
    }

    private fun needsOppositeKeyCleanup(account: String, newPolicy: String): Boolean {
        val file = dekFile(account)
        if (!file.exists()) return false
        return runCatching { decodeDekRecord(file).policy }.getOrNull() != newPolicy
    }

    private fun startPut(
        account: String,
        policy: String,
        prompt: String,
        secret: SecretBuffer,
        op: SecureStoreOperationRunner.PendingOperation<Unit>,
    ) {
        if (account.isEmpty() || secret.size != DEK_BYTES) {
            throw SecureStoreException("invalidArgument")
        }
        when (policy) {
            POLICY_BIOMETRIC_PROTECTED -> startBiometricPut(account, policy, prompt, secret, op)
            POLICY_DEVICE_UNLOCKED -> {
                val policyChanged = needsOppositeKeyCleanup(account, policy)
                putDeviceUnlocked(account, policyChanged, secret, op)
            }
            else -> throw SecureStoreException("unavailable")
        }
    }

    private fun startBiometricPut(
        account: String,
        policy: String,
        prompt: String,
        secret: SecretBuffer,
        op: SecureStoreOperationRunner.PendingOperation<Unit>,
    ) {
        val trimmedPrompt = validateBiometricPrompt(prompt)
        val policyChanged = needsOppositeKeyCleanup(account, policy)
        val prepared = prepareBiometricKey(bioAlias(account))
        if (runner.isClosed || op.isSettled()) {
            secret.wipeNow()
            op.settleCancelled()
            return
        }
        mainDispatcher {
            launchBiometricAuth(
                prompt = trimmedPrompt,
                cipher = prepared.cipher,
                op = op,
                onAborted = { secret.wipeNow() },
            ) {
                runner.executeWorker(
                    op = op,
                    aliasKey = writeOrderKey(account),
                    onAbandoned = { secret.wipeNow() },
                ) {
                    completeBiometricPut(
                        account = account,
                        policy = policy,
                        policyChanged = policyChanged,
                        publicKey = prepared.publicKey,
                        secret = secret,
                        op = op,
                    )
                }
            }
        }
    }

    private fun prepareBiometricKey(alias: String): PreparedBiometricKey = try {
        createBiometricKeyAndCipher(alias)
    } catch (_: KeyPermanentlyInvalidatedException) {
        try {
            keyBackend.deleteKey(alias)
            createBiometricKeyAndCipher(alias)
        } catch (e: ProviderException) {
            throw SecureStoreException("unavailable", keystoreSystemError(e))
        } catch (e: GeneralSecurityException) {
            throw SecureStoreException("unavailable", keystoreSystemError(e))
        }
    } catch (e: ProviderException) {
        throw SecureStoreException("unavailable", keystoreSystemError(e))
    } catch (e: GeneralSecurityException) {
        throw SecureStoreException("unavailable", keystoreSystemError(e))
    }

    private fun createBiometricKeyAndCipher(alias: String): PreparedBiometricKey {
        val publicKey = keyBackend.getOrCreateRsaPublicKey(alias)
        val cipher = keyBackend.createRsaDecryptCipher(alias)
        return PreparedBiometricKey(publicKey = publicKey, cipher = cipher)
    }

    private fun completeBiometricPut(
        account: String,
        policy: String,
        policyChanged: Boolean,
        publicKey: PublicKey,
        secret: SecretBuffer,
        op: SecureStoreOperationRunner.PendingOperation<Unit>,
    ) {
        try {
            if (runner.isClosed || op.isSettled()) {
                secret.wipeNow()
                op.settleCancelled()
                return
            }
            val plaintext = secret.acquireForCrypto(runner, op)
            if (plaintext == null) {
                op.settleCancelled()
                return
            }
            val encoded = try {
                val wrappedKey = AndroidKeyStoreBackend.rsaEncrypt(publicKey, plaintext)
                encodeDekRecord(
                    policyByte = POLICY_BYTE_BIOMETRIC_PROTECTED,
                    account = account,
                    iv = ByteArray(0),
                    wrappedKey = wrappedKey,
                )
            } finally {
                secret.releaseAfterCrypto()
            }
            if (runner.isClosed || op.isSettled()) {
                op.settleCancelled()
                return
            }
            writeAtomically(dekFile(account), encoded, atomicMover)
            if (policyChanged) {
                runCatching { keyBackend.deleteKey(deviceAlias(account)) }
            }
            op.settle(Result.success(Unit))
        } catch (t: SecureStoreException) {
            secret.wipeNow()
            op.settle(Result.failure(t))
        } catch (t: Throwable) {
            secret.wipeNow()
            op.settle(Result.failure(mapUnexpectedFailure(t)))
        }
    }

    private fun putDeviceUnlocked(
        account: String,
        policyChanged: Boolean,
        secret: SecretBuffer,
        op: SecureStoreOperationRunner.PendingOperation<Unit>,
    ) {
        val plaintext = secret.acquireForCrypto(runner, op)
        if (plaintext == null) {
            op.settleCancelled()
            return
        }
        val aad = buildRecordAad(POLICY_BYTE_DEVICE_UNLOCKED, account)
        val encrypted = try {
            keyBackend.encryptWithSymmetricKey(deviceAlias(account), plaintext, aad)
        } catch (e: Throwable) {
            throw mapKeyAccessFailure(e)
        } finally {
            secret.releaseAfterCrypto()
        }
        if (runner.isClosed || op.isSettled()) {
            op.settleCancelled()
            return
        }
        val encoded = encodeDekRecord(
            policyByte = POLICY_BYTE_DEVICE_UNLOCKED,
            account = account,
            iv = encrypted.iv,
            wrappedKey = encrypted.ciphertext,
        )
        writeAtomically(dekFile(account), encoded, atomicMover)
        if (policyChanged) {
            runCatching { keyBackend.deleteKey(bioAlias(account)) }
        }
        op.settle(Result.success(Unit))
    }

    override fun get(
        account: String,
        prompt: String,
        interactive: Boolean,
        callback: (Result<ByteArray>) -> Unit,
    ) {
        runner.submit(callback = callback) { op ->
            try {
                getSync(account, prompt, interactive, op)
            } catch (t: SecureStoreException) {
                op.settle(Result.failure(t))
            } catch (t: Throwable) {
                op.settle(Result.failure(mapUnexpectedFailure(t)))
            }
        }
    }

    private fun getSync(
        account: String,
        prompt: String,
        interactive: Boolean,
        op: SecureStoreOperationRunner.PendingOperation<ByteArray>,
    ) {
        if (account.isEmpty()) {
            op.settle(Result.failure(SecureStoreException("invalidArgument")))
            return
        }
        val file = dekFile(account)
        if (!file.isFile) {
            op.settle(Result.failure(SecureStoreException("notFound")))
            return
        }
        val record = decodeDekRecord(file)
        if (record.account != account) {
            op.settle(Result.failure(SecureStoreException("notFound")))
            return
        }
        when (record.policy) {
            POLICY_BIOMETRIC_PROTECTED -> {
                if (!interactive) {
                    op.settle(Result.failure(SecureStoreException("unavailable")))
                } else {
                    startBiometricGet(account, prompt, file, record, op)
                }
            }
            POLICY_DEVICE_UNLOCKED -> op.settle(decryptDeviceUnlocked(account, file, record))
            else -> op.settle(Result.failure(SecureStoreException("unavailable")))
        }
    }

    private fun validateBiometricPrompt(prompt: String): String {
        val trimmedPrompt = prompt.trim()
        if (trimmedPrompt.isEmpty()) {
            throw SecureStoreException("unavailable")
        }
        if (negativeButtonText.isBlank()) {
            throw SecureStoreException("failed")
        }
        return trimmedPrompt
    }

    private fun startBiometricGet(
        account: String,
        prompt: String,
        file: File,
        record: DekRecord,
        op: SecureStoreOperationRunner.PendingOperation<ByteArray>,
    ) {
        val trimmedPrompt = validateBiometricPrompt(prompt)
        val cipher = try {
            keyBackend.createRsaDecryptCipher(bioAlias(account))
        } catch (e: KeyPermanentlyInvalidatedException) {
            purgeAccount(account, file)
            op.settle(Result.failure(SecureStoreException("notFound", keystoreSystemError(e))))
            return
        } catch (e: KeyMissingException) {
            op.settle(handleMissingKeyFile(file, e))
            return
        } catch (e: Throwable) {
            op.settle(Result.failure(mapKeyAccessFailure(e)))
            return
        }
        mainDispatcher {
            launchBiometricAuth(
                prompt = trimmedPrompt,
                cipher = cipher,
                op = op,
            ) { authedCipher ->
                runner.executeWorker(op) {
                    op.settle(decryptBiometricDek(account, file, record, authedCipher))
                }
            }
        }
    }

    private fun <T> launchBiometricAuth(
        prompt: String,
        cipher: Cipher,
        op: SecureStoreOperationRunner.PendingOperation<T>,
        onAborted: () -> Unit = {},
        onSucceeded: (Cipher) -> Unit,
    ) {
        if (runner.isClosed || op.isSettled()) {
            onAborted()
            op.settleCancelled()
            return
        }
        val authCompleted = AtomicBoolean(false)
        val handle = try {
            biometricAuthenticator.authenticate(
                prompt = prompt,
                negativeButtonText = negativeButtonText,
                cipher = cipher,
            ) { authResult ->
                authCompleted.set(true)
                op.detachBiometricHandle()
                if (runner.isClosed || op.isSettled()) {
                    onAborted()
                    op.settleCancelled()
                    return@authenticate
                }
                when (authResult) {
                    is BiometricAuthResult.Failed -> {
                        onAborted()
                        op.settle(
                            Result.failure(SecureStoreException(authResult.code, authResult.systemError)),
                        )
                    }
                    is BiometricAuthResult.Succeeded -> onSucceeded(authResult.cipher)
                }
            }
        } catch (t: Throwable) {
            onAborted()
            op.settle(Result.failure(mapUnexpectedFailure(t)))
            return
        }
        if (!authCompleted.get()) {
            op.setBiometricHandle(handle)
        }
    }

    private data class PreparedBiometricKey(
        val publicKey: PublicKey,
        val cipher: Cipher,
    )

    private class SecretBuffer(private val bytes: ByteArray) {
        private enum class State {
            ALIVE,
            IN_USE,
            WIPED,
        }

        private val lock = Any()
        private var state = State.ALIVE
        val size: Int
            get() = bytes.size

        fun wipeNow() {
            synchronized(lock) {
                if (state == State.ALIVE) {
                    bytes.fill(0)
                    state = State.WIPED
                }
            }
        }

        fun acquireForCrypto(
            runner: SecureStoreOperationRunner,
            op: SecureStoreOperationRunner.PendingOperation<*>,
        ): ByteArray? {
            synchronized(lock) {
                if (runner.isClosed || op.isSettled() || state != State.ALIVE) {
                    if (state == State.ALIVE) {
                        bytes.fill(0)
                        state = State.WIPED
                    }
                    return null
                }
                state = State.IN_USE
                return bytes
            }
        }

        fun releaseAfterCrypto() {
            synchronized(lock) {
                if (state != State.WIPED) {
                    bytes.fill(0)
                    state = State.WIPED
                }
            }
        }
    }

    private fun decryptDeviceUnlocked(
        account: String,
        file: File,
        record: DekRecord,
    ): Result<ByteArray> = try {
        val dek = keyBackend.decryptWithSymmetricKey(
            alias = deviceAlias(account),
            iv = record.iv,
            ciphertext = record.wrappedKey,
            aad = buildRecordAad(record.policyByte, record.account),
        )
        if (dek.size != DEK_BYTES) {
            dek.fill(0)
            Result.failure(SecureStoreException("failed"))
        } else {
            Result.success(dek)
        }
    } catch (e: KeyPermanentlyInvalidatedException) {
        purgeAccount(account, file)
        Result.failure(SecureStoreException("notFound", keystoreSystemError(e)))
    } catch (e: KeyMissingException) {
        handleMissingKeyFile(file, e)
    } catch (e: Throwable) {
        Result.failure(mapKeyAccessFailure(e))
    }

    private fun handleMissingKeyFile(file: File, error: KeyMissingException): Result<ByteArray> =
        if (file.exists() && !file.delete()) {
            Result.failure(SecureStoreException("failed"))
        } else {
            Result.failure(SecureStoreException("notFound", keystoreSystemError(error)))
        }

    private fun decryptBiometricDek(
        account: String,
        file: File,
        record: DekRecord,
        rsaCipher: Cipher,
    ): Result<ByteArray> = try {
        val dek = AndroidKeyStoreBackend.rsaDecrypt(rsaCipher, record.wrappedKey)
        if (dek.size != DEK_BYTES) {
            dek.fill(0)
            Result.failure(SecureStoreException("failed"))
        } else {
            Result.success(dek)
        }
    } catch (e: KeyPermanentlyInvalidatedException) {
        runCatching { purgeAccount(account, file) }
        Result.failure(SecureStoreException("notFound", keystoreSystemError(e)))
    } catch (e: UserNotAuthenticatedException) {
        Result.failure(SecureStoreException("unavailable", keystoreSystemError(e)))
    } catch (t: SecureStoreException) {
        Result.failure(t)
    } catch (t: Throwable) {
        Result.failure(mapUnexpectedFailure(t))
    }

    override fun delete(account: String, callback: (Result<Unit>) -> Unit) {
        runner.submit(
            callback = callback,
            aliasKey = writeOrderKey(account),
        ) { op ->
            op.settle(
                runStoreCatching {
                    if (account.isEmpty()) throw SecureStoreException("invalidArgument")
                    purgeAccount(account, dekFile(account))
                },
            )
        }
    }

    override fun list(callback: (Result<List<String>>) -> Unit) {
        runner.submit(callback = callback) { op ->
            op.settle(runStoreCatching { listAccounts(storeDir()) })
        }
    }

    override fun biometricCapability(callback: (Result<String>) -> Unit) {
        // BiometricManager and PackageManager calls are IPC; keep them off the main thread.
        runner.submit(callback = callback) { op ->
            op.settle(runStoreCatching { biometricAuthenticator.capability() })
        }
    }

    private inline fun <T> runStoreCatching(block: () -> T): Result<T> = try {
        Result.success(block())
    } catch (t: SecureStoreException) {
        Result.failure(t)
    } catch (t: Throwable) {
        Result.failure(mapUnexpectedFailure(t))
    }

    override fun close() {
        runner.close()
    }

    private fun writeOrderKey(account: String): String =
        if (account.isEmpty()) "empty" else sha256Hex(account)

    private fun purgeAccount(account: String, file: File) {
        var failure: Throwable? = null
        for (alias in listOf(bioAlias(account), deviceAlias(account))) {
            try {
                keyBackend.deleteKey(alias)
            } catch (t: Throwable) {
                if (failure == null) failure = t
            }
        }
        if (file.exists() && !file.delete()) {
            if (failure == null) {
                failure = IOException("failed to remove envelope file")
            }
        }
        if (failure != null) {
            throw mapUnexpectedFailure(failure)
        }
    }

    private fun storeDir(): File = File(storageRootProvider(), STORE_SUBDIR)

    private fun dekFile(account: String): File =
        File(storeDir(), sha256Hex(account) + DEK_EXTENSION)

    private fun bioAlias(account: String): String =
        "$KEY_PREFIX_BIO${sha256Hex(account)}"

    private fun deviceAlias(account: String): String =
        "$KEY_PREFIX_DEV${sha256Hex(account)}"

    private fun mapKeyAccessFailure(t: Throwable): SecureStoreException =
        SecureStoreDefaults.mapKeyAccessFailure(t)

    private fun mapUnexpectedFailure(t: Throwable): SecureStoreException =
        SecureStoreDefaults.mapUnexpectedFailure(t)

    internal data class DekRecord(
        val policyByte: Byte,
        val policy: String,
        val account: String,
        val iv: ByteArray,
        val wrappedKey: ByteArray,
    )

    companion object {
        internal const val POLICY_BIOMETRIC_PROTECTED = "biometricProtected"
        internal const val POLICY_DEVICE_UNLOCKED = "deviceUnlocked"
        internal const val DEK_BYTES = 32
        internal const val DEK_EXTENSION = ".dek"
        internal const val POLICY_BYTE_BIOMETRIC_PROTECTED: Byte = 0x01
        internal const val POLICY_BYTE_DEVICE_UNLOCKED: Byte = 0x02
        internal const val DOMAIN_ANDROID_BIOMETRIC = "android_biometric"
        internal const val DOMAIN_ANDROID_KEYSTORE = "android_keystore"
        internal const val KEYSTORE_CODE_INVALID_PARAMETER = 1
        internal const val KEYSTORE_CODE_PROVIDER = 2
        internal const val KEYSTORE_CODE_KEYSTORE = 3
        internal const val KEYSTORE_CODE_PERMANENTLY_INVALIDATED = 4
        internal const val KEYSTORE_CODE_USER_NOT_AUTHENTICATED = 5
        internal const val KEYSTORE_CODE_KEY_MISSING = 6
        internal const val KEYSTORE_CODE_GENERAL_SECURITY = 7
        private const val LOG_TAG = "KeevaSecureStore"
        private const val STORE_SUBDIR = "secure_store"
        private const val KEY_PREFIX_BIO = "keeva.v1.bio."
        private const val KEY_PREFIX_DEV = "keeva.v1.dev."
        private const val MAX_ACCOUNT_BYTES = 64 * 1024
        private const val MAX_DEK_RECORD_BYTES = 128 * 1024
        private const val STREAM_BUFFER_BYTES = 4096

        internal fun policyFromByte(policyByte: Byte): String? = when (policyByte) {
            POLICY_BYTE_BIOMETRIC_PROTECTED -> POLICY_BIOMETRIC_PROTECTED
            POLICY_BYTE_DEVICE_UNLOCKED -> POLICY_DEVICE_UNLOCKED
            else -> null
        }

        internal fun buildRecordAad(policyByte: Byte, account: String): ByteArray {
            val accountBytes = account.toByteArray(Charsets.UTF_8)
            val out = ByteArrayOutputStream(1 + 4 + accountBytes.size)
            DataOutputStream(out).use { dos ->
                dos.writeByte(policyByte.toInt())
                writeChunk(dos, accountBytes)
            }
            return out.toByteArray()
        }

        internal fun encodeDekRecord(
            policyByte: Byte,
            account: String,
            iv: ByteArray,
            wrappedKey: ByteArray,
        ): ByteArray {
            val accountBytes = account.toByteArray(Charsets.UTF_8)
            val out = ByteArrayOutputStream(1 + 12 + accountBytes.size + iv.size + wrappedKey.size)
            DataOutputStream(out).use { dos ->
                dos.writeByte(policyByte.toInt())
                writeChunk(dos, accountBytes)
                writeChunk(dos, iv)
                writeChunk(dos, wrappedKey)
            }
            return out.toByteArray()
        }

        internal fun decodeDekRecord(file: File): DekRecord {
            if (!file.isFile) throw SecureStoreException("failed")
            val fileLen = file.length()
            if (fileLen <= 0L || fileLen > MAX_DEK_RECORD_BYTES) {
                throw SecureStoreException("failed")
            }
            return FileInputStream(file).use { fis ->
                val dis = DataInputStream(BufferedInputStream(fis, STREAM_BUFFER_BYTES))
                try {
                    val policyByte = dis.readUnsignedByte().toByte()
                    val policy = policyFromByte(policyByte) ?: throw SecureStoreException("failed")
                    var remaining = fileLen.toInt() - 1
                    val accountBytes = readBoundedChunk(dis, minOf(remaining, 4 + MAX_ACCOUNT_BYTES))
                    remaining -= 4 + accountBytes.size
                    val account = decodeStrictUtf8(accountBytes)
                    if (account.isEmpty()) throw SecureStoreException("failed")

                    val iv = readBoundedChunk(dis, remaining)
                    remaining -= 4 + iv.size
                    val wrappedKey = readBoundedChunk(dis, remaining)
                    if (dis.read() != -1) throw SecureStoreException("failed")
                    DekRecord(
                        policyByte = policyByte,
                        policy = policy,
                        account = account,
                        iv = iv,
                        wrappedKey = wrappedKey,
                    )
                } catch (_: EOFException) {
                    throw SecureStoreException("failed")
                }
            }
        }

        internal fun listAccounts(dir: File): List<String> {
            if (!dir.exists() || !dir.isDirectory) {
                return emptyList()
            }
            val files = dir.listFiles { file ->
                file.isFile && file.name.endsWith(DEK_EXTENSION)
            } ?: throw IOException("failed to list secure store directory")
            return files.mapNotNull { file ->
                try {
                    readAccountHeader(file)
                } catch (_: NoSuchFileException) {
                    if (file.exists()) {
                        Log.w(LOG_TAG, "Skipping unreadable DEK record")
                    }
                    null
                } catch (_: FileNotFoundException) {
                    if (file.exists()) {
                        Log.w(LOG_TAG, "Skipping unreadable DEK record")
                    }
                    null
                } catch (_: SecureStoreException) {
                    Log.w(LOG_TAG, "Skipping corrupt DEK record")
                    null
                } catch (e: IOException) {
                    if (file.exists()) {
                        Log.w(LOG_TAG, "Skipping unreadable DEK record: ${e.javaClass.simpleName}")
                    }
                    null
                }
            }.sorted()
        }

        internal fun readAccountHeader(file: File): String {
            if (!file.isFile) throw SecureStoreException("failed")
            return FileInputStream(file).use { fis ->
                readAccountHeader(fis)
            }
        }

        internal fun readAccountHeader(
            input: InputStream,
            maxAccountBytes: Int = MAX_ACCOUNT_BYTES,
        ): String {
            val dis = DataInputStream(input)
            val prefix = ByteArray(1 + 4)
            try {
                dis.readFully(prefix)
                if (policyFromByte(prefix[0]) == null) {
                    throw SecureStoreException("failed")
                }
                val accountLen = ((prefix[1].toInt() and 0xFF) shl 24) or
                    ((prefix[2].toInt() and 0xFF) shl 16) or
                    ((prefix[3].toInt() and 0xFF) shl 8) or
                    (prefix[4].toInt() and 0xFF)
                if (accountLen <= 0 || accountLen > maxAccountBytes) {
                    throw SecureStoreException("failed")
                }
                val accountBytes = ByteArray(accountLen)
                dis.readFully(accountBytes)
                val account = decodeStrictUtf8(accountBytes)
                if (account.isEmpty()) throw SecureStoreException("failed")
                return account
            } catch (_: EOFException) {
                throw SecureStoreException("failed")
            }
        }

        private fun writeAtomically(
            target: File,
            data: ByteArray,
            atomicMover: (Path, Path) -> Unit,
        ) {
            val parent = target.parentFile ?: throw IOException("missing parent directory")
            if (!parent.exists() && !parent.mkdirs() && !parent.exists()) {
                throw IOException("cannot create store directory")
            }
            val tmp = File(parent, "${target.name}.${UUID.randomUUID()}.tmp")
            var moved = false
            try {
                FileOutputStream(tmp).use { fos ->
                    fos.write(data)
                    fos.flush()
                    fos.fd.sync()
                }
                atomicMover(tmp.toPath(), target.toPath())
                moved = true
            } finally {
                if (!moved) {
                    tmp.delete()
                }
            }
        }

        private fun writeChunk(dos: DataOutputStream, bytes: ByteArray) {
            dos.writeInt(bytes.size)
            dos.write(bytes)
        }

        private fun readBoundedChunk(dis: DataInputStream, maxBytes: Int): ByteArray {
            if (maxBytes < 4) throw SecureStoreException("failed")
            val len = dis.readInt()
            if (len < 0 || len > maxBytes - 4) {
                throw SecureStoreException("failed")
            }
            val buf = ByteArray(len)
            dis.readFully(buf)
            return buf
        }

        private fun decodeStrictUtf8(bytes: ByteArray): String {
            val decoder = Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
            return try {
                decoder.decode(ByteBuffer.wrap(bytes)).toString()
            } catch (_: CharacterCodingException) {
                throw SecureStoreException("failed")
            }
        }

        internal fun keystoreSystemError(t: Throwable?): Map<String, Any>? =
            AndroidKeyStoreBackend.keystoreSystemError(t)

        internal fun mapUnexpectedSystemError(t: Throwable?): Map<String, Any>? =
            AndroidKeyStoreBackend.mapUnexpectedSystemError(t)

        internal fun sha256Hex(input: String): String {
            val digest = MessageDigest.getInstance("SHA-256")
                .digest(input.toByteArray(Charsets.UTF_8))
            val hex = StringBuilder(digest.size * 2)
            for (b in digest) {
                val value = b.toInt() and 0xff
                hex.append(Character.forDigit(value ushr 4, 16))
                hex.append(Character.forDigit(value and 0x0f, 16))
            }
            return hex.toString()
        }
    }
}
