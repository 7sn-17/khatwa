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
import android.icu.util.Calendar
import android.icu.util.IslamicCalendar
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.GregorianCalendar
import java.util.TimeZone

/**
 * The prayer feature's small native extras: the playback channel for Quran
 * recitation (Media3), the notification permission request, the bridge to
 * the home-screen widgets, and the Umm al-Qura Hijri label (the single
 * Hijri source for the prayer screen and the widgets). There is no adhan
 * audio, full-screen alarm, recording or custom voice handling anywhere here.
 */
object PrayerNativeExtras {
    private const val REQ_NOTIFICATIONS = 9303
    private const val PREFS = "khatwa_prayer_device"
    private const val PLAYBACK_CHANNEL_ID = "default_channel_id"

    private var pendingNotificationResult: MethodChannel.Result? = null

    fun onCreate(activity: Activity, intent: Intent?) {
        ensurePlaybackChannel(activity)
        handlePrayerIntent(activity, intent)
    }

    private fun ensurePlaybackChannel(activity: Activity) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            val manager = activity.getSystemService(Context.NOTIFICATION_SERVICE)
                as NotificationManager
            if (manager.getNotificationChannel(PLAYBACK_CHANNEL_ID) != null) return
            val channel = NotificationChannel(
                PLAYBACK_CHANNEL_ID,
                "تشغيل التلاوة — خطوة",
                NotificationManager.IMPORTANCE_DEFAULT,
            )
            channel.description = "التحكم في تلاوة القرآن"
            channel.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            channel.setShowBadge(false)
            channel.setSound(null, null)
            channel.enableVibration(false)
            manager.createNotificationChannel(channel)
        } catch (_: Exception) {
            // The Media3 service also ensures its own channel.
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

    fun onDestroy(activity: Activity) {}

    fun onRequestPermissionsResult(
        activity: Activity,
        requestCode: Int,
        grantResults: IntArray,
    ) {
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
    ): Boolean = false

    fun attach(activity: Activity, engine: FlutterEngine) {
        ensurePlaybackChannel(activity)
    }

    fun handlePrayerDevice(
        activity: Activity,
        call: MethodCall,
        result: MethodChannel.Result,
    ): Boolean {
        when (call.method) {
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
            "hijriLabel" -> {
                val year = call.argument<Int>("year")
                val month = call.argument<Int>("month")
                val day = call.argument<Int>("day")
                result.success(
                    if (year != null && month != null && day != null) {
                        hijriLabel(year, month, day)
                    } else {
                        null
                    },
                )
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

    private val hijriMonthNames = arrayOf(
        "محرم", "صفر", "ربيع الأول", "ربيع الآخر", "جمادى الأولى", "جمادى الآخرة",
        "رجب", "شعبان", "رمضان", "شوال", "ذو القعدة", "ذو الحجة",
    )

    /**
     * The Umm al-Qura Hijri label for one Gregorian date, e.g.
     * "10 رجب 1448 هـ" (Arabic month names, western digits). Null on any
     * failure, so Dart falls back to its tabular conversion.
     */
    private fun hijriLabel(year: Int, month: Int, day: Int): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return null
        return try {
            // Midday UTC keeps the instant on the requested Gregorian day in
            // every timezone the calendar might read it back through.
            val gregorian = GregorianCalendar(TimeZone.getTimeZone("UTC"))
            gregorian.clear()
            gregorian.set(year, month - 1, day, 12, 0, 0)
            val hijri = IslamicCalendar()
            hijri.setCalculationType(IslamicCalendar.CalculationType.ISLAMIC_UMALQURA)
            hijri.setTimeZone(android.icu.util.TimeZone.getTimeZone("UTC"))
            hijri.setTimeInMillis(gregorian.timeInMillis)
            val hijriDay = hijri.get(Calendar.DAY_OF_MONTH)
            val hijriMonth = hijri.get(Calendar.MONTH)
            val hijriYear = hijri.get(Calendar.YEAR)
            if (hijriMonth !in hijriMonthNames.indices) {
                null
            } else {
                "$hijriDay ${hijriMonthNames[hijriMonth]} $hijriYear هـ"
            }
        } catch (_: Exception) {
            null
        }
    }
}
