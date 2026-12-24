package com.halaqaty.mobile

import android.app.NotificationManager
import android.media.AudioManager
import android.service.notification.NotificationListenerService.Ranking
import java.util.UUID

/** What a press on the live session's notification asks for. */
enum class LiveRoomCommand { SHOW, OPEN, CLOSE }

/** One press, for one session only. */
data class LiveRoomPress(val command: LiveRoomCommand, val sessionId: String)

/**
 * The codes behind the notification's touch and buttons (F-020 FR-017a).
 *
 * Any app can start the main screen, so a plain "open the microphone" could
 * come from another one. A random code, kept only in memory, works once and
 * for one session; anything else only opens the app.
 */
class LiveRoomCodes {
    private val waiting = mutableMapOf<LiveRoomPress, String>()

    /** The code of [command]. It stays the same until it is used or cleared. */
    fun codeFor(command: LiveRoomCommand, sessionId: String): String {
        waiting.keys.removeAll { it.sessionId != sessionId }
        return waiting.getOrPut(LiveRoomPress(command, sessionId)) { UUID.randomUUID().toString() }
    }

    /** Uses up [code] and gives what it stands for, or null for any other. */
    fun take(code: String?): LiveRoomPress? {
        val press = waiting.entries.firstOrNull { it.value == code }?.key ?: return null
        waiting.remove(press)
        return press
    }

    fun clear() = waiting.clear()
}

/** Holds a press until the app is on screen and the phone is unlocked. */
class LiveRoomPressGate(
    private val isOnScreen: () -> Boolean,
    private val isLocked: () -> Boolean,
    private val deliver: (LiveRoomPress) -> Unit,
) {
    private var held: LiveRoomPress? = null

    fun hold(press: LiveRoomPress) {
        held = press
    }

    fun drop() {
        held = null
    }

    /**
     * The app was hidden. Leaving it means the press no longer counts, but
     * while the lock goes away Android itself hides the app for a moment.
     */
    fun hidden() {
        if (!isLocked()) drop()
    }

    /** Delivers the held press if it may act now. Returns whether one still waits. */
    fun tryDeliver(): Boolean {
        val press = held ?: return false
        if (!isOnScreen() || isLocked()) return true
        held = null
        deliver(press)
        return false
    }
}

/**
 * Whether the person changed the first, quiet notification channel. Then it
 * stays in use, because a new one would undo their choice.
 */
fun isOldChannelChanged(importance: Int, importanceSetByUser: Boolean, lockScreen: Int): Boolean =
    importance != NotificationManager.IMPORTANCE_LOW ||
        importanceSetByUser ||
        lockScreen != Ranking.VISIBILITY_NO_OVERRIDE

/**
 * Whether a call or another app holds the audio (F-020 FR-017). The
 * in-communication [mode] says nothing: the media library sets it for our own
 * session. [claim] asks for the audio, and is not called when the answer is
 * already known.
 */
fun isAudioTaken(mode: Int, isBorrowed: Boolean, claim: () -> Boolean): Boolean =
    mode == AudioManager.MODE_RINGTONE ||
        mode == AudioManager.MODE_IN_CALL ||
        isBorrowed ||
        !claim()
