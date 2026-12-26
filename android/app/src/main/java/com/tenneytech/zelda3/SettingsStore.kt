package com.tenneytech.zelda3

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption.ATOMIC_MOVE

// The rules of the launcher's settings: SettingsStore.swift, Presets.swift and ModernSchema.swift.
// The list itself is in SettingsData.kt.

sealed interface Kind {
    /** `numericOnly`: the game reads the key with `strtol`, so only a number turns it on. */
    data class Toggle(val numericOnly: Boolean) : Kind
    /** Each value of the file with its label. */
    data class Choice(val choices: List<Pair<String, String>>) : Kind
    data object Percent : Kind
    data object AspectRatio : Kind
    /** A setting with no control in this app. */
    data object Other : Kind
}

class Setting(
    val section: String, val key: String, val label: String, val group: String, val kind: Kind,
    val help: String, val default: String, val optional: Boolean,
) {
    val id = "$section.$key"

    fun isOn(value: String) = when (kind) {
        is Kind.Toggle -> if (kind.numericOnly) (value.toIntOrNull() ?: 0) != 0 else value.lowercase() in listOf("1", "true", "yes", "on")
        Kind.AspectRatio -> Aspect(value).ratio != "4:3"
        else -> value.isNotEmpty() && value != default
    }
}

class Preset(val title: String, val summary: String, val on: List<String>)

/** `[extend_y, ]ratio[, unchanged_sprites][, no_visual_fixes]` */
class Aspect(value: String) {
    private val tokens = value.split(",").map { it.trim() }
    val ratio = tokens.lastOrNull { it in listOf("16:9", "16:10", "18:9") } ?: "4:3"

    /** The value with a wide picture or without one. A ratio that is wide already stays. */
    fun wide(on: Boolean): String {
        val new = if (!on) "4:3" else if (ratio == "4:3") "16:9" else ratio
        return (tokens.filter { it == "extend_y" } + new +
            tokens.filter { on && (it == "unchanged_sprites" || it == "no_visual_fixes") }).joinToString(", ")
    }
}

private val byId = allSettings.associateBy { it.id }
fun setting(id: String) = byId.getValue(id)

/** The list with `button` at `index`. A row that had the button gets the one that was there. */
fun assignButton(button: String, index: Int, list: List<String>) = list.mapIndexed { i, old ->
    if (i == index) button else if (old == button && button.isNotEmpty()) list[index] else old
}

/** The letter that a Nintendo controller has on a button. The file's names go by its place. */
fun nintendoLetter(button: String) = mapOf("A" to "B", "B" to "A", "X" to "Y", "Y" to "X")[button] ?: button

/** Reads and writes `zelda3.user.ini` in the game's folder. Each change saves at once. */
class SettingsStore(val folder: File) {
    private val userIni = folder.resolve("zelda3.user.ini")
    private val template = IniDocument(folder.resolve("zelda3.ini").readText())
    private var document by mutableStateOf(read() ?: template)

    /** Why the last change was not saved, or null. */
    var error by mutableStateOf<String?>(null)
        private set
    val text get() = document.text

    private fun read() = if (userIni.isFile) IniDocument(userIni.readText()) else null

    private fun default(setting: Setting) = template.value(setting.section, setting.key) ?: setting.default

    operator fun get(id: String) = setting(id).let { document.value(it.section, it.key) ?: default(it) }

    operator fun set(id: String, value: String) = write(listOf(id to value))

    private fun write(values: List<Pair<String, String>>) {
        var next = read() ?: document // another store can have changed the file
        for ((id, value) in values) {
            val setting = setting(id)
            next = next.with(setting.section, setting.key, value.takeUnless { setting.optional && it.isBlank() })
        }
        document = next
        val file = File(userIni.path + ".new")
        error = try {
            file.writeText(next.text)
            Files.move(file.toPath(), userIni.toPath(), ATOMIC_MOVE)
            null
        } catch (e: IOException) {
            file.delete()
            "Could not save zelda3.user.ini: ${e.message}"
        }
    }

    /** What the style writes. It keeps details that do not change the style: the aspect ratio's options and a zoom that is on. */
    private fun values(preset: Preset) = managedSettings.map { id ->
        val setting = setting(id)
        val on = id in preset.on
        val now = this[id]
        id to when {
            setting.kind == Kind.AspectRatio -> Aspect(now).wide(on)
            setting.kind is Kind.Toggle -> if (on) "1" else "0"
            !on -> setting.default
            setting.isOn(now) -> now
            else -> if (id == "Features.ZoomOut") "150" else now
        }
    }

    fun apply(preset: Preset) = write(values(preset))

    /** The style that matches the settings, or null for Custom. */
    val preset get() = presets.firstOrNull { preset -> managedSettings.all { setting(it).isOn(this[it]) == it in preset.on } }

    /** The default style in full screen, as the launcher's setup. A settings file that is there stays. */
    fun writeFirstSettings() {
        if (!userIni.exists()) write(values(presets.first()) + ("Graphics.Fullscreen" to "1"))
    }

    /** What a feature needs and does not have. A need that is on gives the needs that it misses. */
    fun missingNeeds(setting: Setting): List<String> = featureNeeds[setting.key].orEmpty().flatMap { (id, text) ->
        val need = setting(id)
        if (need.isOn(this[id])) missingNeeds(need) else listOf(text)
    }.distinct()

    fun isModified(setting: Setting): Boolean {
        fun comparable(value: String) = value.lowercase().filterNot { it.isWhitespace() }
        return comparable(this[setting.id]) != comparable(default(setting))
    }

    fun reset(settings: List<Setting>) = write(settings.map { it.id to default(it) })

    /** The controller button for each button of the game, in the order of `snesButtons`. */
    var buttons: List<String>
        get() {
            val values = this["GamepadMap.Controls"].split(",").map { it.trim() }
            return snesButtons.indices.map { index ->
                val value = values.getOrElse(index) { "" }
                when (value.lowercase()) {
                    "l1" -> "Lb"
                    "r1" -> "Rb"
                    else -> padButtons.firstOrNull { it.first.equals(value, ignoreCase = true) }?.first ?: value
                }
            }
        }
        // The game trims only on the left, so no space goes before a comma.
        set(value) { this["GamepadMap.Controls"] = value.joinToString(", ") }
}
