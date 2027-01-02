package com.follow.clash

import com.follow.clash.models.SharedState
import org.junit.Assert.assertEquals
import org.junit.Test

class TileLabelTest {
    private val appName = "FlClash Fork"

    @Test
    fun `a running tile shows the running profile name`() {
        assertEquals("Work", tileLabel(TileLook.RUNNING, "Work", appName))
    }

    @Test
    fun `a name is shown without the padding around it`() {
        assertEquals("Work", tileLabel(TileLook.RUNNING, "  Work ", appName))
    }

    @Test
    fun `paused and stopped tiles show the app name`() {
        assertEquals(appName, tileLabel(TileLook.PAUSED, "Work", appName))
        assertEquals(appName, tileLabel(TileLook.STOPPED, "Work", appName))
    }

    @Test
    fun `an empty or default profile name shows the app name`() {
        assertEquals(appName, tileLabel(TileLook.RUNNING, "", appName))
        assertEquals(appName, tileLabel(TileLook.RUNNING, "   ", appName))
        assertEquals(appName, tileLabel(TileLook.RUNNING, SharedState().currentProfileName, appName))
    }
}
