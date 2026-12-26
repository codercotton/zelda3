package com.tenneytech.zelda3

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** A button of the on-screen controls: its bit of the game's joypad, its middle and its size in dp. */
class PadKey(val name: String, val bit: Int, val x: Float, val y: Float, val width: Float, val height: Float)

/**
 * The places of the on-screen controls in a window, in dp: `ControlsView` of
 * ios/Zelda3/TouchControls.swift. `left` and `right` are the camera's space.
 */
class PadLayout(val width: Float, val height: Float, val left: Float = 0f, val right: Float = 0f) {
    /** The width of a round button. The rest follows from it. */
    val unit = min(60f, min(height / 6.5f, (width - left - right) / 12))
    val padX = left + unit * 1.6f
    /** The thumbs' place: 28% up the screen, or as low as a small screen needs. */
    val padY = height - max(unit * 1.6f, height * 0.28f)

    val keys = run {
        val buttonsX = width - right - unit * 1.6f
        val step = unit * 0.95f
        fun key(name: String, bit: Int, x: Float, y: Float, w: Float = 1f, h: Float = 1f) = PadKey(name, bit, x, y, unit * w, unit * h)
        listOf(
            key("Up", 16, padX, padY - step), key("Down", 32, padX, padY + step),
            key("Left", 64, padX - step, padY), key("Right", 128, padX + step, padY),
            key("X", 512, buttonsX, padY - step), key("B", 1, buttonsX, padY + step),
            key("Y", 2, buttonsX - step, padY), key("A", 256, buttonsX + step, padY),
            key("L", 1024, padX, padY - unit * 2.1f, 1.6f, 0.65f), key("R", 2048, buttonsX, padY - unit * 2.1f, 1.6f, 0.65f),
            key("Select", 4, padX + unit * 2.4f, height - unit * 0.4f, 1.2f, 0.5f),
            key("Start", 8, buttonsX - unit * 2.4f, height - unit * 0.4f, 1.2f, 0.5f),
        )
    }

    fun isOnPad(x: Float, y: Float) = hypot(x - padX, y - padY) < unit * 1.7f

    /** The button under the finger, with some space around it. The D-pad has its own rule. */
    fun button(x: Float, y: Float): Int {
        val near = unit * 0.15f
        return keys.drop(4).firstOrNull { abs(x - it.x) <= it.width / 2 + near && abs(y - it.y) <= it.height / 2 + near }?.bit ?: 0
    }

    /** The direction from the D-pad's middle. */
    fun direction(x: Float, y: Float): Int {
        if (hypot(x - padX, y - padY) < unit * 0.25f) return 0
        return directions[(atan2(y - padY, x - padX) / (PI / 4)).roundToInt() and 7]
    }

    fun hits(x: Float, y: Float) = isOnPad(x, y) || button(x, y) != 0

    private companion object {
        /** Clockwise from the right. */
        val directions = listOf(128, 128 or 32, 32, 32 or 64, 64, 64 or 16, 16, 16 or 128)
    }
}

/** What each finger holds. The finger that starts on the D-pad steers until it lifts. */
class Fingers(private val layout: PadLayout) {
    private val bits = mutableMapOf<Int, Int>()
    private var padFinger: Int? = null

    val held get() = bits.values.fold(0, Int::or)

    fun down(id: Int, x: Float, y: Float) {
        if (padFinger == null && layout.isOnPad(x, y)) padFinger = id
        move(id, x, y)
    }

    fun move(id: Int, x: Float, y: Float) {
        bits[id] = if (id == padFinger) layout.direction(x, y) else layout.button(x, y)
    }

    fun up(id: Int) {
        bits.remove(id)
        if (id == padFinger) padFinger = null
    }

    fun clear() {
        bits.clear()
        padFinger = null
    }
}
