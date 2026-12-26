package com.tenneytech.zelda3

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** The rule of the sync folder: "The rule" in docs/icloud-saves.md, SaveSyncTests.swift. */
class FolderSyncTest {
    @get:Rule val temp = TemporaryFolder()
    private val mine by lazy { temp.newFolder("saves") }
    private val theirs by lazy { temp.newFolder("theirs") }

    /** As Android's folders: the app cannot choose the date of a file there. */
    private inner class Place(val clock: Long = 9_000_000, val during: () -> Unit = {}) : SyncPlace {
        var writes = 0
        override fun dates() = theirs.listFiles()!!.associate { it.name to it.lastModified() }
        override fun read(name: String, to: File) { theirs.resolve(name).copyTo(to, true) }
        override fun write(name: String, from: File): Long {
            from.copyTo(theirs.resolve(name), true).setLastModified(clock)
            if (writes++ == 0) during()
            return clock
        }
    }

    private fun File.put(name: String, text: String, date: Long) = resolve(name).apply { writeText(text); setLastModified(date) }
    private fun File.texts() = listFiles()!!.filter { it.isFile }.associate { it.name to it.readText() }

    @Before fun folders() { mine; theirs }

    @Test fun eachSideGetsTheFilesThatItLacks() {
        mine.put("save0.sav", "here", 1_000_000)
        theirs.put("sram.dat", "there", 2_000_000)
        assertEquals(listOf("sram.dat"), sync(mine, Place(), ::isSave))
        assertEquals(mapOf("save0.sav" to "here", "sram.dat" to "there"), mine.texts())
        assertEquals(mine.texts(), theirs.texts())
        assertEquals(2_000_000, mine.resolve("sram.dat").lastModified())
    }

    @Test fun theNewerFileWinsAndTheOldOneIsKept() {
        mine.put("sram.dat", "old", 1_000_000)
        theirs.put("sram.dat", "new", 2_000_000)
        mine.put("save1.sav", "new", 4_000_000)
        theirs.put("save1.sav", "old", 3_000_000)
        assertEquals(listOf("sram.dat"), sync(mine, Place(), ::isSave))
        assertEquals(mapOf("save1.sav" to "new", "sram.dat" to "new"), mine.texts())
        assertEquals(mine.texts(), theirs.texts())
        assertEquals(mapOf("sram.dat" to "old"), mine.resolve("replaced").texts())
    }

    /** A new device saves its title screen before the player can choose the folder. */
    @Test fun theChosenSavesWinWhateverTheirDates() {
        for (folderWins in listOf(true, false)) {
            mine.put("save0.sav", "here", if (folderWins) 3_000_000 else 1_000_000)
            theirs.put("save0.sav", "there", 2_000_000)
            preferSaves(mine, folderWins)
            assertEquals(if (folderWins) listOf("save0.sav") else emptyList(), sync(mine, Place(), ::isSave))
            assertEquals(mapOf("save0.sav" to if (folderWins) "there" else "here"), mine.texts())
            assertEquals(mine.texts(), theirs.texts())
        }
        assertEquals(mapOf("save0.sav" to "here"), mine.resolve("replaced").texts())
    }

    @Test fun aSecondSyncDoesNothing() {
        mine.put("sram.dat", "a", 1_000_000)
        val place = Place()
        sync(mine, place, ::isSave)
        assertEquals(emptyList<String>(), sync(mine, place, ::isSave))
        assertEquals(1, place.writes)
    }

    /** The app saves when it loses the focus, and again a moment later when it leaves the screen. */
    @Test fun aSaveSoonAfterTheLastOneGoesToo() {
        theirs.put("sram.dat", "a", 1_000_000)
        mine.put("sram.dat", "b", 1_000_300)
        sync(mine, Place(), ::isSave)
        assertEquals(mapOf("sram.dat" to "b"), theirs.texts())
    }

    @Test fun aNewerFileWithTheSameContentOnlyGivesItsDate() {
        mine.put("sram.dat", "a", 1_000_000)
        theirs.put("sram.dat", "a", 2_000_000)
        assertEquals(emptyList<String>(), sync(mine, Place(), ::isSave))
        assertEquals(2_000_000, mine.resolve("sram.dat").lastModified())
        assertFalse(mine.resolve("replaced").exists())
    }

    @Test fun aSaveThatTheGameWritesDuringTheCopyGoesToo() {
        mine.put("sram.dat", "a", 1_000_000)
        sync(mine, Place { mine.put("sram.dat", "b", 1_500_000) }, ::isSave)
        assertEquals(mapOf("sram.dat" to "b"), theirs.texts())
    }

    @Test fun theFogOfWarSyncs() {
        mine.put("modern-fog1.dat", "x", 1_000_000)
        sync(mine, Place(), ::isSave)
        assertEquals(setOf("modern-fog1.dat"), theirs.texts().keys)
    }

    @Test fun onlySavesSync() {
        listOf("sram.bak", "save1.sav.part", "zelda3.sfc", "modern-slot1.dat").forEach { mine.put(it, "x", 1_000_000) }
        theirs.put("save12 (1).sav", "x", 1_000_000)
        assertEquals(emptyList<String>(), sync(mine, Place(), ::isSave))
        assertEquals(setOf("save12 (1).sav", "modern-slot1.dat"), theirs.texts().keys)
    }
}
