package com.tenneytech.zelda3

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** The player's own files: the music tracks and the character sprites (CloudMusic.swift, CloudSprites.swift). */
class PlayerFilesTest {
    @get:Rule val temp = TemporaryFolder()

    private val store by lazy {
        temp.root.resolve("zelda3.ini").writeText(shippedIni)
        SettingsStore(temp.root)
    }

    private fun track(name: String) = temp.root.resolve("msu/$name").apply { parentFile!!.mkdirs(); writeText("x") }

    @Test fun musicTakesTheFormAndTheRateOfTheTracks() {
        assertEquals(false, store.musicOn)
        track("alttp_msu-1.pcm")
        store.musicOn = true
        assertEquals(listOf("true", "44100", true), listOf(store["Sound.EnableMSU"], store["Sound.AudioFreq"], store.musicOn))
        track("alttp_msu-1.pcm").delete()
        track("alttp_msu-2.opuz")
        store.musicOn = true
        assertEquals(listOf("opuz", "48000"), listOf(store["Sound.EnableMSU"], store["Sound.AudioFreq"]))
        store.musicOn = false
        assertEquals(listOf("false", "48000", false), listOf(store["Sound.EnableMSU"], store["Sound.AudioFreq"], store.musicOn))
    }

    /** The sync folder can bring Opus tracks to a device that turned the music on with no track. */
    @Test fun theMusicFitsTheTracksThatCame() {
        store.musicOn = true
        track("alttp_msu-2.opuz")
        store.fitMusic()
        assertEquals(listOf("opuz", "48000"), listOf(store["Sound.EnableMSU"], store["Sound.AudioFreq"]))
        store["Sound.EnableMSU"] = "deluxe-opuz"
        store.fitMusic()
        assertEquals("deluxe-opuz", store["Sound.EnableMSU"])
        store["Sound.EnableMSU"] = "false"
        store.fitMusic()
        assertEquals("false", store["Sound.EnableMSU"])
    }

    @Test fun onlyTheGamesTracksCount() {
        listOf("alttp_msu-1.pcm", "alttp_msu-21.opuz", "alttp_msu-x.pcm", "alttp_msu-3.txt", "other-4.pcm").forEach(::track)
        assertEquals(setOf("1.pcm", "21.opuz"), store.tracks.toSet())
    }

    @Test fun aTrackGetsTheNameThatTheGameLooksFor() {
        fun path(name: String) = store.trackFile(name)?.relativeTo(temp.root)?.path
        assertEquals("msu/alttp_msu-21.pcm", path("alttp_msu-21.pcm"))
        assertEquals("msu/alttp_msu-7.opuz", path("Zelda Orchestra 7.OPUZ"))
        assertEquals("msu/alttp_msu-7.pcm", path("007.pcm"))
        // The game looks where the setting says.
        store["Sound.MSUPath"] = "music/z"
        assertEquals("music/z7.pcm", path("7.pcm"))
        for (name in listOf("notes.txt", "alttp_msu.msu", "track.pcm", "7.pcm.zip")) assertNull(name, path(name))
    }

    @Test fun aSpriteGetsAPlainNameAndTheSettingsTakeIt() {
        val sprite = byteArrayOf(1, 2, 3)
        store.addSprite("Zélda #2/(new), v1.zspr", sprite)
        val name = "Zelda -2-(new)- v1.zspr"
        assertArrayEquals(sprite, temp.root.resolve("sprites/$name").readBytes())
        assertEquals("sprites/$name", store["Graphics.LinkGraphics"])
        store.addSprite("...zspr", sprite)
        assertEquals("sprites/Sprite.zspr", store["Graphics.LinkGraphics"])
    }

    @Test fun theListHasLinkAndEachSprite() {
        val sprites = temp.root.resolve("sprites").apply { mkdirs() }
        listOf("Zelda.zspr", "a 10.zspr", "a 2.zspr", ".hidden.zspr", "readme.txt").forEach { File(sprites, it).writeText("x") }
        val all = listOf("" to "Link", "sprites/a 10.zspr" to "a 10", "sprites/a 2.zspr" to "a 2", "sprites/Zelda.zspr" to "Zelda")
        assertEquals(all, store.spriteChoices)
        // One from another folder, as in a file from a PC, stays in the list.
        store["Graphics.LinkGraphics"] = "my/Fox.zspr"
        assertEquals(all + ("my/Fox.zspr" to "Fox.zspr"), store.spriteChoices)
        // Link's own look: the key is a comment again, because the game takes no empty value.
        store["Graphics.LinkGraphics"] = ""
        assertEquals("", store["Graphics.LinkGraphics"])
    }
}
