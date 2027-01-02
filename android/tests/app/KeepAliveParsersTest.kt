package com.follow.clash.shizuku

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class KeepAliveParsersTest {
    private val pkg = "com.follow.clash.fork"
    private val op = "RUN_IN_BACKGROUND"

    @Test
    fun `a uid mode of ignore is not allowed by the No operations line under it`() {
        val verdict = parseAppOp(op, "Uid mode: RUN_IN_BACKGROUND: ignore\nNo operations.")
        assertFalse(verdict.verified)
        assertFalse(verdict.unknown)
        assertEquals("ignore", verdict.display)
    }

    @Test
    fun `a package mode of deny is not allowed by a default allow further down`() {
        val verdict = parseAppOp(op, "RUN_IN_BACKGROUND: deny\nDefault mode: allow")
        assertFalse(verdict.verified)
        assertEquals("deny", verdict.display)
    }

    @Test
    fun `the uid mode outranks the package mode`() {
        val output = "Uid mode: RUN_IN_BACKGROUND: allow\nRUN_IN_BACKGROUND: ignore; time=+1m"
        assertTrue(parseAppOp(op, output).verified)
        val reversed = "Uid mode: RUN_IN_BACKGROUND: ignore\nRUN_IN_BACKGROUND: allow; time=+1m"
        assertFalse(parseAppOp(op, reversed).verified)
    }

    @Test
    fun `a default uid mode falls through to the package mode`() {
        val ignored = parseAppOp(op, "Uid mode: RUN_IN_BACKGROUND: default\nRUN_IN_BACKGROUND: ignore")
        assertFalse(ignored.verified)
        assertEquals("ignore", ignored.display)
        val allowed = parseAppOp(op, "Uid mode: RUN_IN_BACKGROUND: default\nRUN_IN_BACKGROUND: allow")
        assertTrue(allowed.verified)
        assertEquals("allow", allowed.display)
    }

    @Test
    fun `an explicit allow is verified with or without a time suffix`() {
        assertTrue(parseAppOp(op, "RUN_IN_BACKGROUND: allow").verified)
        assertTrue(parseAppOp(op, "RUN_IN_BACKGROUND: allow; time=+2d3h (running)").verified)
        assertTrue(parseAppOp(op, "Uid mode: RUN_IN_BACKGROUND: allow").verified)
    }

    @Test
    fun `the default mode allows only when it says allow`() {
        assertTrue(parseAppOp(op, "RUN_IN_BACKGROUND: default\nDefault mode: allow").verified)
        val denied = parseAppOp(op, "RUN_IN_BACKGROUND: default\nDefault mode: ignore")
        assertFalse(denied.verified)
        assertEquals("default", denied.display)
        assertFalse(parseAppOp(op, "RUN_IN_BACKGROUND: default").verified)
    }

    @Test
    fun `an op that was never touched prints No operations and is at its allowing default`() {
        assertTrue(parseAppOp(op, "No operations.").verified)
        assertTrue(parseAppOp(op, "Default mode: allow").verified)
    }

    @Test
    fun `foreground and errored modes are not allowed`() {
        assertFalse(parseAppOp(op, "RUN_IN_BACKGROUND: foreground").verified)
        assertFalse(parseAppOp(op, "RUN_IN_BACKGROUND: errored").verified)
    }

    @Test
    fun `another op in the output does not decide this one`() {
        val output = "RUN_ANY_IN_BACKGROUND: ignore\nRUN_IN_BACKGROUND: allow"
        assertTrue(parseAppOp(op, output).verified)
        assertFalse(parseAppOp("RUN_ANY_IN_BACKGROUND", output).verified)
    }

    @Test
    fun `empty output is unknown rather than denied`() {
        val verdict = parseAppOp(op, "  \n")
        assertFalse(verdict.verified)
        assertTrue(verdict.unknown)
    }

    @Test
    fun `the whitelist finds the package in the first middle and last line`() {
        val lines = listOf("system-excidle,android,1000", "user,$pkg,10123", "user,other.app,10124")
        assertTrue(parseDeviceIdle(pkg, lines.joinToString("\n"), truncated = false).verified)
        assertTrue(parseDeviceIdle(pkg, "user,$pkg,10123\nuser,b,1", truncated = false).verified)
        assertTrue(parseDeviceIdle(pkg, "user,a,1\nuser,b,2\nuser,$pkg,10123\n", truncated = false).verified)
    }

    @Test
    fun `a hit at the tail of a long list is found`() {
        val filler = (1..60_000).joinToString("\n") { "user,filler.app$it,$it" }
        assertTrue(filler.length > 32_768)
        assertTrue(parseDeviceIdle(pkg, "$filler\nuser,$pkg,10123", truncated = false).verified)
    }

    @Test
    fun `a longer package name is not the package`() {
        val verdict = parseDeviceIdle(pkg, "user,$pkg.dev,10123\nuser,x.$pkg,10124", truncated = false)
        assertFalse(verdict.verified)
        assertFalse(verdict.unknown)
        assertEquals("未在白名单中", verdict.display)
    }

    @Test
    fun `a cut list without the package is unknown not missing`() {
        val verdict = parseDeviceIdle(pkg, "user,a,1\nuser,b,2", truncated = true)
        assertFalse(verdict.verified)
        assertTrue(verdict.unknown)
        assertEquals("未知", verdict.display)
        assertTrue(verdict.unknownReason.contains("截断"))
    }

    @Test
    fun `a cut partial trailing line matching the package prefix is unknown not verified`() {
        val verdict = parseDeviceIdle(pkg, "user,a,1\nuser,$pkg", truncated = true)
        assertFalse(verdict.verified)
        assertTrue(verdict.unknown)
        assertEquals("未知", verdict.display)
    }

    @Test
    fun `a cut list that still holds the package is verified`() {
        assertTrue(parseDeviceIdle(pkg, "user,$pkg,10123\nuser,b", truncated = true).verified)
    }

    @Test
    fun `the standby bucket is verified for exempted and active only`() {
        assertTrue(parseStandbyBucket("10\n").verified)
        assertTrue(parseStandbyBucket("5").verified)
        assertTrue(parseStandbyBucket("active").verified)
        val working = parseStandbyBucket("20")
        assertFalse(working.verified)
        assertEquals("working_set (20)", working.display)
        assertFalse(parseStandbyBucket("45").verified)
    }

    @Test
    fun `an empty standby bucket answer is unknown`() {
        val verdict = parseStandbyBucket(" \n")
        assertFalse(verdict.verified)
        assertTrue(verdict.unknown)
    }
}
