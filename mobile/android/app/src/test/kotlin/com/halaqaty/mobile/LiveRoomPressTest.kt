package com.halaqaty.mobile

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** F-020 FR-017a: what a press on the live session's notification may do. */
class LiveRoomPressTest {
    private val codes = LiveRoomCodes()

    @Test
    fun `a code gives its command and session, once`() {
        val code = codes.codeFor(LiveRoomCommand.OPEN, "session-1")

        assertEquals(LiveRoomPress(LiveRoomCommand.OPEN, "session-1"), codes.take(code))
        assertNull(codes.take(code))
    }

    @Test
    fun `anything else gives nothing`() {
        codes.codeFor(LiveRoomCommand.OPEN, "session-1")

        assertNull(codes.take(null))
        assertNull(codes.take(""))
        assertNull(codes.take("OPEN"))
    }

    @Test
    fun `a change of words keeps the code of a press waiting for the unlock`() {
        val code = codes.codeFor(LiveRoomCommand.CLOSE, "session-1")

        assertEquals(code, codes.codeFor(LiveRoomCommand.CLOSE, "session-1"))
    }

    @Test
    fun `after a press the same button gets a new code`() {
        val used = codes.codeFor(LiveRoomCommand.OPEN, "session-1")
        codes.take(used)

        assertNotEquals(used, codes.codeFor(LiveRoomCommand.OPEN, "session-1"))
        assertNull(codes.take(used))
    }

    @Test
    fun `open, close and the touch have codes of their own`() {
        val all = LiveRoomCommand.entries.map { codes.codeFor(it, "session-1") }

        assertEquals(all.size, all.toSet().size)
    }

    @Test
    fun `an old press does nothing after its session ended`() {
        val code = codes.codeFor(LiveRoomCommand.OPEN, "session-1")
        codes.clear()

        assertNull(codes.take(code))
    }

    @Test
    fun `an old press does nothing in another session`() {
        val old = codes.codeFor(LiveRoomCommand.OPEN, "session-1")
        codes.codeFor(LiveRoomCommand.OPEN, "session-2")

        assertNull(codes.take(old))
    }

    @Test
    fun `a press waits until the app is on screen and the phone is unlocked`() {
        val delivered = mutableListOf<LiveRoomPress>()
        var onScreen = false
        var locked = true
        val gate = LiveRoomPressGate({ onScreen }, { locked }, delivered::add)

        gate.hold(PRESS)
        assertTrue(gate.tryDeliver())
        onScreen = true
        assertTrue(gate.tryDeliver())
        assertTrue(delivered.isEmpty())

        locked = false
        assertFalse(gate.tryDeliver())
        assertFalse(gate.tryDeliver())
        assertEquals(listOf(PRESS), delivered)
    }

    @Test
    fun `a press is dropped when the app is hidden first`() {
        val delivered = mutableListOf<LiveRoomPress>()
        var onScreen = false
        val gate = LiveRoomPressGate({ onScreen }, { false }, delivered::add)

        gate.hold(PRESS)
        gate.hidden()
        onScreen = true

        assertFalse(gate.tryDeliver())
        assertTrue(delivered.isEmpty())
    }

    @Test
    fun `hidden while the lock goes away, a press still counts`() {
        val delivered = mutableListOf<LiveRoomPress>()
        var locked = true
        val gate = LiveRoomPressGate({ true }, { locked }, delivered::add)

        gate.hold(PRESS)
        gate.hidden()
        locked = false
        gate.tryDeliver()

        assertEquals(listOf(PRESS), delivered)
    }

    @Test
    fun `an old channel is kept only when the person changed it`() {
        assertFalse(isOldChannelChanged(LOW, importanceSetByUser = false, lockScreen = NO_CHOICE))

        assertTrue(isOldChannelChanged(BLOCKED, importanceSetByUser = false, lockScreen = NO_CHOICE))
        assertTrue(isOldChannelChanged(LOW, importanceSetByUser = true, lockScreen = NO_CHOICE))
        assertTrue(isOldChannelChanged(LOW, importanceSetByUser = false, lockScreen = SECRET))
    }

    @Test
    fun `a call or a borrowed audio is taken, without asking for it`() {
        val neverAsked = { error("asked for the audio") }

        assertTrue(isAudioTaken(RINGING, isBorrowed = false, claim = neverAsked))
        assertTrue(isAudioTaken(PHONE_CALL, isBorrowed = false, claim = neverAsked))
        assertTrue(isAudioTaken(OUR_SESSION, isBorrowed = true, claim = neverAsked))
    }

    @Test
    fun `otherwise the audio is taken only when the phone refuses it`() {
        assertFalse(isAudioTaken(OUR_SESSION, isBorrowed = false) { true })
        assertTrue(isAudioTaken(OUR_SESSION, isBorrowed = false) { false })
    }

    private companion object {
        val PRESS = LiveRoomPress(LiveRoomCommand.OPEN, "session-1")

        // The values of NotificationManager and Notification.
        const val BLOCKED = 0
        const val LOW = 2
        const val NO_CHOICE = -1000
        const val SECRET = -1

        // The modes of AudioManager. The media library sets the last one.
        const val RINGING = 1
        const val PHONE_CALL = 2
        const val OUR_SESSION = 3
    }
}
