package com.halaqaty.mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/** What the notification of a live session says, and its one button if any. */
data class LiveRoomNotice(
    val sessionId: String,
    val microphoneOpen: Boolean,
    val channelName: String,
    val title: String,
    val text: String,
    val button: LiveRoomCommand?,
    val buttonLabel: String,
)

/**
 * Keeps a live session heard, and an open microphone open, while the phone is
 * locked or another app is on screen (F-020 FR-017a). Its notification says
 * where the person stands and whether their microphone is open. If the person
 * blocked notifications, the session goes on without it (Karim, 2026-12-23).
 *
 * It never opens or closes the microphone itself: a press unlocks the phone and
 * opens the session page, which acts. It takes the microphone type only while
 * the person has the microphone open.
 */
class LiveRoomService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            // Newer phones let a person swipe it away. Only the words return:
            // asking for the microphone again could lose it while locked.
            ACTION_SHOW_AGAIN -> if (running === this) notice?.let(::post)
            else -> return start()
        }
        if (running == null) stopSelf(startId)
        return START_NOT_STICKY
    }

    private fun start(): Int {
        running = this
        val shown = notice?.let(::display) ?: false
        answerPending(shown)
        if (stopRequested || !shown) finish()
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) = finish()

    override fun onDestroy() {
        if (running === this) running = null
        answerPending(false)
        wakeLock?.takeIf { it.isHeld }?.release()
        wakeLock = null
        super.onDestroy()
    }

    /** Shows [notice] and returns whether its rights were granted. */
    private fun display(notice: LiveRoomNotice): Boolean {
        val playback = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
        val type = when {
            Build.VERSION.SDK_INT < Build.VERSION_CODES.R || !notice.microphoneOpen -> playback
            else -> playback or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
        }
        return try {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, build(notice), type)
            keepAwake()
            true
        } catch (error: RuntimeException) {
            // Android refuses the microphone to an app that is not on screen.
            Log.w(TAG, "Live session notice refused: ${error.javaClass.simpleName}")
            false
        }
    }

    /** Changes only the words, without asking Android for anything again. */
    private fun post(notice: LiveRoomNotice) {
        try {
            manager(this).notify(NOTIFICATION_ID, build(notice))
        } catch (error: RuntimeException) {
            Log.w(TAG, "Live session words refused: ${error.javaClass.simpleName}")
        }
    }

    // With nobody speaking and the microphone closed, nothing else keeps the
    // locked phone from sleeping and dropping the session.
    private fun keepAwake() {
        if (wakeLock != null) return
        wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "halaqaty:liveRoom")
            .apply { acquire(LONGEST_SESSION_MS) }
    }

    private fun build(notice: LiveRoomNotice): Notification {
        val builder = NotificationCompat.Builder(this, channelFor(this, notice.channelName))
            // The title and the button say whether the microphone is open.
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(getColor(R.color.ic_launcher_background))
            .setContentTitle(notice.title)
            .setContentText(notice.text)
            .setContentIntent(press(LiveRoomCommand.SHOW, notice.sessionId))
            .setDeleteIntent(showAgain())
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            // Not on a watch: the button acts only on this phone, unlocked.
            .setLocalOnly(true)
            // Readable on the lock screen: it names no circle and no person.
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        notice.button?.let { command ->
            builder.addAction(
                NotificationCompat.Action.Builder(
                    if (command == LiveRoomCommand.OPEN) R.drawable.ic_mic else R.drawable.ic_listening,
                    notice.buttonLabel,
                    press(command, notice.sessionId),
                ).setAuthenticationRequired(true).build(),
            )
        }
        return builder.build()
    }

    /**
     * Opens the session page, after the phone's unlock when it is locked, with
     * a code that says what was pressed. Android sends nothing if the unlock
     * is cancelled.
     */
    private fun press(command: LiveRoomCommand, sessionId: String) = PendingIntent.getActivity(
        this,
        command.ordinal,
        Intent(this, MainActivity::class.java)
            // Its own action, or a press still waiting for the unlock would
            // carry over to the next session.
            .setAction("$ACTION_PRESS/$sessionId")
            .addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP,
            )
            .putExtra(EXTRA_CODE, codes.codeFor(command, sessionId)),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun showAgain() = PendingIntent.getService(
        this,
        0,
        Intent(this, LiveRoomService::class.java).setAction(ACTION_SHOW_AGAIN),
        PendingIntent.FLAG_IMMUTABLE,
    )

    private fun finish() {
        codes.clear()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
        if (running === this) running = null
    }

    companion object {
        private const val TAG = "LiveRoomService"
        private const val CHANNEL_ID = "live_session"

        /** The first channel. Android 14 and later hide it on the lock screen. */
        private const val OLD_CHANNEL_ID = "live_room"
        private const val NOTIFICATION_ID = 7002
        private const val EXTRA_CODE = "com.halaqaty.mobile.LIVE_ROOM_CODE"
        private const val ACTION_PRESS = "com.halaqaty.mobile.LIVE_ROOM_PRESS"
        private const val ACTION_SHOW_AGAIN = "com.halaqaty.mobile.SHOW_AGAIN"

        /** A forgotten session must not keep the phone awake for ever. */
        private const val LONGEST_SESSION_MS = 6 * 60 * 60 * 1000L

        private var running: LiveRoomService? = null
        private var notice: LiveRoomNotice? = null
        private var stopRequested = false
        private var pending: ((Boolean) -> Unit)? = null

        private val codes = LiveRoomCodes()

        /** Shows [next], starting the service first when needed. */
        fun show(context: Context, next: LiveRoomNotice, answer: (Boolean) -> Unit) {
            notice = next
            stopRequested = false
            running?.let {
                answer(it.display(next))
                return
            }
            answerPending(false)
            pending = answer
            // Before the service starts: Android refuses to delete a channel
            // while a service of the app uses one.
            channelFor(context, next.channelName)
            try {
                ContextCompat.startForegroundService(
                    context,
                    Intent(context, LiveRoomService::class.java),
                )
            } catch (error: RuntimeException) {
                Log.w(TAG, "Live session service refused: ${error.javaClass.simpleName}")
                answerPending(false)
            }
        }

        /** Changes the words only. Does nothing without a running session. */
        fun update(next: LiveRoomNotice) {
            if (notice == null) return
            notice = next
            running?.post(next)
        }

        /**
         * What the notification's press in [intent] asks for, once; null for
         * any other intent. The notification then gets a new code, so the same
         * button works again.
         */
        fun takePress(intent: Intent): LiveRoomPress? {
            val press = codes.take(intent.getStringExtra(EXTRA_CODE)) ?: return null
            running?.let { service -> notice?.let(service::post) }
            return press
        }

        private fun manager(context: Context) =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        /**
         * The channel to use, made or renamed as needed. Normal importance, so
         * that the lock screen shows it, but no sound and no vibration.
         */
        private fun channelFor(context: Context, name: String): String {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return CHANNEL_ID
            val manager = manager(context)
            val old = manager.getNotificationChannel(OLD_CHANNEL_ID)
            if (old != null) {
                val setByUser = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && old.hasUserSetImportance()
                if (isOldChannelChanged(old.importance, setByUser, old.lockscreenVisibility)) {
                    return OLD_CHANNEL_ID
                }
                manager.deleteNotificationChannel(OLD_CHANNEL_ID)
            }
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, name, NotificationManager.IMPORTANCE_DEFAULT).apply {
                    setSound(null, null)
                    enableVibration(false)
                    setShowBadge(false)
                },
            )
            return CHANNEL_ID
        }

        fun stop() {
            codes.clear()
            // A service still starting must show its notice before it may stop.
            stopRequested = true
            running?.finish()
        }

        private fun answerPending(shown: Boolean) {
            val answer = pending
            pending = null
            answer?.invoke(shown)
        }
    }
}
