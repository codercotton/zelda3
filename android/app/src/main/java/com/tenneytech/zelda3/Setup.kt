package com.tenneytech.zelda3

import android.content.Context
import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.security.MessageDigest

/** "The Legend of Zelda: A Link to the Past (USA)": `RomCheck.swift`, `assets/util.py`. */
private const val US_ROM = "6D4F10A8B10E10DBE624CB23CF03B88BB8252973"

/** The SHA-1 without a 512-byte copier header. */
fun romHash(rom: ByteArray): String {
    val start = if (rom.size and 0xFFFFF == 0x200) 0x200 else 0
    return MessageDigest.getInstance("SHA-1").apply { update(rom, start, rom.size - start) }.digest().joinToString("") { "%02X".format(it) }
}

/** Sets the game's folder up with the ROM. False, with nothing changed, when it is not the right one. */
fun installRom(rom: ByteArray, folder: File): Boolean {
    if (romHash(rom) != US_ROM) return false
    folder.resolve("zelda3.sfc").writeBytes(rom)
    folder.resolve("zelda3_assets.dat").delete() // The game makes it when it is missing.
    SettingsStore(folder).writeFirstSettings()
    return true
}

/** Sets the game up with the file. Returns the problem, or null. */
suspend fun Context.useRom(file: Uri): String? = withContext(Dispatchers.IO) {
    try {
        if (installRom(readSmallFile(file), filesDir)) null else "This is not the US version, so the game cannot use it."
    } catch (e: IOException) {
        "This file cannot be read. ${e.message}"
    }
}
