package com.tenneytech.zelda3

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.hypot

/** The rules of the on-screen controls (docs/ipad-build.md, "On-screen controls"). */
class PadLayoutTest {
    /** A phone on its side: 800 x 360 dp, with a camera at the left. */
    private val phone = PadLayout(800f, 360f, left = 40f)
    private val up = 16; private val down = 32; private val left = 64; private val right = 128

    private fun PadLayout.middle(name: String) = keys.first { it.name == name }

    @Test fun everyButtonIsOnTheScreenAndClearOfTheCamera() {
        for (layout in listOf(phone, PadLayout(1280f, 800f), PadLayout(600f, 300f), PadLayout(673f, 841f))) {
            for (key in layout.keys) {
                assertTrue(key.name, key.x - key.width / 2 >= layout.left && key.x + key.width / 2 <= layout.width - layout.right)
                assertTrue(key.name, key.y - key.height / 2 >= 0 && key.y + key.height / 2 <= layout.height)
            }
        }
    }

    @Test fun noButtonLiesOnAnother() {
        val keys = phone.keys
        for (a in keys) for (b in keys) if (a !== b) {
            assertTrue("${a.name} ${b.name}", hypot(a.x - b.x, a.y - b.y) > minOf(a.height, b.height) * 0.9f)
        }
    }

    @Test fun eachButtonGivesItsBit() {
        val bits = mapOf("X" to 512, "B" to 1, "Y" to 2, "A" to 256, "L" to 1024, "R" to 2048, "Select" to 4, "Start" to 8)
        for ((name, bit) in bits) phone.middle(name).let { assertEquals(name, bit, Fingers(phone).apply { down(0, it.x, it.y) }.held) }
        assertEquals(0, Fingers(phone).apply { down(0, 400f, 100f) }.held)
    }

    @Test fun thePadHasEightDirections() {
        val x = phone.padX; val y = phone.padY; val far = phone.unit
        val wanted = listOf(1 to 0 to right, 1 to 1 to (right or down), 0 to 1 to down, -1 to 1 to (down or left),
            -1 to 0 to left, -1 to -1 to (left or up), 0 to -1 to up, 1 to -1 to (up or right))
        for ((way, bits) in wanted) {
            assertEquals("$way", bits, Fingers(phone).apply { down(0, x + way.first * far, y + way.second * far) }.held)
        }
        assertEquals("the middle", 0, Fingers(phone).apply { down(0, x, y) }.held)
    }

    @Test fun aThumbSteersAlsoWhenItSlidesOffThePad() {
        val fingers = Fingers(phone)
        fingers.down(0, phone.padX, phone.padY)
        fingers.move(0, phone.padX + phone.unit * 6, phone.padY)
        assertEquals(right, fingers.held)
        fingers.up(0)
        assertEquals(0, fingers.held)
    }

    @Test fun aThumbRollsFromOneButtonToTheNext() {
        val fingers = Fingers(phone)
        val b = phone.middle("B"); val y = phone.middle("Y")
        fingers.down(0, phone.padX - phone.unit, phone.padY)
        fingers.down(1, b.x, b.y)
        assertEquals(left or 1, fingers.held)
        fingers.move(1, y.x, y.y)
        assertEquals(left or 2, fingers.held)
        fingers.up(1)
        assertEquals(left, fingers.held)
        fingers.clear()
        assertEquals(0, fingers.held)
    }

    @Test fun aTouchBesideTheControlsMissesThem() {
        assertTrue(phone.hits(phone.padX, phone.padY))
        phone.middle("A").let { assertTrue(phone.hits(it.x, it.y)) }
        assertEquals(false, phone.hits(400f, 100f))
    }
}
