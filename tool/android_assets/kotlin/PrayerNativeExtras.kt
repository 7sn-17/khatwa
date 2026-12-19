%PACKAGE%

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * The prayer feature's native extras: the Android 14+ full-screen permission,
 * the lock-screen adhan window, custom MP3 picking, in-app recording, and the
 * bridge to the home-screen widgets. Kept in one object beside MainActivity so
 * the generated MainActivity only forwards lifecycle calls.
 */
object PrayerNativeExtras {
    private const val REQ_PICK_MP3 = 9302
    private const val REQ_MIC = 9301
    private const val REQ_NOTIFICATIONS = 9303
    private const val PREFS = "khatwa_prayer_device"
    private const val PLAYBACK_CHANNEL_ID = "default_channel_id"

    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingMicResult: MethodChannel.Result? = null
    private var pendingNotificationResult: MethodChannel.Result? = null
    private var recorder: MediaRecorder? = null
    private var recordingPath: String? = null
    private var recordingStartedAt = 0L
    private var recordingPausedAt = 0L
    private var recordingPausedTotal = 0L
    private var recordingPaused = false
    private var customChannel: MethodChannel? = null

    fun onCreate(activity: Activity, intent: Intent?) {
        ensurePlaybackChannel(activity)
        handlePrayerIntent(activity, intent)
    }

    /**
     * Creates the media playback channel with DEFAULT importance before
     * audio_service ever posts. audio_service's own fallback channel is
     * IMPORTANCE_LOW, which Samsung One UI hides from the status bar, lock
     * screen and media panel. A channel's importance can never be raised after
     * creation, so the app owns this channel id from the first launch.
     */
    private fun ensurePlaybackChannel(activity: Activity) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            val manager = activity.getSystemService(Context.NOTIFICATION_SERVICE)
                as NotificationManager
            if (manager.getNotificationChannel(PLAYBACK_CHANNEL_ID) != null) return
            val channel = NotificationChannel(
                PLAYBACK_CHANNEL_ID,
                "تشغيل الصوت — خطوة",
                NotificationManager.IMPORTANCE_DEFAULT,
            )
            channel.description = "التحكم في تلاوة القرآن والأذان"
            channel.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            channel.setShowBadge(false)
            channel.setSound(null, null)
            channel.enableVibration(false)
            manager.createNotificationChannel(channel)
        } catch (_: Exception) {
            // The service still tries its own channel as a last resort.
        }
    }

    fun onNewIntent(activity: Activity, intent: Intent?) {
        handlePrayerIntent(activity, intent)
    }

    private fun handlePrayerIntent(activity: Activity, intent: Intent?) {
        try {
            if (intent?.getBooleanExtra("khatwa_open_prayer", false) == true) {
                activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean("open_prayer_requested", true)
                    .apply()
                intent.removeExtra("khatwa_open_prayer")
            }
        } catch (_: Exception) {
            // A malformed launch intent never blocks the app.
        }
    }

    fun onDestroy(activity: Activity) {
        cancelRecordingInternal(activity.filesDir)
    }

    fun onRequestPermissionsResult(
        activity: Activity,
        requestCode: Int,
        grantResults: IntArray,
    ) {
        if (requestCode == REQ_MIC && pendingMicResult != null) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingMicResult?.success(granted)
            pendingMicResult = null
        }
        if (requestCode == REQ_NOTIFICATIONS && pendingNotificationResult != null) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingNotificationResult?.success(granted)
            pendingNotificationResult = null
        }
    }

    fun onActivityResult(
        activity: Activity,
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ): Boolean {
        if (requestCode != REQ_PICK_MP3) return false
        val result = pendingPickResult ?: return true
        pendingPickResult = null
        try {
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                result.success(null)
                return true
            }
            val resolver = activity.contentResolver
            var displayName = "ملف خاص"
            try {
                resolver.query(
                    uri,
                    arrayOf(OpenableColumns.DISPLAY_NAME),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (index >= 0) {
                            val raw = cursor.getString(index)
                            if (!raw.isNullOrBlank()) displayName = raw
                        }
                    }
                }
            } catch (_: Exception) {
                // Fall back to the default name.
            }
            val dir = File(activity.filesDir, "adhan_custom")
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, "custom_${System.currentTimeMillis()}.mp3")
            resolver.openInputStream(uri)?.use { input ->
                file.outputStream().use { output -> input.copyTo(output) }
            } ?: throw IllegalStateException("no stream")
            if (file.length() <= 0L) {
                file.delete()
                throw IllegalStateException("empty file")
            }
            val name = displayName.substringBeforeLast('.').trim().ifBlank { "ملف خاص" }
            result.success(
                mapOf(
                    "path" to file.absolutePath,
                    "name" to name,
                ),
            )
        } catch (_: Exception) {
            result.success(null)
        }
        return true
    }

    fun attach(activity: Activity, engine: FlutterEngine) {
        ensurePlaybackChannel(activity)
        val channel = MethodChannel(
            engine.dartExecutor.binaryMessenger,
            "khatwa/adhan_custom",
        )
        customChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pickMp3" -> pickMp3(activity, result)
                "hasMicPermission" -> result.success(hasMicPermission(activity))
                "requestMicPermission" -> requestMicPermission(activity, result)
                "startRecording" -> result.success(startRecording(activity))
                "pauseRecording" -> result.success(pauseRecording())
                "resumeRecording" -> result.success(resumeRecording())
                "stopRecording" -> result.success(stopRecording(activity.filesDir))
                "cancelRecording" -> {
                    cancelRecordingInternal(activity.filesDir)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    fun handlePrayerDevice(
        activity: Activity,
        call: MethodCall,
        result: MethodChannel.Result,
    ): Boolean {
        when (call.method) {
            "fullScreenIntentPermitted" -> {
                val ok = if (Build.VERSION.SDK_INT >= 34) {
                    try {
                        val nm = activity.getSystemService(Context.NOTIFICATION_SERVICE)
                            as NotificationManager
                        nm.canUseFullScreenIntent()
                    } catch (_: Exception) {
                        false
                    }
                } else {
                    true
                }
                result.success(ok)
                return true
            }
            "requestFullScreenIntentPermission" -> {
                try {
                    if (Build.VERSION.SDK_INT >= 34) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
                            Uri.parse("package:${activity.packageName}"),
                        )
                        activity.startActivity(intent)
                    } else {
                        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                        activity.startActivity(intent)
                    }
                } catch (_: Exception) {
                    try {
                        activity.startActivity(
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:${activity.packageName}"),
                            ),
                        )
                    } catch (_: Exception) {}
                }
                result.success(true)
                return true
            }
            "enterAdhanWindow" -> {
                try {
                    if (Build.VERSION.SDK_INT >= 27) {
                        activity.setShowWhenLocked(true)
                        activity.setTurnScreenOn(true)
                    } else {
                        activity.window.addFlags(
                            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
                        )
                    }
                    activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } catch (_: Exception) {}
                result.success(true)
                return true
            }
            "leaveAdhanWindow" -> {
                try {
                    if (Build.VERSION.SDK_INT >= 27) {
                        activity.setShowWhenLocked(false)
                        activity.setTurnScreenOn(false)
                    }
                    activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } catch (_: Exception) {}
                result.success(true)
                return true
            }
            "consumeOpenPrayerRequest" -> {
                val prefs = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                val value = prefs.getBoolean("open_prayer_requested", false)
                if (value) prefs.edit().remove("open_prayer_requested").apply()
                result.success(value)
                return true
            }
            "requestPinWidget" -> {
                val family = call.argument<String>("family") ?: ""
                val size = call.argument<String>("size") ?: ""
                val config = call.argument<String>("config") ?: ""
                result.success(KhatwaWidgetUpdater.requestPin(activity, family, size, config))
                return true
            }
            "widgetInstances" -> {
                try {
                    result.success(KhatwaWidgetUpdater.widgetInstances(activity))
                } catch (_: Exception) {
                    result.success(emptyList<Map<String, Any?>>())
                }
                return true
            }
            "setWidgetConfig" -> {
                val widgetId = call.argument<Int>("widgetId")
                val config = call.argument<String>("config") ?: ""
                if (widgetId == null || config.isEmpty()) {
                    result.success(false)
                } else {
                    result.success(KhatwaWidgetUpdater.setWidgetConfig(activity, widgetId, config))
                }
                return true
            }
            "isPinWidgetSupported" -> {
                val ok = Build.VERSION.SDK_INT >= 26 &&
                    try {
                        AppWidgetManager.getInstance(activity).isRequestPinAppWidgetSupported
                    } catch (_: Exception) {
                        false
                    }
                result.success(ok)
                return true
            }
            "updateWidgets" -> {
                try {
                    KhatwaWidgetUpdater.updateAll(activity)
                } catch (_: Exception) {}
                result.success(true)
                return true
            }
            "ensureNotificationPermission" -> {
                try {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        if (pendingNotificationResult != null) {
                            result.success(false)
                        } else {
                            pendingNotificationResult = result
                            activity.requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                REQ_NOTIFICATIONS,
                            )
                        }
                    } else {
                        result.success(true)
                    }
                } catch (_: Exception) {
                    pendingNotificationResult = null
                    result.success(false)
                }
                return true
            }
        }
        return false
    }

    private fun hasMicPermission(activity: Activity): Boolean =
        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestMicPermission(activity: Activity, result: MethodChannel.Result) {
        if (hasMicPermission(activity)) {
            result.success(true)
            return
        }
        if (pendingMicResult != null) {
            result.error("busy", "permission request already running", null)
            return
        }
        pendingMicResult = result
        try {
            activity.requestPermissions(
                arrayOf(Manifest.permission.RECORD_AUDIO),
                REQ_MIC,
            )
        } catch (_: Exception) {
            pendingMicResult = null
            result.success(false)
        }
    }

    private fun pickMp3(activity: Activity, result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            result.error("busy", "picker already open", null)
            return
        }
        pendingPickResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "audio/*"
                putExtra(
                    Intent.EXTRA_MIME_TYPES,
                    arrayOf("audio/mpeg", "audio/mp3", "audio/*"),
                )
            }
            activity.startActivityForResult(intent, REQ_PICK_MP3)
        } catch (_: Exception) {
            pendingPickResult = null
            result.success(null)
        }
    }

    @Suppress("DEPRECATION")
    private fun newRecorder(activity: Activity): MediaRecorder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            MediaRecorder(activity)
        } else {
            MediaRecorder()
        }

    private fun startRecording(activity: Activity): Boolean {
        if (!hasMicPermission(activity)) return false
        cancelRecordingInternal(activity.filesDir)
        try {
            val dir = File(activity.filesDir, "adhan_custom")
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, "rec_${System.currentTimeMillis()}.m4a")
            val rec = newRecorder(activity)
            rec.setAudioSource(MediaRecorder.AudioSource.MIC)
            rec.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            rec.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            rec.setAudioEncodingBitRate(64000)
            rec.setAudioSamplingRate(44100)
            rec.setOutputFile(file.absolutePath)
            rec.prepare()
            rec.start()
            recorder = rec
            recordingPath = file.absolutePath
            recordingStartedAt = System.currentTimeMillis()
            recordingPausedAt = 0L
            recordingPausedTotal = 0L
            recordingPaused = false
            return true
        } catch (_: Exception) {
            try {
                recorder?.release()
            } catch (_: Exception) {}
            recorder = null
            return false
        }
    }

    private fun pauseRecording(): Boolean {
        val rec = recorder ?: return false
        if (recordingPaused) return true
        return try {
            rec.pause()
            recordingPaused = true
            recordingPausedAt = System.currentTimeMillis()
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun resumeRecording(): Boolean {
        val rec = recorder ?: return false
        if (!recordingPaused) return true
        return try {
            rec.resume()
            recordingPaused = false
            if (recordingPausedAt > 0L) {
                recordingPausedTotal += System.currentTimeMillis() - recordingPausedAt
                recordingPausedAt = 0L
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun stopRecording(filesDir: File): Map<String, Any>? {
        val rec = recorder ?: return null
        val path = recordingPath
        recorder = null
        recordingPath = null
        try {
            if (recordingPaused) {
                // A recorder paused at stop can still be stopped on API 24+.
                recordingPaused = false
            }
            rec.stop()
        } catch (_: Exception) {
            try {
                rec.reset()
            } catch (_: Exception) {}
        } finally {
            try {
                rec.release()
            } catch (_: Exception) {}
        }
        if (path == null) return null
        val file = File(path)
        if (!file.exists() || file.length() <= 0L) {
            try {
                file.delete()
            } catch (_: Exception) {}
            return null
        }
        val now = System.currentTimeMillis()
        val extraPause = if (recordingPaused && recordingPausedAt > 0L) {
            now - recordingPausedAt
        } else {
            0L
        }
        val duration = (now - recordingStartedAt - recordingPausedTotal - extraPause)
            .coerceAtLeast(0L)
        return mapOf(
            "path" to file.absolutePath,
            "durationMs" to duration,
        )
    }

    private fun cancelRecordingInternal(filesDir: File) {
        val rec = recorder
        recorder = null
        if (rec != null) {
            try {
                rec.stop()
            } catch (_: Exception) {}
            try {
                rec.release()
            } catch (_: Exception) {}
        }
        val path = recordingPath
        recordingPath = null
        if (path != null) {
            try {
                val file = File(path)
                if (file.exists()) file.delete()
            } catch (_: Exception) {}
        }
    }
}
