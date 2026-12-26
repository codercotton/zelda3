package com.tenneytech.zelda3

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** The real `zelda3.ini` of the repository. Tests run in `android/app`. */
val shippedIni = File("../../zelda3.ini").readText()

/** The cases of `IniDocumentTests` in launcher/Tests. */
class IniDocumentTest {
    @Test fun anUnchangedDocumentKeepsEveryByte() = assertEquals(shippedIni, IniDocument(shippedIni).text)

    @Test fun readsValuesLikeTheGame() {
        val doc = IniDocument(shippedIni)
        assertEquals("0", doc.value("General", "Autosave"))
        assertEquals("0", doc.value("general", "AUTOSAVE"))
        assertEquals("Up, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v", doc.value("KeyMap", "Controls"))
        assertEquals("", doc.value("Graphics", "Shader"))
        assertNull(doc.value("General", "Language"))
        assertEquals("1", IniDocument("[General]\nAutosave = 0\nAutosave = 1\n").value("General", "Autosave"))
    }

    @Test fun replacingAValueChangesOnlyThatLine() {
        val doc = IniDocument(shippedIni).with("General", "Autosave", "1")
        val changed = shippedIni.split("\n").zip(doc.text.split("\n")).filter { (a, b) -> a != b }
        assertEquals(listOf("Autosave = 0\r" to "Autosave = 1\r"), changed)
        assertEquals(shippedIni.length, doc.text.length)
    }

    @Test fun keepsSpacingAndTrailingComments() {
        val doc = IniDocument("[Sound]\nAudioFreq=44100 # Hz\nShader =\n").with("Sound", "AudioFreq", "48000").with("Sound", "Shader", "crt.glsl")
        assertEquals("[Sound]\nAudioFreq=48000 # Hz\nShader = crt.glsl\n", doc.text)
    }

    @Test fun uncommentsAKeyAndCommentsItOut() {
        val on = IniDocument(shippedIni).with("Graphics", "LinkGraphics", "sprites/link.zspr")
        assertTrue("LinkGraphics = sprites/link.zspr\r" in on.text.split("\n"))
        assertEquals(shippedIni.split("\n").size, on.text.split("\n").size)
        val off = on.with("Graphics", "LinkGraphics", null)
        assertNull(off.value("Graphics", "LinkGraphics"))
        assertTrue("#LinkGraphics = sprites/link.zspr\r" in off.text.split("\n"))
    }

    @Test fun insertsAMissingKeyAtTheEndOfItsSection() {
        val lines = IniDocument(shippedIni).with("KeyMap", "CheatEquipment", "Shift+q").text.split("\n")
        val at = lines.indexOf("CheatEquipment = Shift+q\r")
        assertTrue(at > 0 && at < lines.indexOf("[GamepadMap]\r"))
        assertTrue(lines[at - 1].startsWith("Replay="))
    }

    @Test fun addsAMissingSectionWithTheFilesLineEnds() {
        assertEquals("[General]\nAutosave = 0\n\n[Features]\nJump = 1\n",
            IniDocument("[General]\nAutosave = 0\n").with("Features", "Jump", "1").text)
        assertEquals("[General]\r\nAutosave = 0\r\n\r\n[Features]\r\nJump = 1\r\n",
            IniDocument("[General]\r\nAutosave = 0\r\n").with("Features", "Jump", "1").text)
    }

    @Test fun removesCharactersTheGameCannotRead() =
        assertEquals("msu/trackx", IniDocument("[Sound]\nMSUPath = a\n").with("Sound", "MSUPath", "msu/#track\nx").value("Sound", "MSUPath"))
}
