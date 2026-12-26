package com.halaqaty.mobile

import java.io.File
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** F-011 FR-016 and FR-017: where a shared picture is, its name, and its end. */
class SharedReportsTest {
    @get:Rule
    val cache = TemporaryFolder()

    private val folder get() = File(cache.root, SharedReports.FOLDER)
    private var clock = System.currentTimeMillis()
    private val reports by lazy { SharedReports(folder) { clock } }
    private val picture = byteArrayOf(1, 2, 3)

    @Test
    fun `a picture is written whole, under a name that says nothing`() {
        val file = reports.add(picture)

        assertArrayEquals(picture, file.readBytes())
        assertEquals("halaqaty-report.png", file.name)
        assertEquals(folder, file.parentFile?.parentFile)
    }

    @Test
    fun `a second picture leaves the first one readable`() {
        val first = reports.add(picture)
        val second = reports.add(byteArrayOf(4))

        assertNotEquals(first, second)
        assertArrayEquals(picture, first.readBytes())
    }

    @Test
    fun `only pictures of the given age are deleted`() {
        val old = reports.add(picture)
        old.parentFile!!.setLastModified(clock - 600_000)
        val recent = reports.add(picture)
        recent.parentFile!!.setLastModified(clock - 599_000)

        reports.clear(olderThanMs = 600_000)

        assertFalse(old.exists())
        assertTrue(recent.exists())
    }

    @Test
    fun `an age of zero deletes everything`() {
        reports.add(picture)

        reports.clear(olderThanMs = 0)

        assertEquals(0, folder.listFiles()!!.size)
    }

    @Test
    fun `a clock set back does not keep a picture`() {
        reports.add(picture)
        clock -= 86_400_000

        reports.clear(olderThanMs = 600_000)

        assertEquals(0, folder.listFiles()!!.size)
    }

    @Test
    fun `nothing was ever shared`() {
        reports.clear(olderThanMs = 0)

        assertFalse(folder.exists())
    }
}
