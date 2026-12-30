package com.follow.clash

import org.junit.Assert.assertEquals
import org.junit.Test

class TileLabelTest {
    private val appName = "FlClash Fork"

    @Test
    fun `an active tile shows the running profile name`() {
        assertEquals("Work", tileLabel(TileState.ACTIVE, "Work", appName))
    }

    @Test
    fun `inactive unavailable empty and default names show the app name`() {
        assertEquals(appName, tileLabel(TileState.INACTIVE, "Work", appName))
        assertEquals(appName, tileLabel(TileState.UNAVAILABLE, "Work", appName))
        assertEquals(appName, tileLabel(TileState.ACTIVE, "", appName))
        assertEquals(appName, tileLabel(TileState.ACTIVE, "   ", appName))
        assertEquals(appName, tileLabel(TileState.ACTIVE, "FlClash", appName))
    }
}
