package com.halaqaty.mobile

import androidx.core.content.FileProvider
import java.io.File
import java.io.IOException
import java.util.UUID

/**
 * F-011 FR-016: report pictures on their way to another app. They live in the
 * app's private cache, and another app can read only the one it is given.
 */
class SharedReports(
    private val folder: File,
    private val now: () -> Long = System::currentTimeMillis,
) {
    /**
     * Writes a picture in a place of its own, so that a later one never
     * replaces a picture still being read. The name says nothing about anyone.
     */
    fun add(png: ByteArray): File {
        val place = File(folder, UUID.randomUUID().toString())
        if (!place.mkdirs()) throw IOException("shared report folder")
        return File(place, FILE_NAME).apply { writeBytes(png) }
    }

    /** Deletes pictures of this age or more. A clock set back counts as old. */
    fun clear(olderThanMs: Long) {
        folder.listFiles()?.forEach {
            if (now() - it.lastModified() !in 0 until olderThanMs) it.deleteRecursively()
        }
    }

    companion object {
        /** Also named in res/xml/shared_reports.xml. */
        const val FOLDER = "shared_reports"
        const val FILE_NAME = "halaqaty-report.png"
    }
}

/** Its own class, so that it never meets the provider of a package. */
class ReportFileProvider : FileProvider()
