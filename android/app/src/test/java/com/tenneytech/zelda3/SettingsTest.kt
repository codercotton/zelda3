package com.tenneytech.zelda3

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class SettingsTest {
    @get:Rule val temp = TemporaryFolder()

    private fun store(): SettingsStore {
        temp.root.resolve("zelda3.ini").writeText(shippedIni)
        return SettingsStore(temp.root)
    }

    /** A file that the launcher's Swift code made (tools/settings/export.sh). */
    private fun fromSwift(name: String) = File("src/test/resources/$name").readText()

    private val userIni get() = temp.root.resolve("zelda3.user.ini")

    @Test fun theFirstSettingsAreTheLaunchersByteForByte() {
        store().writeFirstSettings()
        assertEquals(fromSwift("first-launch.ini"), userIni.readText())
        // A settings file that is there stays as it is.
        userIni.writeText("[General]\r\nAutosave = 0\r\n")
        store().writeFirstSettings()
        assertEquals("[General]\r\nAutosave = 0\r\n", userIni.readText())
    }

    @Test fun eachStyleWritesTheLaunchersFile() {
        for ((name, file) in listOf("Classic widescreen" to "classic-widescreen.ini", "Classic" to "classic.ini")) {
            userIni.writeText(fromSwift("first-launch.ini"))
            store().apply(presets.first { it.title == name })
            assertEquals(name, fromSwift(file), userIni.readText())
        }
    }

    @Test fun eachStyleMatchesOnlyItself() {
        val store = store()
        assertNull(store.preset)
        for (preset in presets) {
            store.apply(preset)
            assertEquals(preset.title, store.preset?.title)
        }
        store.apply(presets[0])
        store["Features.Jump"] = "0"
        assertNull(store.preset)
    }

    @Test fun aStyleKeepsWhatDoesNotChangeIt() {
        val store = store()
        store["General.ExtendedAspectRatio"] = "extend_y, 16:10"
        store["Features.ZoomOut"] = "200"
        store["Features.MapAllSecrets"] = "1"
        store.apply(presets[0])
        assertEquals("extend_y, 16:10", store["General.ExtendedAspectRatio"])
        assertEquals("200", store["Features.ZoomOut"])
        assertEquals("1", store["Features.MapAllSecrets"])
        store.apply(presets[2])
        assertEquals("extend_y, 4:3", store["General.ExtendedAspectRatio"])
        assertEquals("100", store["Features.ZoomOut"])
    }

    @Test fun aFeatureSaysWhatItMisses() {
        val store = store()
        fun missing(key: String) = store.missingNeeds(setting("Features.$key"))
        store.apply(presets[0])
        assertEquals(emptyList<String>(), missing("ZoomOut"))
        store["Graphics.NewRenderer"] = "0"
        // The seamless overworld is on but misses the renderer, so zoom out misses it too.
        assertEquals(listOf("Requires the optimized PPU renderer in Graphics"), missing("ZoomOut"))
        store["Features.SeamlessOverworld"] = "0"
        assertEquals(listOf("Requires the seamless overworld"), missing("ZoomOut"))
        store["General.ExtendedAspectRatio"] = "4:3"
        assertEquals(2, missing("WideTitleScreen").size)
    }

    @Test fun anEmptyOptionalValueLeavesTheFile() {
        val store = store()
        store["Graphics.LinkGraphics"] = "sprites/a.zspr"
        store["Graphics.LinkGraphics"] = ""
        assertNull(IniDocument(userIni.readText()).value("Graphics", "LinkGraphics"))
        assertEquals("", store["Graphics.LinkGraphics"])
    }

    @Test fun aResetGoesBackToTheTemplateAndKeepsIt() {
        val store = store()
        store["Sound.MSUVolume"] = "40%"
        assertTrue(store.isModified(setting("Sound.MSUVolume")))
        store.reset(allSettings.filter { it.section == "Sound" })
        assertFalse(store.isModified(setting("Sound.MSUVolume")))
        assertEquals(shippedIni, temp.root.resolve("zelda3.ini").readText())
        assertEquals(shippedIni, userIni.readText())
    }

    /** The settings screen has one, and a long copy of music can end with another. */
    @Test fun twoStoresKeepEachOthersChanges() {
        val (one, two) = store() to store()
        one["Features.Jump"] = "1"
        two["Sound.EnableMSU"] = "true"
        one["Sound.AudioFreq"] = "48000"
        assertEquals(listOf("1", "true", "48000"), listOf("Features.Jump", "Sound.EnableMSU", "Sound.AudioFreq").map { store()[it] })
    }

    @Test fun aFileThatCannotBeWrittenGivesAnError() {
        val store = store()
        assertNull(store.error)
        userIni.mkdir()
        store["Features.Jump"] = "1"
        assertTrue(store.error!!.startsWith("Could not save zelda3.user.ini"))
    }

    @Test fun aButtonThatAnotherRowHasChangesPlacesWithIt() {
        assertEquals(listOf("B", "A", "X"), assignButton("B", 0, listOf("A", "B", "X")))
        assertEquals(listOf("Y", "B", "X"), assignButton("Y", 0, listOf("A", "B", "X")))
        assertEquals(listOf("B", "A", "Y", "X", "Lb"), listOf("A", "B", "X", "Y", "Lb").map(::nintendoLetter))
    }

    @Test fun theShippedButtonsAreInTheList() {
        val buttons = store().buttons
        assertEquals(snesButtons.size, buttons.size)
        assertTrue(buttons.all { button -> padButtons.any { it.first == button } })
    }

    /** General has a switch here and no list of shapes: the picture takes the shape of the screen. */
    @Test fun aNeedNamesTheSwitchThatThisAppHas() {
        assertEquals(emptyList<String>(), featureNeeds.values.flatten().map { it.second }.filter { "16:9" in it })
        assertEquals("Requires widescreen: turn on Wide picture in General", featureNeeds.getValue("WidescreenHud").first().second)
    }
}
