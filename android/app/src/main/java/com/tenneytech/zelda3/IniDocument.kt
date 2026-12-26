package com.tenneytech.zelda3

/**
 * A zelda3 `.ini` file that keeps every line, comment and blank line. It is the launcher's
 * `IniDocument.swift`, which says how the game reads a file and what an edit changes.
 */
class IniDocument(val text: String) {
    private val lines = text.split("\n")
    private val lineEnd = if (lines.count { it.endsWith("\r") } * 2 > lines.size - 1) "\r" else ""

    private class Line(val section: String? = null, val key: String? = null, val value: String? = null)

    fun value(section: String, key: String): String? = active(section, key).lastOrNull()?.let { parse(lines[it]).value }

    /** The document with `key` set. Null comments the key out. */
    fun with(section: String, key: String, value: String?): IniDocument {
        val clean = value?.filter { it != '#' && it != '\n' && it != '\r' }?.trim()
        val active = active(section, key)
        val next = lines.toMutableList()
        if (active.isNotEmpty()) {
            if (clean == null) active.forEach { next[it] = "#" + next[it] }
            else next[active.last()] = replaced(lines[active.last()], clean)
            return IniDocument(next.joinToString("\n"))
        }
        if (clean == null) return this
        val line = "$key = $clean$lineEnd"
        val commented = lines.indices.firstOrNull { isCommented(it, section, key) }
        val start = lines.indexOfFirst { parse(it).section.equals(section, ignoreCase = true) }
        when {
            commented != null -> next[commented] = line
            start >= 0 -> next.add((lines.indices.lastOrNull { sections[it] == start && parse(lines[it]).key != null } ?: start) + 1, line)
            else -> next.addAll(next.size - 1, listOf(lineEnd, "[$section]$lineEnd", line))
        }
        return IniDocument(next.joinToString("\n"))
    }

    /** For each line, the line of the section's header above it, or -1. */
    private val sections by lazy {
        var header = -1
        lines.mapIndexed { index, line -> if (parse(line).section != null) header = index; header }
    }

    private fun isIn(index: Int, section: String) =
        sections[index] >= 0 && parse(lines[sections[index]]).section.equals(section, ignoreCase = true)

    private fun active(section: String, key: String) =
        lines.indices.filter { isIn(it, section) && parse(lines[it]).key.equals(key, ignoreCase = true) }

    /** A `# key = value` line. */
    private fun isCommented(index: Int, section: String, key: String): Boolean {
        val line = lines[index].trim()
        return line.startsWith("#") && isIn(index, section) && parse(line.trimStart('#', ' ', '\t')).key.equals(key, ignoreCase = true)
    }

    private fun parse(line: String): Line {
        val content = line.substringBefore('#').trim()
        return when {
            content.startsWith("[") -> Line(section = content.drop(1).substringBefore(']'))
            content.startsWith("!") || '=' !in content -> Line()
            else -> Line(key = content.substringBefore('=').trim(), value = content.substringAfter('=').trim())
        }
    }

    /** The line with another value. The spacing and a comment after the value stay. */
    private fun replaced(line: String, value: String): String {
        val rest = line.substringAfter('=')
        val spacing = rest.takeWhile { it == ' ' || it == '\t' }
        val hash = rest.indexOf('#')
        val comment = if (hash >= 0) " " + rest.substring(hash) else if (line.endsWith("\r")) "\r" else ""
        val gap = spacing.ifEmpty { if (rest.substringBefore('#').isBlank()) " " else "" }
        return line.substringBefore('=') + "=" + gap + value + comment
    }
}
