package com.tenneytech.zelda3

import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URL
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.concurrent.thread
import kotlin.random.Random

/** The orchestral music from a zip and from the pack's page (MusicDownload.swift). The server is here: no test asks the real page. */
class MusicDownloadTest {
    @get:Rule val temp = TemporaryFolder()

    private val store by lazy {
        temp.root.resolve("zelda3.ini").writeText(shippedIni)
        SettingsStore(temp.root)
    }
    private val part by lazy { temp.root.resolve("music-pack.part") }

    /** Noise by a rule. A zip makes the first kind smaller, and keeps the other as it is. */
    private val tracks = mapOf(1 to noise(1, 100), 2 to noise(2, 600_000), 3 to noise(3, 70_000), 21 to noise(21, 40_000))
    private fun noise(seed: Int, size: Int) = Random(seed).let { random -> ByteArray(size) { random.nextInt(4).toByte() } }

    private fun zip(files: Map<String, ByteArray>) = ByteArrayOutputStream().also { bytes ->
        ZipOutputStream(bytes).use { out ->
            for ((name, data) in files) {
                out.putNextEntry(ZipEntry(name).apply {
                    if (name.endsWith("-3.pcm")) { method = ZipEntry.STORED; size = data.size.toLong(); crc = CRC32().apply { update(data) }.value }
                })
                out.write(data)
            }
        }
    }.toByteArray()

    private val pack by lazy {
        zip(mapOf("alttp_msu.msu" to ByteArray(9), "readme-2.txt" to ByteArray(9), "__MACOSX/._alttp_msu-5.pcm" to ByteArray(9), "-6.pcm" to ByteArray(9)) +
            tracks.map { (number, data) -> (if (number == 21) "Pack/ALTTP_MSU-21.PCM" else "alttp_msu-$number.pcm") to data })
    }

    private fun checkTracks() {
        assertEquals(tracks.keys.map { "alttp_msu-$it.pcm" }.toSet(), temp.root.resolve("msu").list()!!.toSet())
        for ((number, data) in tracks) assertArrayEquals(data, temp.root.resolve("msu/alttp_msu-$number.pcm").readBytes())
    }

    @Test fun aZipGivesItsTracksAndNothingElse() {
        store.unpack(pack.inputStream())
        checkTracks()
    }

    @Test fun aFileThatIsNoPackGivesAMessageAndNoTrack() {
        val hole = pack.copyOf().also { it.fill(0, 50_000, 60_000) }
        val stored = pack.copyOf().also { bytes -> // one wrong byte in the track that the zip keeps as it is
            val at = (0..bytes.size - 100).first { at -> (0 until 100).all { bytes[at + it] == tracks.getValue(3)[it] } }
            bytes[at + 50] = 99
        }
        val bad = mapOf("no tracks" to listOf(ByteArray(0), "<!DOCTYPE html>".toByteArray(), zip(mapOf("photo-1.jpg" to ByteArray(9)))),
            "not complete" to listOf(pack.copyOf(pack.size / 2), hole, stored))
        for ((text, files) in bad) for (file in files) {
            val problem = assertThrows(MusicProblem::class.java) { store.unpack(file.inputStream()) }
            assertTrue(problem.message, text in problem.message!!)
            assertEquals(emptyList<String>(), temp.root.resolve("msu").list().orEmpty().toList())
        }
    }

    @Test fun theDownloadedPackGoesWhenItIsOfNoMoreUse() {
        part.writeBytes(pack)
        assertThrows(InterruptedException::class.java) { store.unpackAndDelete(part) { throw InterruptedException() } }
        assertTrue(part.exists())
        val folder = temp.root.resolve("msu").apply { deleteRecursively(); writeText("no folder") }
        assertTrue(assertThrows(MusicProblem::class.java) { store.unpackAndDelete(part) {} }.message!!.contains("full"))
        assertTrue(part.exists())
        folder.delete()
        store.unpackAndDelete(part) {}
        checkTracks()
        assertFalse(part.exists())
        part.writeBytes(pack.copyOf(pack.size / 2))
        assertThrows(MusicProblem::class.java) { store.unpackAndDelete(part) {} }
        assertFalse(part.exists())
    }

    // ---- The page

    /** Each visit of the page has a new link, and the older ones end. The first answer breaks in the middle. */
    private inner class Server(private var breaksAt: Int = 0, private val button: String = "downloadButton") {
        private val socket = ServerSocket(0, 9, InetAddress.getLoopbackAddress())
        private val home = "http://127.0.0.1:${socket.localPort}"
        val page = "$home/page"
        var visits = 0
        val starts = mutableListOf<Int>()

        init { thread(isDaemon = true) { while (!socket.isClosed) try { socket.accept().use(::answer) } catch (_: IOException) {} } }

        private fun answer(client: Socket) {
            val ask = generateSequence(client.getInputStream().bufferedReader()::readLine).takeWhile { it.isNotEmpty() }.toList()
            val out = client.getOutputStream()
            fun head(status: String, size: Int) = out.write("HTTP/1.1 $status\r\nContent-Length: $size\r\nConnection: close\r\n\r\n".toByteArray())
            val (method, path) = ask[0].split(" ")
            when (path) {
                "/page" -> {
                    visits++
                    val text = "<a href=\"$home/wrong\" id=\"other\">Another</a>\n<a class=\"input\"\n href=\"$home/file-$visits\"\n id=\"$button\">Download</a>"
                    head("200 OK", text.length)
                    out.write(text.toByteArray())
                }
                "/file-$visits" -> {
                    val from = ask.firstOrNull { it.startsWith("Range: bytes=") }?.substringAfter("=")?.substringBefore("-")?.toInt()
                    head(if (from == null) "200 OK" else "206 Partial Content", pack.size - (from ?: 0))
                    if (method == "HEAD") return
                    starts += from ?: 0
                    val end = if (breaksAt > 0) breaksAt else pack.size
                    breaksAt = 0
                    out.write(pack, from ?: 0, end - (from ?: 0))
                }
                else -> head("404 Gone", 0)
            }
        }

        fun close() = socket.close()
    }

    private var server: Server? = null
    @After fun close() { server?.close() }

    private fun get(page: String, progress: (String) -> Unit = {}) = WebMusic.get(page, part, URL::openConnection, progress)

    @Test fun theDownloadGoesOnAfterALostConnectionWithANewLink() {
        val server = Server(breaksAt = pack.size / 2).also { server = it }
        val texts = mutableListOf<String>()
        get(server.page, texts::add)
        assertArrayEquals(pack, part.readBytes())
        assertEquals(listOf(2, listOf(0, pack.size / 2)), listOf(server.visits, server.starts))
        assertEquals("Downloading the tracks…", texts.first())
        assertTrue(texts.last(), Regex("Downloading the tracks: \\d+% of \\d+ MB").matches(texts.last()))
    }

    @Test fun aStopKeepsThePartAndTheNextOneGoesOn() {
        val server = Server().also { server = it }
        assertThrows(InterruptedException::class.java) { get(server.page) { if (part.length() > 70_000) throw InterruptedException() } }
        val here = part.length().toInt()
        assertTrue("$here", here in 70_001 until pack.size)
        get(server.page)
        assertArrayEquals(pack, part.readBytes())
        assertEquals(listOf(0, here), server.starts)
        get(server.page) // All of it is here: only the unpacking was missing.
        assertEquals(2, server.starts.size)
    }

    @Test fun aPartThatIsLongerThanThePackDoesNotStay() {
        part.writeBytes(ByteArray(pack.size + 9))
        get(Server().also { server = it }.page)
        assertArrayEquals(pack, part.readBytes())
    }

    @Test fun aPageWithNoFileAndNoConnectionGiveAMessage() {
        val server = Server(button = "gone").also { server = it }
        assertTrue(assertThrows(MusicProblem::class.java) { get(server.page) }.message!!.contains("gives no file now"))
        server.close()
        assertTrue(assertThrows(MusicProblem::class.java) { get(server.page) }.message!!.contains("The download stopped"))
    }

    @Test fun cellularDataStopsItAtOnce() {
        var asks = 0
        val problem = assertThrows(MusicProblem::class.java) { WebMusic.get("http://127.0.0.1/", part, { asks++; throw MusicProblem("Wi-Fi") }, {}) }
        assertEquals("Wi-Fi 1", "${problem.message} $asks")
    }
}
