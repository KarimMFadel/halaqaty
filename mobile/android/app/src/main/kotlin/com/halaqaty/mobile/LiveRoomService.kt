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
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/** What the notification of a live session says. */
data class LiveRoomNotice(
    val microphoneOpen: Boolean,
    val channelName: String,
    val title: String,
    val text: String,
    val muteLabel: String,
)

/**
 * Keeps a live session heard, and an open microphone open, while the phone is
 * locked or another app is on screen (F-020 FR-017a). It always shows a
 * notification, and says so when the microphone is open.
 *
 * It never opens the microphone itself, and it takes the microphone type only
 * while the person has it open.
 */
class LiveRoomService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_MUTE -> onMute?.invoke()
            // Newer phones let a person swipe it away; the microphone must not
            // stay open without it.
            ACTION_SHOW_AGAIN -> if (running === this && notice?.let(::display) == false) onMute?.invoke()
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
            // An open microphone that nobody can see is not kept.
            !notice.microphoneOpen || isNoticeVisible()
        } catch (error: RuntimeException) {
            // Android refuses the microphone to an app that is not on screen.
            Log.w(TAG, "Live session notice refused: ${error.javaClass.simpleName}")
            false
        }
    }

    private fun isNoticeVisible(): Boolean {
        val manager = NotificationManagerCompat.from(this)
        val channel = manager.getNotificationChannelCompat(CHANNEL_ID)
        return manager.areNotificationsEnabled() &&
            channel?.importance != NotificationManagerCompat.IMPORTANCE_NONE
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
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Low importance: visible all the time, without a sound.
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        notice.channelName,
                        NotificationManager.IMPORTANCE_LOW,
                    ),
                )
        }
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java)
                .setAction(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(if (notice.microphoneOpen) R.drawable.ic_mic else R.drawable.ic_listening)
            .setContentTitle(notice.title)
            .setContentText(notice.text)
            .setContentIntent(open)
            .setDeleteIntent(command(ACTION_SHOW_AGAIN, 2))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            // Readable on the lock screen: it names no circle and no person.
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        if (notice.microphoneOpen) {
            builder.addAction(R.drawable.ic_mic, notice.muteLabel, command(ACTION_MUTE, 1))
        }
        return builder.build()
    }

    private fun command(action: String, requestCode: Int) = PendingIntent.getService(
        this,
        requestCode,
        Intent(this, LiveRoomService::class.java).setAction(action),
        PendingIntent.FLAG_IMMUTABLE,
    )

    private fun finish() {
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
        if (running === this) running = null
    }

    companion object {
        private const val TAG = "LiveRoomService"
        private const val CHANNEL_ID = "live_room"
        private const val NOTIFICATION_ID = 7002
        private const val ACTION_MUTE = "com.halaqaty.mobile.MUTE"
        private const val ACTION_SHOW_AGAIN = "com.halaqaty.mobile.SHOW_AGAIN"

        /** A forgotten session must not keep the phone awake for ever. */
        private const val LONGEST_SESSION_MS = 6 * 60 * 60 * 1000L

        private var running: LiveRoomService? = null
        private var notice: LiveRoomNotice? = null
        private var stopRequested = false
        private var pending: ((Boolean) -> Unit)? = null

        /** Called when the person closes the microphone from the notification. */
        var onMute: (() -> Unit)? = null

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

        fun stop() {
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
