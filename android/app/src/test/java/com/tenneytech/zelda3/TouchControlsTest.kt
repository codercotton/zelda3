package com.tenneytech.zelda3

import org.junit.Assert.assertEquals
import org.junit.Test

class TouchControlsTest {
    @Test fun `only a tablet starts with no controls on the screen`() {
        assertEquals("a phone", TouchControls.Automatic, TouchControls.first(411, false))
        assertEquals("a tablet", TouchControls.Off, TouchControls.first(800, false))
        assertEquals("a phone that is unfolded", TouchControls.Automatic, TouchControls.first(700, true))
    }
}
