package com.halaqaty.mobile

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    private var pendingMicrophoneResult: MethodChannel.Result? = null

    // F-020 FR-017: a call or another app taking the audio, without a phone
    // permission. Our own focus request is how a loss is noticed, because the
    // media library listens to its own with an empty listener.
    private var interruptionSink: EventChannel.EventSink? = null
    private var muteSink: EventChannel.EventSink? = null
    private var focusRequest: AudioFocusRequest? = null
    private var callModeListener: AudioManager.OnModeChangedListener? = null
    private val audioManager get() = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
            -> interruptionSink?.success("focusLost")
            // A short sound only asks to lower the volume: ignored.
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
                else -> result.notImplemented()
            }
        }
        configureLiveRoomService(flutterEngine)
    }

    private fun configureLiveRoomService(flutterEngine: FlutterEngine) {
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/live_room_service",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> LiveRoomService.show(
                    this,
                    LiveRoomNotice(
                        microphoneOpen = call.argument<Boolean>("microphoneOpen") == true,
                        channelName = call.argument<String>("channelName").orEmpty(),
                        title = call.argument<String>("title").orEmpty(),
                        text = call.argument<String>("text").orEmpty(),
                        muteLabel = call.argument<String>("muteLabel").orEmpty(),
                    ),
                ) { result.success(it) }
                "stop" -> {
                    LiveRoomService.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/live_room_mute",
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                muteSink = events
                LiveRoomService.onMute = { muteSink?.success(null) }
            }

            override fun onCancel(arguments: Any?) {
                muteSink = null
                LiveRoomService.onMute = null
            }
        })
    }

    override fun onDestroy() {
        // The session lives in this screen's engine, so it ends with it.
        muteSink = null
        LiveRoomService.onMute = null
        LiveRoomService.stop()
        interruptionSink = null
        releaseAudioFocus()
        stopWatchingCallMode()
        super.onDestroy()
    }

    private fun claimAudioFocus() {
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
            audioManager.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                focusListener,
                AudioManager.STREAM_VOICE_CALL,
                AudioManager.AUDIOFOCUS_GAIN,
            )
        }
    }

    private fun releaseAudioFocus() {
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

    private companion object {
        const val MICROPHONE_REQUEST_CODE = 7001
    }
}
