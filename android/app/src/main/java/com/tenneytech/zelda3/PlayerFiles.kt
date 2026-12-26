package com.tenneytech.zelda3

import android.content.Context
import android.content.pm.ApplicationInfo
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.provider.OpenableColumns
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.net.URL
import java.net.URLConnection
import java.text.Normalizer

// The player's own files in the game's folder. The rules are the launcher's: CloudMusic.swift
// and CloudSprites.swift.

/** The game plays `<MSUPath><track>.pcm`, or `.opuz`, in place of its own song. */
var SettingsStore.musicOn: Boolean
    get() = this["Sound.EnableMSU"].lowercase() in listOf("1", "true", "yes", "on", "deluxe", "opuz", "deluxe-opuz")
    set(on) {
        val opus = tracksAreOpus
        this["Sound.EnableMSU"] = if (!on) "false" else if (opus) "opuz" else "true"
        if (on) this["Sound.AudioFreq"] = if (opus) "48000" else "44100"
    }

/** The music is on, and the sync folder brought tracks of the other form. */
fun SettingsStore.fitMusic() {
    if (musicOn && tracks.isNotEmpty() && this["Sound.EnableMSU"].contains("opuz", true) != tracksAreOpus) musicOn = true
}

private val SettingsStore.tracksAreOpus get() = tracks.isNotEmpty() && tracks.all { it.endsWith(".opuz") }
private val SettingsStore.anyTrack get() = folder.resolve(this["Sound.MSUPath"] + "0")
private val SettingsStore.trackStem get() = anyTrack.name.dropLast(1)
val SettingsStore.musicFolder: File get() = anyTrack.parentFile!!
fun SettingsStore.isTrack(name: String) = name.matches(Regex(Regex.escape(trackStem) + """\d+\.(pcm|opuz)"""))

/** The tracks here by the rest of their name, as `21.pcm`. */
val SettingsStore.tracks: List<String> get() = musicFolder.list().orEmpty().filter(::isTrack).map { it.removePrefix(trackStem) }

/** The place of a track that the player chose. The number before the ending says which one it is. */
fun SettingsStore.trackFile(name: String): File? =
    Regex("""(\d+)\.(pcm|opuz)$""", RegexOption.IGNORE_CASE).find(name)?.let {
        folder.resolve(this["Sound.MSUPath"] + it.groupValues[1].trimStart('0').ifEmpty { "0" } + "." + it.groupValues[2].lowercase())
    }

val spriteName = Regex("""[A-Za-z0-9][A-Za-z0-9 ._()-]*\.zspr""")

/** Puts the file in `sprites`, with a name that the settings file can hold, and plays with it. */
fun SettingsStore.addSprite(name: String, sprite: ByteArray) {
    val plain = Normalizer.normalize(name.substringBeforeLast('.'), Normalizer.Form.NFD).replace(Regex("""\p{M}"""), "")
        .replace(Regex("[^A-Za-z0-9 ._()-]"), "-").trimStart { !it.isLetterOrDigit() }.take(200).ifEmpty { "Sprite" }
    val file = folder.resolve("sprites/$plain.zspr")
    file.parentFile!!.mkdirs()
    file.writeBytes(sprite)
    this["Graphics.LinkGraphics"] = "sprites/${file.name}"
}

/** The values of `LinkGraphics` for Link's own look and for each sprite here, with the names to show. */
val SettingsStore.spriteChoices: List<Pair<String, String>>
    get() {
        val now = this["Graphics.LinkGraphics"]
        val names = folder.resolve("sprites").list().orEmpty().filter(spriteName::matches).sortedBy { it.lowercase() }
        val choices = listOf("" to "Link") + names.map { "sprites/$it" to it.removeSuffix(".zspr") }
        return if (choices.any { it.first == now }) choices else choices + (now to now.substringAfterLast('/'))
    }

/** The content of a ROM or a sprite, which have 1 MB at most. Nothing for a file that is much too large. */
fun Context.readSmallFile(uri: Uri): ByteArray {
    val size = contentResolver.openFileDescriptor(uri, "r")?.use { it.statSize } ?: 0
    return if (size > 0x800000) ByteArray(0) else contentResolver.openInputStream(uri)!!.use { it.readBytes() }
}

/** The page of the tracks. A check of the debug app has a page of its own. */
private val Context.musicPage: String
    get() {
        val own = filesDir.resolve("music-page.txt")
        val debug = applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
        return if (debug && own.exists()) own.readText().trim() else WebMusic.PAGE
    }

/** No cellular data for a file of this size. */
private fun Context.openOnWifi(url: URL): URLConnection {
    val networks = getSystemService(ConnectivityManager::class.java)
    val network = networks.activeNetwork ?: throw IOException("No network")
    if (networks.getNetworkCapabilities(network)?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true)
        throw MusicProblem("Connect to Wi\u2011Fi to download the tracks. They are ${WebMusic.SIZE}.")
    return network.openConnection(url)
}

/** Copies the files that the player chose. It lives as long as the app, so a long copy goes on after the settings close. */
object PlayerFiles {
    private val scope = MainScope()

    /** What the copy does now, or what went wrong. Null when there is nothing to say. */
    var status by mutableStateOf<String?>(null)
        private set

    fun addSprite(context: Context, store: SettingsStore, uri: Uri) = work {
        val sprite = withContext(Dispatchers.IO) { context.readSmallFile(uri) }
        if (sprite.decodeToString(0, minOf(4, sprite.size)) == "ZSPR") null.also { store.addSprite(name(context, uri), sprite) }
        else "This file is no sprite. The game takes .zspr files."
    }

    private var download: Job? = null
    private val Context.musicPart get() = noBackupFilesDir.resolve("music-pack.part")

    /** The download runs while the music is on and no tracks are here. When the music is off it stops, and the part that came stays. */
    fun checkMusic(context: Context, store: SettingsStore) {
        val last = download
        if (!store.musicOn) {
            last?.cancel()
            status = null
        } else if (last?.isActive != true && store.tracks.isEmpty()) {
            val app = context.applicationContext
            download = work {
                status = "Downloading the tracks…"
                last?.join()
                withContext(Dispatchers.IO) {
                    // The tracks of the sync folder come first.
                    FolderSync.startMusic(app).get()
                    if (store.tracks.isNotEmpty()) return@withContext
                    val goesOn = { text: String -> ensureActive(); status = text }
                    WebMusic.get(app.musicPage, app.musicPart, app::openOnWifi, goesOn)
                    store.unpackAndDelete(app.musicPart) { goesOn("Unpacking the tracks…") }
                }
                null
            }
        }
    }

    /** The player came back to the game, perhaps with Wi-Fi now. */
    fun retryMusic(context: Context) {
        if (download?.isActive == false) checkMusic(context, SettingsStore(context.filesDir))
    }

    /** Tracks, or the zip of a pack. */
    fun addTracks(context: Context, store: SettingsStore, uris: List<Uri>) = work {
        download?.cancelAndJoin() // else the pack replaces them
        uris.find { name(context, it).endsWith(".zip", true) }?.let { zip ->
            store.musicOn = true // now, for the game that starts again when the settings close
            status = "Unpacking the tracks…"
            try {
                withContext(Dispatchers.IO) { context.contentResolver.openInputStream(zip)!!.use(store::unpack) }
            } catch (e: IOException) {
                store.musicOn = false // else the next start downloads a pack that the player did not ask for
                throw e
            }
            store.musicOn = true // for the form of these tracks
            context.musicPart.delete()
            return@work null
        }
        val files = uris.mapNotNull { uri -> store.trackFile(name(context, uri))?.let { uri to it } }
        for ((index, pair) in files.withIndex()) {
            status = "Copying track ${index + 1} of ${files.size}…"
            val (uri, file) = pair
            withContext(Dispatchers.IO) {
                file.parentFile!!.mkdirs()
                // The game can open a track at any moment, so it gets its name when it is complete.
                val part = File(file.path + ".part")
                context.contentResolver.openInputStream(uri)!!.use { source -> part.outputStream().use(source::copyTo) }
                if (!part.renameTo(file)) throw IOException(file.name)
            }
        }
        if (files.isEmpty() && uris.isNotEmpty()) "These files are no tracks. Choose the zip of a pack, or files whose names end in a number and .pcm or .opuz." else null
    }

    /** What the second setup did. */
    var setup by mutableStateOf("The setup, once more.")
        private set

    fun setUp(context: Context, rom: Uri) {
        scope.launch { setup = context.useRom(rom) ?: "The game makes its data again when you close the settings." }
    }

    private fun work(copy: suspend () -> String?) = scope.launch {
        var result: String? = null // also when the work was stopped
        try {
            result = copy()
        } catch (e: IOException) {
            result = if (e is MusicProblem) e.message else "This file cannot be copied. ${e.message}"
        } finally {
            status = result
        }
    }

    private fun name(context: Context, uri: Uri) =
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: ""
}
