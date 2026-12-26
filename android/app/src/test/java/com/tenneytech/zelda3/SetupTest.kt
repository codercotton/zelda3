package com.tenneytech.zelda3

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class SetupTest {
    @get:Rule val temp = TemporaryFolder()

    private val rom get() = temp.root.resolve("zelda3.sfc")

    @Test fun aWrongFileChangesNothing() {
        temp.root.resolve("zelda3.ini").writeText(shippedIni)
        assertFalse(installRom("hello".toByteArray(), temp.root))
        assertEquals(listOf("zelda3.ini"), temp.root.list()!!.toList())
    }

    @Test fun theHashLeavesOutACopierHeader() {
        val rom = ByteArray(0x100000) { it.toByte() }
        assertEquals(romHash(rom), romHash(ByteArray(0x200) + rom))
        // The SHA-1 of no bytes.
        assertEquals("DA39A3EE5E6B4B0D3255BFEF95601890AFD80709", romHash(ByteArray(0)))
    }

    /** Runs where the player's own ROM is in the repository's folder. Git ignores it. */
    @Test fun theRightRomSetsTheFolderUp() {
        val own = File("../../zelda3.sfc")
        assumeTrue(own.exists())
        temp.root.resolve("zelda3.ini").writeText(shippedIni)
        assertTrue(installRom(own.readBytes(), temp.root))
        assertTrue(rom.readBytes().contentEquals(own.readBytes()))
        assertEquals("Modern", SettingsStore(temp.root).preset?.title)
    }
}
