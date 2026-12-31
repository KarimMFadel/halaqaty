package com.halaqaty.mobile

import android.Manifest
import android.app.KeyguardManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    private var pendingMicrophoneResult: MethodChannel.Result? = null

    // F-020 FR-017: a call or another app taking the audio, without a phone
    // permission. Our own focus request is how a loss is noticed, because the
    // media library listens to its own with an empty listener.
    private var interruptionSink: EventChannel.EventSink? = null
    private var focusRequest: AudioFocusRequest? = null

    // Another app took the audio for a while, such as a call, and has not
    // given it back.
    private var isAudioBorrowed = false

    // F-020 FR-017a: a press on the live session's notification.
    private var pressSink: EventChannel.EventSink? = null
    private var isOnScreen = false
    private val pressTimer = Handler(Looper.getMainLooper())
    private val pressGate = LiveRoomPressGate(
        isOnScreen = { isOnScreen },
        isLocked = { (getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked },
        deliver = {
            pressSink?.success(mapOf("command" to it.command.name.lowercase(), "sessionId" to it.sessionId))
        },
    )
    private var callModeListener: AudioManager.OnModeChangedListener? = null
    private val audioManager get() = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            // A short sound only asks to lower the volume: ignored.
            AudioManager.AUDIOFOCUS_GAIN -> isAudioBorrowed = false
            AudioManager.AUDIOFOCUS_LOSS, AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                isAudioBorrowed = change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT
                interruptionSink?.success("focusLost")
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // F-019 FR-042: the opening screen starts as the same pale logo, so the
        // system's own fade and shrink would only show a jump.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            splashScreen.setOnExitAnimationListener { it.remove() }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/microphone_permission",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "request" -> requestMicrophone(result)
                "openSettings" -> openAppSettings(result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/time_zone",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "get" -> result.success(TimeZone.getDefault().id)
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/app_store",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> openStore(call.arguments as String, result)
                else -> result.notImplemented()
            }
        }
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/audio_interruptions",
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                interruptionSink = events
                claimAudioFocus()
                watchCallMode()
            }

            override fun onCancel(arguments: Any?) {
                interruptionSink = null
                releaseAudioFocus()
                stopWatchingCallMode()
            }
        })
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/audio_focus",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "reclaim" -> {
                    if (interruptionSink != null) claimAudioFocus()
                    result.success(null)
                }
                "isTaken" -> result.success(isAudioTaken())
                else -> result.notImplemented()
            }
        }
        configureLiveRoomService(flutterEngine)
        configureReportShare(flutterEngine)
    }

    /** F-011: hands a report's picture to the phone's own share list. */
    private fun configureReportShare(flutterEngine: FlutterEngine) {
        val reports = SharedReports(File(cacheDir, SharedReports.FOLDER))
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/report_share",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "share" -> shareReport(reports, call.arguments as ByteArray, result)
                "clear" -> {
                    reports.clear(olderThanMs = (call.arguments as Number).toLong())
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun shareReport(reports: SharedReports, png: ByteArray, result: MethodChannel.Result) {
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.reports", reports.add(png))
            val send = Intent(Intent.ACTION_SEND)
                .setType("image/png")
                .putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            // Gives the share list itself the right to show the picture.
            send.clipData = ClipData.newRawUri(null, uri)
            startActivity(Intent.createChooser(send, null))
            result.success(null)
        } catch (error: IOException) {
            result.error("picture_not_written", null, null)
        } catch (error: ActivityNotFoundException) {
            result.error("share_unavailable", null, null)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val press = LiveRoomService.takePress(intent) ?: return
        pressGate.hold(press)
        deliverPress()
    }

    override fun onResume() {
        super.onResume()
        isOnScreen = true
        pressGate.tryDeliver()
    }

    override fun onPause() {
        isOnScreen = false
        super.onPause()
    }

    override fun onStop() {
        pressGate.hidden()
        super.onStop()
    }

    /**
     * The lock can report itself for a moment after the unlock, so it asks
     * again for a few seconds. After that the press no longer counts.
     */
    private fun deliverPress(attemptsLeft: Int = PRESS_ATTEMPTS) {
        pressTimer.removeCallbacksAndMessages(null)
        if (!pressGate.tryDeliver()) return
        if (attemptsLeft == 0) {
            pressGate.drop()
            return
        }
        pressTimer.postDelayed({ deliverPress(attemptsLeft - 1) }, PRESS_RETRY_MS)
    }

    private fun configureLiveRoomService(flutterEngine: FlutterEngine) {
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/live_room_service",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> LiveRoomService.show(this, liveRoomNotice(call)) { result.success(it) }
                "update" -> {
                    LiveRoomService.update(liveRoomNotice(call))
                    result.success(null)
                }
                "stop" -> {
                    LiveRoomService.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/live_room_presses",
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                pressSink = events
            }

            override fun onCancel(arguments: Any?) {
                pressSink = null
            }
        })
    }

    private fun liveRoomNotice(call: MethodCall) = LiveRoomNotice(
        sessionId = call.argument<String>("sessionId").orEmpty(),
        microphoneOpen = call.argument<Boolean>("microphoneOpen") == true,
        channelName = call.argument<String>("channelName").orEmpty(),
        title = call.argument<String>("title").orEmpty(),
        text = call.argument<String>("text").orEmpty(),
        button = when (call.argument<String>("button")) {
            "open" -> LiveRoomCommand.OPEN
            "close" -> LiveRoomCommand.CLOSE
            else -> null
        },
        buttonLabel = call.argument<String>("buttonLabel").orEmpty(),
    )

    override fun onDestroy() {
        // The session lives in this screen's engine, so it ends with it.
        pressSink = null
        pressTimer.removeCallbacksAndMessages(null)
        LiveRoomService.stop()
        interruptionSink = null
        releaseAudioFocus()
        stopWatchingCallMode()
        super.onDestroy()
    }

    /**
     * Whether a call or another app holds the audio now. It asks for the
     * audio, so a yes to us stops an app that took it for good. Known limit:
     * Android also says yes during an internet call that we never saw take it.
     */
    private fun isAudioTaken(): Boolean = isAudioTaken(
        audioManager.mode,
        isAudioBorrowed,
        claim = { interruptionSink == null || claimAudioFocus() },
    )

    /** Asks for the audio. Returns whether the phone gave it. */
    private fun claimAudioFocus(): Boolean {
        val answer = requestAudioFocus()
        if (answer == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) isAudioBorrowed = false
        return answer == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun requestAudioFocus(): Int {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = focusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                .setWillPauseWhenDucked(false)
                .setOnAudioFocusChangeListener(focusListener)
                .build()
                .also { focusRequest = it }
            return audioManager.requestAudioFocus(request)
        }
        @Suppress("DEPRECATION")
        return audioManager.requestAudioFocus(
            focusListener,
            AudioManager.STREAM_VOICE_CALL,
            AudioManager.AUDIOFOCUS_GAIN,
        )
    }

    private fun releaseAudioFocus() {
        isAudioBorrowed = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(focusListener)
        }
    }

    /** Android 12+: a ringing or answered phone call is a second signal. */
    private fun watchCallMode() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || callModeListener != null) return
        val listener = AudioManager.OnModeChangedListener { mode ->
            // The media library already sets the in-communication mode, so
            // only ringing or a phone call counts.
            if (mode == AudioManager.MODE_RINGTONE || mode == AudioManager.MODE_IN_CALL) {
                interruptionSink?.success("call")
            }
        }
        audioManager.addOnModeChangedListener(mainExecutor, listener)
        callModeListener = listener
    }

    private fun stopWatchingCallMode() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            callModeListener?.let { audioManager.removeOnModeChangedListener(it) }
        }
        callModeListener = null
    }

    private fun requestMicrophone(result: MethodChannel.Result) {
        if (isMicrophoneGranted()) {
            result.success("granted")
            return
        }
        if (pendingMicrophoneResult != null) {
            result.error("request_in_progress", null, null)
            return
        }
        pendingMicrophoneResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.RECORD_AUDIO),
            MICROPHONE_REQUEST_CODE,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != MICROPHONE_REQUEST_CODE) return
        val access = when {
            isMicrophoneGranted() -> "granted"
            // An empty result means the prompt was interrupted, not answered.
            grantResults.isEmpty() -> "denied"
            // After an answered request, "no rationale" means Android will not
            // show the prompt again.
            ActivityCompat.shouldShowRequestPermissionRationale(
                this,
                Manifest.permission.RECORD_AUDIO,
            ) -> "denied"
            else -> "permanentlyDenied"
        }
        pendingMicrophoneResult?.success(access)
        pendingMicrophoneResult = null
    }

    private fun isMicrophoneGranted() =
        ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    private fun openAppSettings(result: MethodChannel.Result) {
        try {
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", packageName, null),
                ),
            )
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error("settings_unavailable", error.message, null)
        }
    }

    private fun openStore(url: String, result: MethodChannel.Result) {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error("store_unavailable", error.message, null)
        }
    }

    private companion object {
        const val MICROPHONE_REQUEST_CODE = 7001
        const val PRESS_RETRY_MS = 100L
        const val PRESS_ATTEMPTS = 50
    }
}
