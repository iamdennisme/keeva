package tech.taicheng.keeva.passkeylab

import android.database.Cursor
import android.database.MatrixCursor
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract.Document
import android.provider.DocumentsContract.Root
import android.provider.DocumentsProvider
import java.io.File

/**
 * Exposes a single read-only synthetic KDBX fixture via SAF so `neg_readonly_vault`
 * can be verified end-to-end on real devices and emulators without external servers.
 */
class ReadOnlyFixtureDocumentsProvider : DocumentsProvider() {
    override fun onCreate(): Boolean = true

    override fun queryRoots(projection: Array<out String>?): Cursor {
        val cols = projection ?: DEFAULT_ROOT_PROJECTION
        val cursor = MatrixCursor(cols)
        cursor.newRow().apply {
            add(Root.COLUMN_ROOT_ID, ROOT_ID)
            add(Root.COLUMN_DOCUMENT_ID, ROOT_DOC_ID)
            add(Root.COLUMN_TITLE, "Passkey Lab (Read-Only)")
            add(Root.COLUMN_SUMMARY, "Synthetic fixture (password: 123456)")
            add(Root.COLUMN_FLAGS, 0)
            add(Root.COLUMN_MIME_TYPES, "application/octet-stream\n*/*")
            add(Root.COLUMN_ICON, android.R.drawable.ic_lock_lock)
        }
        return cursor
    }

    override fun queryDocument(documentId: String, projection: Array<out String>?): Cursor {
        val cols = projection ?: DEFAULT_DOCUMENT_PROJECTION
        val cursor = MatrixCursor(cols)
        when (documentId) {
            ROOT_DOC_ID -> cursor.newRow().apply {
                add(Document.COLUMN_DOCUMENT_ID, ROOT_DOC_ID)
                add(Document.COLUMN_DISPLAY_NAME, "Passkey Lab (Read-Only)")
                add(Document.COLUMN_MIME_TYPE, Document.MIME_TYPE_DIR)
                add(Document.COLUMN_FLAGS, 0)
                add(Document.COLUMN_SIZE, 0L)
                add(Document.COLUMN_LAST_MODIFIED, 0L)
            }
            FIXTURE_DOC_ID -> {
                val file = ensureFixtureFile()
                cursor.newRow().apply {
                    add(Document.COLUMN_DOCUMENT_ID, FIXTURE_DOC_ID)
                    add(Document.COLUMN_DISPLAY_NAME, FIXTURE_DISPLAY_NAME)
                    add(Document.COLUMN_MIME_TYPE, "application/octet-stream")
                    // Explicitly omit FLAG_SUPPORTS_WRITE so SAF reports read-only.
                    add(Document.COLUMN_FLAGS, 0)
                    add(Document.COLUMN_SIZE, file.length())
                    add(Document.COLUMN_LAST_MODIFIED, file.lastModified())
                }
            }
        }
        return cursor
    }

    override fun queryChildDocuments(
        parentDocumentId: String,
        projection: Array<out String>?,
        sortOrder: String?,
    ): Cursor {
        val cols = projection ?: DEFAULT_DOCUMENT_PROJECTION
        val cursor = MatrixCursor(cols)
        if (parentDocumentId == ROOT_DOC_ID) {
            val file = ensureFixtureFile()
            cursor.newRow().apply {
                add(Document.COLUMN_DOCUMENT_ID, FIXTURE_DOC_ID)
                add(Document.COLUMN_DISPLAY_NAME, FIXTURE_DISPLAY_NAME)
                add(Document.COLUMN_MIME_TYPE, "application/octet-stream")
                add(Document.COLUMN_FLAGS, 0)
                add(Document.COLUMN_SIZE, file.length())
                add(Document.COLUMN_LAST_MODIFIED, file.lastModified())
            }
        }
        return cursor
    }

    override fun openDocument(
        documentId: String,
        mode: String,
        signal: CancellationSignal?,
    ): ParcelFileDescriptor {
        if (documentId != FIXTURE_DOC_ID) {
            throw java.io.FileNotFoundException("Unknown documentId: $documentId")
        }
        if (mode != "r") {
            throw SecurityException("Read-only synthetic fixture")
        }
        val file = ensureFixtureFile()
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    private fun ensureFixtureFile(): File {
        val ctx = checkNotNull(context)
        val out = File(ctx.cacheDir, ASSET_NAME)
        if (!out.exists() || out.length() == 0L) {
            ctx.assets.open(ASSET_NAME).use { input ->
                out.outputStream().use { output -> input.copyTo(output) }
            }
        }
        return out
    }

    companion object {
        private const val ROOT_ID = "readonly_root"
        private const val ROOT_DOC_ID = "root_dir"
        private const val FIXTURE_DOC_ID = "readonly_fixture"
        private const val ASSET_NAME = "readonly_fixture.bin"
        private const val FIXTURE_DISPLAY_NAME = "readonly-fixture.kdbx"

        private val DEFAULT_ROOT_PROJECTION = arrayOf(
            Root.COLUMN_ROOT_ID,
            Root.COLUMN_DOCUMENT_ID,
            Root.COLUMN_TITLE,
            Root.COLUMN_SUMMARY,
            Root.COLUMN_FLAGS,
            Root.COLUMN_MIME_TYPES,
            Root.COLUMN_ICON,
        )

        private val DEFAULT_DOCUMENT_PROJECTION = arrayOf(
            Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_MIME_TYPE,
            Document.COLUMN_FLAGS,
            Document.COLUMN_SIZE,
            Document.COLUMN_LAST_MODIFIED,
        )
    }
}
