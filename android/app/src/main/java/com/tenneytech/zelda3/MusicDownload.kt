package com.tenneytech.zelda3

import java.io.EOFException
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLConnection
import java.util.zip.ZipException
import java.util.zip.ZipInputStream

// Orchestral music for a device with no tracks: from the pack's page on the web, or from a zip
// that the player has. The pack is other people's work, so it comes from where its maker put it.
// The rules are those of launcher/Sources/LauncherCore/MusicDownload.swift.

/** What the settings show when the work cannot go on. */
class MusicProblem(message: String) : IOException(message)

private const val NO_ROOM = "The tracks cannot be written here. Is the device full?"
/** Only the number and the kind count, never a path. A Mac's zip can also have `__MACOSX/._name` for a file. */
private val packTrack = Regex("""(?:.*/)?[^./][^/]*-(\d+\.(?:pcm|opuz))""", RegexOption.IGNORE_CASE)

/** Puts the tracks of a zip in the music folder. All of them come, or none. [goesOn] can throw to stop. */
fun SettingsStore.unpack(zip: InputStream, goesOn: () -> Unit = {}) {
    val new = musicFolder.resolve("music.new")
    new.deleteRecursively()
    try {
        new.mkdirs()
        // The names that count have only ASCII, so any names can be read as Latin-1.
        ZipInputStream(zip, Charsets.ISO_8859_1).use { files ->
            while (true) {
                goesOn()
                val name = files.nextEntry?.name ?: break
                val file = new.resolve(packTrack.matchEntire(name)?.groupValues?.get(1)?.lowercase() ?: continue)
                if (!file.exists()) file.outputStream().use(files::copyTo)
            }
        }
        val tracks = new.listFiles().orEmpty()
        if (tracks.isEmpty()) throw MusicProblem("This file has no tracks of an MSU-1 music pack. Choose the zip of a pack.")
        for (track in tracks) if (!track.renameTo(trackFile(track.name)!!)) throw IOException(track.name)
    } catch (e: IOException) {
        throw when (e) {
            is MusicProblem -> e
            is ZipException, is EOFException -> MusicProblem("This zip is not complete. Get it again.")
            else -> MusicProblem(NO_ROOM)
        }
    } finally {
        new.deleteRecursively()
    }
}

/** The pack that the app downloaded. A damaged one goes too. It stays when the device is full, or when the work stops. */
fun SettingsStore.unpackAndDelete(pack: File, goesOn: () -> Unit) {
    try {
        pack.inputStream().use { unpack(it, goesOn) }
    } catch (e: MusicProblem) {
        if (e.message != NO_ROOM) pack.delete()
        throw e
    }
    pack.delete()
}

/** The pack on the web. */
object WebMusic {
    /** Where JUD6MENT put the pack: the link of its topic on zeldix.net. */
    const val PAGE = "https://www.mediafire.com/file/9mcvsoalqxloxzf/Link_to_the_Past_Orchestral_2023_by_JUD6MENT.zip/file"
    const val SIZE = "553 MB"

    /**
     * Gets the pack into [part]. What is there stays after a lost connection, a stop or the end of
     * the app, and the next call goes on from there. [open] can throw a [MusicProblem], and
     * [progress] can throw to stop.
     */
    fun get(page: String, part: File, open: (URL) -> URLConnection, progress: (String) -> Unit) {
        var failures = 0
        var before = part.length()
        while (true) {
            try {
                return fetch(page, part, open, progress)
            } catch (e: MusicProblem) {
                throw e
            } catch (_: IOException) {
                failures = if (part.length() > before) 1 else failures + 1
                before = part.length()
                if (failures == 5) throw MusicProblem("The download stopped. Turn this off and on to go on with it.")
                Thread.sleep(1000)
            }
        }
    }

    /** The link to the file is on the page. It is a new one for each visit, and it ends. */
    private fun fetch(page: String, part: File, open: (URL) -> URLConnection, progress: (String) -> Unit) {
        fun ask(url: URL, method: String, status: Int, from: Long? = null) = (open(url) as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 30_000
            readTimeout = 30_000
            setRequestProperty("Accept-Encoding", "identity") // else Android hides the size
            setRequestProperty("User-Agent", "MusicDownload/1.0") // a phone's own gets another page, with no link to the file
            from?.let { setRequestProperty("Range", "bytes=$it-") }
            if (responseCode != status) throw IOException("$responseCode")
        }
        progress("Downloading the tracks…")
        val text = ask(URL(page), "GET", 200).inputStream.use { it.readBytes() }.decodeToString()
        val button = Regex("""<a\b[^>]*\bid="downloadButton"[^>]*>""").find(text)?.value
        val link = button?.let { Regex("""\bhref="([^"]+)"""").find(it) }?.groupValues?.get(1)
            ?: throw MusicProblem("The page of the tracks gives no file now. Try again later.")
        val file = URL(URL(page), link)
        val all = ask(file, "HEAD", 200).contentLengthLong
        if (all <= 0) throw IOException("no size")
        // The server gives no date and no tag for the file. Its size is the only thing to compare.
        if (part.length() > all) part.delete()
        var here = part.length()
        if (here == all) return
        ask(file, "GET", 206, here).inputStream.use { source ->
            FileOutputStream(part, true).use { out ->
                val buffer = ByteArray(1 shl 16)
                while (true) {
                    progress("Downloading the tracks: ${here * 100 / all}% of ${(all + 500_000) / 1_000_000} MB")
                    val count = source.read(buffer)
                    if (count < 0) break
                    try { out.write(buffer, 0, count) } catch (_: IOException) { throw MusicProblem(NO_ROOM) }
                    here += count
                }
            }
        }
        if (here != all) throw IOException("$here of $all bytes")
    }
}
