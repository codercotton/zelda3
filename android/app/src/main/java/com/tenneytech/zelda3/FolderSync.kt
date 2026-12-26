package com.tenneytech.zelda3

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit
import androidx.core.net.toUri
import java.io.File
import java.text.DateFormat
import java.util.Date
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executors
import java.util.concurrent.Future

/** The other side of a sync: a folder whose file dates the app can read but not choose. */
interface SyncPlace {
    /** Each file's date in milliseconds. */
    fun dates(): Map<String, Long>
    fun read(name: String, to: File)
    /** Returns the date that the file gets there. */
    fun write(name: String, from: File): Long
}

/** SaveSync.swift: the battery save, the save states and each save file's Modern data. */
fun isSave(name: String) = name.matches(Regex("""sram\.dat|save\d+\.sav|modern-(slot|fog)\d+\.dat"""))

/**
 * Copies each file to the side that lacks it or has an older one: "The rule" in docs/icloud-saves.md.
 * Both files have the same date after a copy. Returns the names of the files that changed in `mine`.
 */
fun sync(mine: File, theirs: SyncPlace, isFile: (String) -> Boolean): List<String> {
    mine.mkdirs()
    val dates = theirs.dates()
    return (mine.list().orEmpty().toSet() + dates.keys).filter(isFile).sorted().filter { name ->
        val file = mine.resolve(name)
        val here = file.exists()
        val their = dates[name]
        if (here && (their == null || file.lastModified() > their)) {
            do { // The game can write its save during the copy.
                val date = file.lastModified()
                val new = theirs.write(name, file)
                val same = file.lastModified() == date
                if (same) file.setLastModified(new)
            } while (!same)
            false
        } else if (their != null && (!here || their > file.lastModified())) {
            val new = File(file.path + ".part")
            theirs.read(name, new)
            val differs = !here || !file.readBytes().contentEquals(new.readBytes())
            if (here && differs) file.copyTo(mine.resolve("replaced/$name"), true)
            if (differs) check(new.renameTo(file)) else new.delete()
            file.setLastModified(their)
            differs
        } else false
    }
}

/** Makes the next sync take the saves of one side, whatever their dates. */
fun preferSaves(mine: File, folderWins: Boolean) = mine.listFiles().orEmpty().filter { isSave(it.name) }
    .forEach { it.setLastModified(if (folderWins) 0 else System.currentTimeMillis()) }

/** A folder in the one that the player chose. Another app keeps that one the same on the player's devices. */
private class ChosenFolder(context: Context, private val tree: Uri, name: String) : SyncPlace {
    private class Entry(val uri: Uri, val date: Long)
    private val files = context.contentResolver
    private val folder: Uri
    private val entries: Map<String, Entry>

    init {
        val top = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        folder = list(top)[name]?.uri ?: DocumentsContract.createDocument(files, top, Document.MIME_TYPE_DIR, name)!!
        entries = list(folder)
    }

    private fun list(folder: Uri): Map<String, Entry> = buildMap {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(folder))
        val columns = arrayOf(Document.COLUMN_DISPLAY_NAME, Document.COLUMN_DOCUMENT_ID, Document.COLUMN_LAST_MODIFIED)
        files.query(children, columns, null, null, null)!!.use {
            while (it.moveToNext()) put(it.getString(0), Entry(DocumentsContract.buildDocumentUriUsingTree(tree, it.getString(1)), it.getLong(2)))
        }
    }

    override fun dates() = entries.mapValues { it.value.date }

    override fun read(name: String, to: File) {
        files.openInputStream(entries.getValue(name).uri)!!.use { source -> to.outputStream().use(source::copyTo) }
    }

    /** Android can end the app at any moment, so a file gets its name when it is complete. */
    override fun write(name: String, from: File): Long {
        val now = list(folder)
        now["$name.part"]?.let { DocumentsContract.deleteDocument(files, it.uri) }
        val part = DocumentsContract.createDocument(files, folder, "application/octet-stream", "$name.part")!!
        files.openOutputStream(part)!!.use { target -> from.inputStream().use { it.copyTo(target) } }
        now[name]?.let { DocumentsContract.deleteDocument(files, it.uri) }
        DocumentsContract.renameDocument(files, part, name)
        return list(folder).getValue(name).date
    }
}

/** The sync with the folder that the player chose, in place of the Apple apps' iCloud. */
object FolderSync {
    private const val KEY = "syncFolder"
    private const val ACCESS = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    private val worker = Executors.newSingleThreadExecutor()
    // A music pack can have hundreds of megabytes. The saves do not wait for it.
    private val musicWorker = Executors.newSingleThreadExecutor()
    private var music: Future<*> = CompletableFuture.completedFuture(null)

    /** What the last sync did, for the settings. */
    var status by mutableStateOf("")
        private set

    private fun store(context: Context) = context.getSharedPreferences("device", Context.MODE_PRIVATE)
    fun folder(context: Context): Uri? = store(context).getString(KEY, null)?.toUri()

    /** The player must say which saves to keep: this device just saved, so its own are always the newer ones. */
    fun hasSaves(context: Context, tree: Uri) = try {
        ChosenFolder(context, tree, "saves").dates().keys.any(::isSave)
    } catch (_: Exception) { false } // The sync says what does not work.

    /** Starts the sync with a folder, or ends it with null. The files stay on both sides. */
    fun choose(context: Context, tree: Uri?, folderWins: Boolean? = null) {
        folderWins?.let { preferSaves(context.filesDir.resolve("saves"), it) }
        folder(context)?.let { if (it != tree) context.contentResolver.releasePersistableUriPermission(it, ACCESS) }
        tree?.let { context.contentResolver.takePersistableUriPermission(it, ACCESS) }
        store(context).edit { putString(KEY, tree?.toString()) }
        status = ""
        start(context)
    }

    /** host.c: the game loads a newer save that came. */
    private external fun nativeLoad()

    private fun work(tree: Uri, what: () -> Unit) {
        val name = DocumentsContract.getTreeDocumentId(tree).substringAfterLast(':').substringAfterLast('/')
        status = try {
            what()
            "$name: synced at ${DateFormat.getTimeInstance(DateFormat.SHORT).format(Date())}."
        } catch (e: Exception) { // The folder can go, or its app, or the player's permission.
            "$name: the sync does not work. ${e.message}"
        }
    }

    /** The tracks alone, while the music is on. It is done at once without a folder. */
    @Synchronized fun startMusic(context: Context): Future<*> {
        val app = context.applicationContext
        val tree = folder(app)
        val settings = SettingsStore(app.filesDir)
        if (tree != null && settings.musicOn && music.isDone) music = musicWorker.submit {
            work(tree) { sync(settings.musicFolder, ChosenFolder(app, tree, "msu"), settings::isTrack) }
        }
        return music
    }

    /** Syncs on a thread of its own. */
    fun start(context: Context): Future<*> {
        val app = context.applicationContext
        val tree = folder(app) ?: return CompletableFuture.completedFuture(null)
        val game = app.filesDir
        startMusic(app)
        return worker.submit {
            work(tree) {
                sync(game.resolve("sprites"), ChosenFolder(app, tree, "sprites"), spriteName::matches)
                if (sync(game.resolve("saves"), ChosenFolder(app, tree, "saves"), ::isSave).isNotEmpty()) nativeLoad()
            }
        }
    }
}
