%PACKAGE%

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.icu.util.IslamicCalendar
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.LruCache
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import android.widget.Toast
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * The native home-screen prayer widgets: nine designs, one resizable provider
 * each. Every design paints the same background choice and the same relative
 * proportions as the in-app preview, so the home-screen widget matches what
 * the member saw in the gallery.
 *
 * Dart writes the schedule snapshot; this file only reads it. Every text size
 * is a proportion of the widget's real size (AppWidgetManager options), so
 * resizing on the home screen scales the whole design without clipping —
 * including with a large system font, whose scale is capped before it can
 * push text out of its safe area.
 */
open class KhatwaWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val family = KhatwaWidgetUpdater.familyOf(javaClass) ?: return
        for (widgetId in appWidgetIds) {
            KhatwaWidgetUpdater.render(context, appWidgetManager, widgetId, family)
        }
        KhatwaWidgetUpdater.scheduleNext(context)
    }

    override fun onEnabled(context: Context) {
        KhatwaWidgetUpdater.updateAll(context)
        KhatwaWidgetUpdater.scheduleNext(context)
    }

    override fun onDisabled(context: Context) {
        try {
            KhatwaWidgetUpdater.scheduleNext(context)
        } catch (_: Exception) {}
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        KhatwaWidgetUpdater.forgetConfigs(context, appWidgetIds)
        KhatwaWidgetUpdater.scheduleNext(context)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        val family = KhatwaWidgetUpdater.familyOf(javaClass) ?: return
        KhatwaWidgetUpdater.render(context, appWidgetManager, appWidgetId, family)
        KhatwaWidgetUpdater.scheduleNext(context)
    }
}

class KhatwaWidgetCircular : KhatwaWidgetProvider()
class KhatwaWidgetGlassBar : KhatwaWidgetProvider()
class KhatwaWidgetGridImage : KhatwaWidgetProvider()
class KhatwaWidgetGrid : KhatwaWidgetProvider()
class KhatwaWidgetArc : KhatwaWidgetProvider()
class KhatwaWidgetList : KhatwaWidgetProvider()
class KhatwaWidgetMinimal : KhatwaWidgetProvider()
class KhatwaWidgetTimeDate : KhatwaWidgetProvider()

class KhatwaWidgetTickReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        try {
            if (intent?.action == KhatwaWidgetUpdater.TAP_ACTION) {
                val widgetId = intent.getIntExtra(
                    AppWidgetManager.EXTRA_APPWIDGET_ID,
                    AppWidgetManager.INVALID_APPWIDGET_ID,
                )
                KhatwaWidgetUpdater.handleTap(context, widgetId)
                return
            }
            KhatwaWidgetUpdater.updateAll(context)
            KhatwaWidgetUpdater.scheduleNext(context)
        } catch (_: Exception) {}
    }
}

class KhatwaWidgetBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        try {
            KhatwaWidgetUpdater.updateAll(context)
            KhatwaWidgetUpdater.scheduleNext(context)
        } catch (_: Exception) {}
    }
}

object KhatwaWidgetUpdater {
    private const val SNAPSHOT_KEY = "khatwa.prayer.widget.snapshot.v1"
    private const val PRAYER_PREFS = "khatwa_prayer_device"
    private const val TAP_PREFS = "khatwa_widget_taps"
    private const val TICK_ACTION = "khatwa.widget.TICK"
    const val TAP_ACTION = "khatwa.widget.TAP"
    private const val TAP_REQUEST = 0x5703
    private const val DOUBLE_TAP_MS = 380L
    private const val REFRESH_TOAST = "جاري التحديث"
    private val mainHandler = Handler(Looper.getMainLooper())
    private const val ALARM_REQUEST = 0x5701
    private const val SOON_REQUEST = 0x5702
    private const val CONTENT_SCALE_MIN = 0.7f
    private const val CONTENT_SCALE_MAX = 1.6f
    private const val MIN_TEXT_DP = 7f
    private const val FIT_TEXT_DP = 5.5f
    private val PRAYER_KEYS = listOf("fajr", "dhuhr", "asr", "maghrib", "isha")
    private val PRAYER_LABELS = mapOf(
        "fajr" to "الفجر",
        "dhuhr" to "الظهر",
        "asr" to "العصر",
        "maghrib" to "المغرب",
        "isha" to "العشاء",
    )
    private val GREGORIAN_MONTHS = listOf(
        "يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو",
        "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر",
    )
    private val HIJRI_MONTHS = listOf(
        "محرم", "صفر", "ربيع الأول", "ربيع الآخر", "جمادى الأولى", "جمادى الآخرة",
        "رجب", "شعبان", "رمضان", "شوال", "ذو القعدة", "ذو الحجة",
    )
    // Sunday first, matching Calendar.DAY_OF_WEEK and the Dart preview.
    private val WEEKDAYS = listOf(
        "الأَحَد", "الاثنين", "الثُّلَاثَاء", "الأَرْبِعَاء",
        "الخَمِيس", "الجُمُعَة", "السَّبْت",
    )

    // The nine families, one resizable provider each. The member resizes a
    // placed widget on the home screen; there is no size picker.
    private val providers: Map<String, Class<*>> = linkedMapOf(
        "circular" to KhatwaWidgetCircular::class.java,
        "glassBar" to KhatwaWidgetGlassBar::class.java,
        "gridImage" to KhatwaWidgetGridImage::class.java,
        "grid" to KhatwaWidgetGrid::class.java,
        "arc" to KhatwaWidgetArc::class.java,
        "list" to KhatwaWidgetList::class.java,
        "minimal" to KhatwaWidgetMinimal::class.java,
        "timeDate" to KhatwaWidgetTimeDate::class.java,
    )

    data class PrayerEntry(
        val key: String,
        val label: String,
        val ms: Long,
        val iqamaMinutes: Int,
        val dayIndex: Int,
    ) {
        val iqamaMs: Long get() = ms + iqamaMinutes * 60_000L
    }

    /** Per-instance appearance, resolved from the gallery config. */
    data class Theme(
        val ring: Int,
        val countdown: Int,
        val name: Int,
        val time: Int,
        val title: Int,
        val date: Int,
        val clock: Int,
        val prayerLine: Int,
        val remaining: Int,
        val background: String,
        val showIqama: Boolean,
        val contentScale: Float,
    ) {
        val dimTitle: Int get() = withAlpha(title, 0.68f)
        val dimName: Int get() = withAlpha(name, 0.68f)
        val highlight: Int get() = ring
        val highlightInk: Int get() = contrastInk(ring)
    }

    /** What the widget is counting to right now. */
    data class State(
        val displayName: String,
        val displayMs: Long,
        val targetMs: Long,
        val iqamaPhase: Boolean,
        val active: PrayerEntry?,
        val next: PrayerEntry?,
        val shownDay: Int,
        val highlightedKey: String?,
        val progress: Float,
        val location: String,
        val hero: String,
        val entries: List<PrayerEntry>,
        val sunriseMs: Long = 0L,
    ) {
        val countdownVisible: Boolean get() = targetMs > System.currentTimeMillis()
    }

    fun familyOf(clazz: Class<*>): String? {
        val name = clazz.simpleName
        if (!name.startsWith("KhatwaWidget")) return null
        val rest = name.removePrefix("KhatwaWidget")
        val key = rest.replaceFirstChar { it.lowercase() }
        return if (providers.containsKey(key)) key else null
    }

    private fun configPrefs(context: Context) =
        context.getSharedPreferences(PRAYER_PREFS, Context.MODE_PRIVATE)

    private fun widgetConfigKey(widgetId: Int) = "widget_config_$widgetId"

    private fun pendingConfigKey(family: String) = "widget_pending_$family"

    fun forgetConfigs(context: Context, widgetIds: IntArray) {
        try {
            val edit = configPrefs(context).edit()
            for (id in widgetIds) edit.remove(widgetConfigKey(id))
            edit.apply()
        } catch (_: Exception) {}
    }

    private fun resolveConfig(
        context: Context,
        widgetId: Int,
        family: String,
        snapshot: JSONObject?,
    ): JSONObject {
        val stored = configPrefs(context).getString(widgetConfigKey(widgetId), null)
        if (!stored.isNullOrEmpty()) {
            try {
                return JSONObject(stored)
            } catch (_: Exception) {}
        }
        // A freshly pinned widget consumes the gallery's pending config once
        // and stores it against its own id, so other placed widgets with the
        // same family keep their own appearance.
        val key = pendingConfigKey(family)
        val pending = configPrefs(context).getString(key, null)
        if (!pending.isNullOrEmpty()) {
            try {
                val config = JSONObject(pending)
                configPrefs(context).edit()
                    .putString(widgetConfigKey(widgetId), pending)
                    .remove(key)
                    .apply()
                return config
            } catch (_: Exception) {}
        }
        val shared = snapshot?.optJSONObject("config")
        if (shared != null) {
            val sharedFamily = shared.optString("family", "")
            if (sharedFamily.isEmpty() || sharedFamily == family) return shared
        }
        return JSONObject()
    }

    fun requestPin(
        context: Context,
        family: String,
        configJson: String = "",
    ): Boolean {
        if (Build.VERSION.SDK_INT < 26) return false
        val clazz = providers[family] ?: return false
        return try {
            val manager = AppWidgetManager.getInstance(context)
            if (!manager.isRequestPinAppWidgetSupported) return false
            if (configJson.isNotEmpty()) {
                configPrefs(context).edit()
                    .putString(pendingConfigKey(family), configJson)
                    .apply()
            }
            manager.requestPinAppWidget(ComponentName(context, clazz), null, null)
        } catch (_: Exception) {
            false
        }
    }

    fun setWidgetConfig(context: Context, widgetId: Int, configJson: String): Boolean {
        return try {
            configPrefs(context).edit()
                .putString(widgetConfigKey(widgetId), configJson)
                .apply()
            val manager = AppWidgetManager.getInstance(context)
            for ((family, clazz) in providers) {
                val ids = try {
                    manager.getAppWidgetIds(ComponentName(context, clazz))
                } catch (_: Exception) {
                    IntArray(0)
                }
                if (ids.contains(widgetId)) {
                    render(context, manager, widgetId, family)
                    return true
                }
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    fun widgetInstances(context: Context): List<Map<String, Any?>> {
        val manager = AppWidgetManager.getInstance(context)
        val out = ArrayList<Map<String, Any?>>()
        for ((family, clazz) in providers) {
            val ids = try {
                manager.getAppWidgetIds(ComponentName(context, clazz))
            } catch (_: Exception) {
                IntArray(0)
            }
            for (id in ids) {
                val stored = configPrefs(context).getString(widgetConfigKey(id), null)
                out.add(
                    mapOf(
                        "id" to id,
                        "family" to family,
                        "config" to (stored ?: ""),
                    ),
                )
            }
        }
        return out
    }

    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for ((family, clazz) in providers) {
            val ids = try {
                manager.getAppWidgetIds(ComponentName(context, clazz))
            } catch (_: Exception) {
                IntArray(0)
            }
            for (id in ids) render(context, manager, id, family)
        }
    }

    /**
     * A widget tap refreshes the widget immediately. Two taps within the
     * double-tap window also open the app; a single tap never leaves the home
     * screen. The first tap is never delayed, so the countdown/clock updates
     * feel instant.
     */
    fun handleTap(context: Context, widgetId: Int) {
        try {
            updateAll(context)
            scheduleNext(context)
        } catch (_: Exception) {}
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) return
        try {
            val prefs = context.getSharedPreferences(TAP_PREFS, Context.MODE_PRIVATE)
            val key = "tap_$widgetId"
            val now = SystemClock.elapsedRealtime()
            val last = prefs.getLong(key, -1L)
            if (last >= 0L && now - last <= DOUBLE_TAP_MS) {
                // A double tap opens the app; cancel the single-tap toast so it
                // never flashes while the app comes forward.
                prefs.edit().remove(key).apply()
                mainHandler.removeCallbacksAndMessages(key)
                val openIntent = Intent(context, MainActivity::class.java).apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP,
                    )
                    putExtra("khatwa_open_prayer", true)
                }
                context.startActivity(openIntent)
            } else {
                prefs.edit().putLong(key, now).apply()
                val appContext = context.applicationContext
                val toast = Runnable {
                    try {
                        if (prefs.getLong(key, -1L) == now) {
                            Toast.makeText(
                                appContext,
                                REFRESH_TOAST,
                                Toast.LENGTH_SHORT,
                            ).show()
                        }
                    } catch (_: Exception) {}
                }
                mainHandler.postAtTime(
                    toast,
                    key,
                    SystemClock.uptimeMillis() + DOUBLE_TAP_MS,
                )
            }
        } catch (_: Exception) {}
    }

    fun scheduleSoon(context: Context) {
        scheduleAt(context, System.currentTimeMillis() + 4000L, SOON_REQUEST)
    }

    /**
     * One alarm at the next moment anything can change: a prayer, an iqama,
     * midnight (date widget, hero image, a fresh day of times), or the next
     * minute while a time/date clock is placed. The chronometers tick by
     * themselves, so nothing wakes per second, and an ordinary widget sleeps
     * until its next real change instead of a 15-minute watchdog.
     */
    fun scheduleNext(context: Context) {
        try {
            if (!hasAnyWidgets(context)) {
                cancelAlarm(context)
                return
            }
            val now = System.currentTimeMillis()
            var next = nextMidnight(now)
            val snapshot = readSnapshot(context)
            if (snapshot != null) {
                for (entry in parseEntries(snapshot)) {
                    if (entry.ms > now + 500L && entry.ms < next) next = entry.ms
                    if (entry.iqamaMinutes > 0 && entry.iqamaMs > now + 500L &&
                        entry.iqamaMs < next
                    ) {
                        next = entry.iqamaMs
                    }
                }
            }
            if (hasTimeDateWidgets(context) || hasCircularWidgets(context)) {
                val cal = Calendar.getInstance()
                val sec = cal.get(Calendar.SECOND)
                val millis = cal.get(Calendar.MILLISECOND)
                val nextMinute = now + (60 - sec) * 1000L - millis + 120L
                if (nextMinute < next) next = nextMinute
            }
            scheduleAt(context, next, ALARM_REQUEST, exact = true)
        } catch (_: Exception) {
            try {
                if (hasAnyWidgets(context)) {
                    scheduleAt(
                        context,
                        System.currentTimeMillis() + 60 * 60_000L,
                        ALARM_REQUEST,
                        exact = false,
                    )
                }
            } catch (_: Exception) {}
        }
    }

    private fun cancelAlarm(context: Context) {
        try {
            val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, KhatwaWidgetTickReceiver::class.java)
                .setAction(TICK_ACTION)
            val pending = PendingIntent.getBroadcast(
                context,
                ALARM_REQUEST,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            alarms.cancel(pending)
            pending.cancel()
        } catch (_: Exception) {}
    }

    private fun hasAnyWidgets(context: Context): Boolean {
        return try {
            val manager = AppWidgetManager.getInstance(context)
            providers.values.any { clazz ->
                try {
                    manager.getAppWidgetIds(ComponentName(context, clazz)).isNotEmpty()
                } catch (_: Exception) {
                    false
                }
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun hasTimeDateWidgets(context: Context): Boolean {
        return try {
            val manager = AppWidgetManager.getInstance(context)
            manager.getAppWidgetIds(
                ComponentName(context, KhatwaWidgetTimeDate::class.java),
            ).isNotEmpty()
        } catch (_: Exception) {
            false
        }
    }

    private fun hasCircularWidgets(context: Context): Boolean {
        return try {
            val manager = AppWidgetManager.getInstance(context)
            manager.getAppWidgetIds(
                ComponentName(context, KhatwaWidgetCircular::class.java),
            ).isNotEmpty()
        } catch (_: Exception) {
            false
        }
    }

    private fun nextMidnight(now: Long): Long {
        val cal = Calendar.getInstance()
        cal.timeInMillis = now
        cal.add(Calendar.DAY_OF_YEAR, 1)
        cal.set(Calendar.HOUR_OF_DAY, 0)
        cal.set(Calendar.MINUTE, 0)
        cal.set(Calendar.SECOND, 5)
        cal.set(Calendar.MILLISECOND, 0)
        return cal.timeInMillis
    }

    private fun scheduleAt(
        context: Context,
        at: Long,
        requestCode: Int,
        exact: Boolean = true,
    ) {
        try {
            val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, KhatwaWidgetTickReceiver::class.java)
                .setAction(TICK_ACTION)
            val pending = PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            if (exact &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                alarms.canScheduleExactAlarms()
            ) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
            } else {
                alarms.set(AlarmManager.RTC_WAKEUP, at, pending)
            }
        } catch (_: Exception) {}
    }

    private fun readSnapshot(context: Context): JSONObject? {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val raw = prefs.getString("flutter.$SNAPSHOT_KEY", null)
            ?: prefs.getString(SNAPSHOT_KEY, null)
            ?: return null
        return JSONObject(raw)
    }

    private fun parseEntries(snapshot: JSONObject): List<PrayerEntry> {
        val labels = snapshot.optJSONObject("labels") ?: JSONObject()
        val order = snapshot.optJSONArray("prayers")
        val keys = ArrayList<String>()
        if (order != null) {
            for (i in 0 until order.length()) keys.add(order.optString(i))
        }
        if (keys.isEmpty()) keys.addAll(PRAYER_KEYS)
        val days = snapshot.optJSONArray("days") ?: return emptyList()
        val out = ArrayList<PrayerEntry>()
        for (d in 0 until days.length()) {
            val day = days.optJSONObject(d) ?: continue
            val times = day.optJSONObject("times") ?: continue
            for (key in keys) {
                val item = times.optJSONObject(key) ?: continue
                val ms = item.optLong("ms", 0L)
                if (ms <= 0L) continue
                out.add(
                    PrayerEntry(
                        key = key,
                        label = labels.optString(key, PRAYER_LABELS[key] ?: key),
                        ms = ms,
                        iqamaMinutes = item.optInt("iqamaMinutes", 0),
                        dayIndex = d,
                    ),
                )
            }
        }
        out.sortBy { it.ms }
        return out
    }

    // ---------------------------------------------------------------- dates

    /** Umm al-Qura Hijri date, e.g. «10 رجب 1448 هـ». */
    fun hijriLabel(ms: Long): String {
        return try {
            val cal = IslamicCalendar()
            cal.calculationType = IslamicCalendar.CalculationType.ISLAMIC_UMALQURA
            cal.timeInMillis = ms
            val day = cal.get(android.icu.util.Calendar.DAY_OF_MONTH)
            val month = cal.get(android.icu.util.Calendar.MONTH)
            val year = cal.get(android.icu.util.Calendar.YEAR)
            String.format(
                Locale.US, "%d %s %d هـ",
                day, HIJRI_MONTHS.getOrElse(month) { "" }, year,
            )
        } catch (_: Exception) {
            ""
        }
    }

    fun gregorianLabel(ms: Long): String {
        val cal = Calendar.getInstance()
        cal.timeInMillis = ms
        return String.format(
            Locale.US, "%d %s %d",
            cal.get(Calendar.DAY_OF_MONTH),
            GREGORIAN_MONTHS[cal.get(Calendar.MONTH)],
            cal.get(Calendar.YEAR),
        )
    }

    fun weekdayLabel(ms: Long): String {
        val cal = Calendar.getInstance()
        cal.timeInMillis = ms
        return WEEKDAYS[cal.get(Calendar.DAY_OF_WEEK) - 1]
    }

    private fun dateLine(ms: Long): String {
        val hijri = hijriLabel(ms)
        return if (hijri.isEmpty()) gregorianLabel(ms)
        else "${gregorianLabel(ms)} · $hijri"
    }

    private fun arabicDigits(value: Int): String = value.toString()
        .map { ch ->
            if (ch in '0'..'9') ('٠'.code + (ch - '0')).toChar() else ch
        }
        .joinToString("")

    /** Umm al-Qura day (Arabic-Indic) and Arabic month name for the circle. */
    private fun hijriDayMonth(ms: Long): Pair<String, String> {
        return try {
            val cal = IslamicCalendar()
            cal.calculationType = IslamicCalendar.CalculationType.ISLAMIC_UMALQURA
            cal.timeInMillis = ms
            val day = cal.get(android.icu.util.Calendar.DAY_OF_MONTH)
            val month = cal.get(android.icu.util.Calendar.MONTH)
            val monthName = HIJRI_MONTHS.getOrNull(month)
            if (monthName != null) arabicDigits(day) to monthName
            else fallbackHijriDayMonth(ms)
        } catch (_: Exception) {
            fallbackHijriDayMonth(ms)
        }
    }

    private fun fallbackHijriDayMonth(ms: Long): Pair<String, String> {
        val cal = Calendar.getInstance()
        cal.timeInMillis = ms
        return arabicDigits(cal.get(Calendar.DAY_OF_MONTH)) to
            GREGORIAN_MONTHS[cal.get(Calendar.MONTH)]
    }

    /** Compact remaining form: «5س 29د», clamped at zero, never negative. */
    private fun compactRemaining(ms: Long): String {
        val minutes = ms.coerceAtLeast(0L) / 60_000L
        if (minutes <= 0L) return "0د"
        val hours = minutes / 60L
        val mins = minutes % 60L
        return when {
            hours > 0L && mins > 0L -> "${hours}س ${mins}د"
            hours > 0L -> "${hours}س"
            else -> "${mins}د"
        }
    }

    /** «3:04» plus «م» — the clock face and its half-day marker, separately. */
    private fun clockParts(ms: Long): Pair<String, String> {
        if (ms <= 0L) return "--:--" to ""
        val cal = Calendar.getInstance()
        cal.timeInMillis = ms
        val h24 = cal.get(Calendar.HOUR_OF_DAY)
        var h = h24 % 12
        if (h == 0) h = 12
        val face = String.format(Locale.US, "%d:%02d", h, cal.get(Calendar.MINUTE))
        return face to if (h24 < 12) "ص" else "م"
    }

    // ------------------------------------------------------------- theming

    private fun defaultBackground(family: String): String = when (family) {
        "glassBar" -> "glass"
        "grid", "arc", "list" -> "dark"
        else -> "transparent"
    }

    private fun defaultColor(background: String): Int =
        if (background == "light" || background == "mist" || background == "golden") {
            0xFF000000.toInt()
        } else {
            0xFFFFFFFF.toInt()
        }

    private fun theme(config: JSONObject, family: String): Theme {
        val storedBackground = config.optString("background", "")
        val background = when (storedBackground) {
            "transparent", "glass", "dark", "light", "liquid",
            "night", "golden", "mist", "waves" -> storedBackground
            else -> defaultBackground(family)
        }
        val base = defaultColor(background)
        val ring = config.optInt("ringColor", base)
        val rawScale = when (val raw = config.opt("contentScale")) {
            is Number -> raw.toDouble()
            else -> 1.0
        }
        val contentScale = if (!rawScale.isFinite() || rawScale <= 0.0) {
            1f
        } else {
            rawScale.coerceIn(
                CONTENT_SCALE_MIN.toDouble(),
                CONTENT_SCALE_MAX.toDouble(),
            ).toFloat()
        }
        return Theme(
            ring = ring,
            countdown = config.optInt("countdownColor", ring),
            name = config.optInt("nameColor", ring),
            time = config.optInt("timeColor", ring),
            title = config.optInt("titleColor", base),
            date = config.optInt("dateColor", ring),
            clock = config.optInt("clockColor", ring),
            prayerLine = config.optInt("prayerLineColor", ring),
            remaining = config.optInt("remainingColor", ring),
            background = background,
            showIqama = config.optBoolean("showIqama", true),
            contentScale = contentScale,
        )
    }

    private fun withAlpha(color: Int, alpha: Float): Int = Color.argb(
        (Color.alpha(color) * alpha.coerceIn(0f, 1f)).toInt(),
        Color.red(color), Color.green(color), Color.blue(color),
    )

    /** Flutter Color.computeLuminance(), so contrast ink matches the preview. */
    private fun luminance(color: Int): Double {
        fun channel(v: Int): Double {
            val c = v / 255.0
            return if (c <= 0.03928) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
        }
        return 0.2126 * channel(Color.red(color)) +
            0.7152 * channel(Color.green(color)) +
            0.0722 * channel(Color.blue(color))
    }

    private fun contrastInk(color: Int): Int =
        if (luminance(color) > 0.55) 0xFF14181A.toInt() else 0xFFFFFFFF.toInt()

    // ------------------------------------------------------------ rendering

    /** Real widget size in dp, falling back to the family's natural size. */
    private fun widgetSize(
        manager: AppWidgetManager,
        widgetId: Int,
        family: String,
    ): Pair<Float, Float> {
        val fallback = when (family) {
            "circular" -> 140f to 140f
            "glassBar" -> 320f to 72f
            "gridImage", "grid" -> 320f to 170f
            "arc" -> 320f to 185f
            "list" -> 320f to 255f
            "minimal" -> 190f to 175f
            "timeDate" -> 160f to 160f
            else -> 280f to 170f
        }
        val options = try {
            manager.getAppWidgetOptions(widgetId)
        } catch (_: Exception) {
            null
        } ?: return fallback
        val w = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
        val h = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        if (w <= 0 || h <= 0) return fallback
        return w.toFloat() to h.toFloat()
    }

    fun render(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        family: String,
    ) {
        try {
            renderFamily(context, manager, widgetId, family)
        } catch (_: Throwable) {
            renderFallback(context, manager, widgetId)
        }
    }

    /** Last-resort safe layout so a rendering bug never leaves a widget unloadable. */
    private fun renderFallback(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
    ) {
        try {
            val views = RemoteViews(context.packageName, R.layout.widget_minimal)
            views.setTextViewText(R.id.widget_next_name, "خطوة")
            views.setTextViewText(R.id.widget_next_time, "--:--")
            views.setViewVisibility(R.id.widget_next_ampm, View.GONE)
            views.setViewVisibility(R.id.widget_separator, View.GONE)
            views.setViewVisibility(R.id.widget_next_label, View.GONE)
            views.setViewVisibility(R.id.widget_countdown, View.GONE)
            manager.updateAppWidget(widgetId, views)
        } catch (_: Throwable) {
            // Nothing more can be done safely.
        }
    }

    private fun renderFamily(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        family: String,
    ) {
        val (w, h) = widgetSize(manager, widgetId, family)
        val resourceFamily = when (family) {
            "gridImage" -> "grid_image"
            "glassBar" -> "glass_bar"
            "timeDate" -> "time_date"
            else -> family
        }
        val layoutId = context.resources.getIdentifier(
            "widget_$resourceFamily",
            "layout",
            context.packageName,
        )
        if (layoutId == 0) return
        val views = RemoteViews(context.packageName, layoutId)
        val snapshot = try {
            readSnapshot(context)
        } catch (_: Exception) {
            null
        }
        val tapIntent = Intent(context, KhatwaWidgetTickReceiver::class.java).apply {
            action = TAP_ACTION
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
        }
        views.setOnClickPendingIntent(
            R.id.widget_root,
            PendingIntent.getBroadcast(
                context,
                TAP_REQUEST + widgetId,
                tapIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )

        val config = resolveConfig(context, widgetId, family, snapshot)
        val theme = theme(config, family)
        val state = buildState(snapshot, theme)
        applySurface(context, views, family, theme, state, w, h)

        // Every inner size below is in dp (never sp), so the phone's system
        // font scale can no longer shrink or stretch the content; only the
        // member's per-instance contentScale does.
        when (family) {
            "circular" -> renderCircular(context, views, theme, state, w, h)
            "glassBar" -> renderGlassBar(context, views, theme, state, w, h)
            "gridImage", "grid" ->
                renderGrid(context, views, family, theme, state, w, h)
            "arc" -> renderArc(context, views, theme, state, w, h)
            "list" -> renderList(context, views, theme, state, w, h)
            "minimal" -> renderMinimal(context, views, theme, state, w, h)
            "timeDate" -> renderTimeDate(context, views, theme, state, w, h)
        }
        manager.updateAppWidget(widgetId, views)
    }

    /**
     * The adhan/iqama state machine. Before the adhan the countdown targets
     * the adhan; from the adhan until the iqama it targets the iqama (and the
     * clock face shows the iqama time); at the iqama the next prayer takes
     * over. The target is never in the past while counting, so the countdown
     * can never go negative.
     */
    private fun buildState(snapshot: JSONObject?, theme: Theme): State {
        val entries = try {
            snapshot?.let { parseEntries(it) } ?: emptyList()
        } catch (_: Exception) {
            emptyList()
        }
        val location = snapshot?.optString("location", "") ?: ""
        val hero = snapshot?.optString("hero", "day")?.ifEmpty { "day" } ?: "day"
        val now = System.currentTimeMillis()
        val active = entries.lastOrNull { it.ms <= now }
        val next = entries.firstOrNull { it.ms > now }
        val iqamaPhase = theme.showIqama && active != null &&
            active.iqamaMinutes > 0 && now < active.iqamaMs
        val target = when {
            iqamaPhase -> active!!.iqamaMs
            next != null -> next.ms
            else -> active?.ms ?: 0L
        }
        val start = when {
            iqamaPhase -> active!!.ms
            active != null -> active.ms
            else -> snapshot?.optLong("previousIshaMs", 0L)?.takeIf { it > 0L }
                ?: (target - 6 * 60 * 60_000L)
        }
        val progress = if (target > start) {
            ((now - start).toFloat() / (target - start).toFloat()).coerceIn(0f, 1f)
        } else {
            0f
        }
        val shownDay = active?.dayIndex ?: next?.dayIndex ?: 0
        return State(
            displayName = when {
                iqamaPhase -> active!!.label
                next != null -> next.label
                active != null -> active.label
                else -> "خطوة"
            },
            displayMs = target,
            targetMs = target,
            iqamaPhase = iqamaPhase,
            active = active,
            next = next,
            shownDay = shownDay,
            highlightedKey = when {
                iqamaPhase -> active?.key
                next != null && next.dayIndex == shownDay -> next.key
                else -> null
            },
            progress = progress,
            location = location,
            hero = hero,
            entries = entries,
            sunriseMs = try {
                snapshot?.optJSONArray("days")
                    ?.optJSONObject(shownDay)
                    ?.optLong("sunriseMs", 0L) ?: 0L
            } catch (_: Exception) {
                0L
            },
        )
    }

    private fun id(context: Context, name: String): Int =
        context.resources.getIdentifier(name, "id", context.packageName)

    /**
     * Inner text size in density-independent pixels, independent of the
     * phone's fontScale. RemoteViews applies the DIP value without scaled
     * density, so contentScale is the only multiplier that changes type size.
     */
    private fun text(
        views: RemoteViews,
        viewId: Int,
        value: String,
        color: Int,
        sizeDp: Float,
        minDp: Float = MIN_TEXT_DP,
    ) {
        if (viewId == 0) return
        views.setTextViewText(viewId, value)
        views.setTextColor(viewId, color)
        views.setTextViewTextSize(
            viewId,
            TypedValue.COMPLEX_UNIT_DIP,
            max(minDp, sizeDp),
        )
    }

    private fun countdown(
        views: RemoteViews,
        viewId: Int,
        state: State,
        color: Int,
        sizeDp: Float,
        minDp: Float = MIN_TEXT_DP,
    ) {
        if (viewId == 0) return
        views.setTextColor(viewId, color)
        views.setTextViewTextSize(
            viewId,
            TypedValue.COMPLEX_UNIT_DIP,
            max(minDp, sizeDp),
        )
        if (!state.countdownVisible) {
            views.setViewVisibility(viewId, View.GONE)
            return
        }
        views.setViewVisibility(viewId, View.VISIBLE)
        // Clamp at zero: the base is never behind the elapsed clock.
        val base = SystemClock.elapsedRealtime() +
            max(0L, state.targetMs - System.currentTimeMillis())
        // Default chronometer formatting is h:mm:ss, narrowing to m:ss
        // under an hour — exactly the adhan and iqama shapes.
        views.setChronometer(viewId, base, "%s", true)
        views.setChronometerCountDown(viewId, true)
    }

    private fun density(context: Context): Float =
        context.resources.displayMetrics.density

    /** Physical px padding from dp, accounting for the layouts' RTL. */
    private fun setPaddingDp(
        views: RemoteViews,
        context: Context,
        viewId: Int,
        startDp: Float,
        topDp: Float,
        endDp: Float,
        bottomDp: Float,
    ) {
        if (viewId == 0) return
        val d = density(context)
        val left = (endDp.coerceAtLeast(0f) * d).roundToInt()
        val right = (startDp.coerceAtLeast(0f) * d).roundToInt()
        val top = (topDp.coerceAtLeast(0f) * d).roundToInt()
        val bottom = (bottomDp.coerceAtLeast(0f) * d).roundToInt()
        views.setViewPadding(viewId, left, top, right, bottom)
    }

    private val measureTypefaces = HashMap<String, Typeface>()

    private fun measureTypeface(context: Context, style: String): Typeface {
        measureTypefaces[style]?.let { return it }
        val path = when (style) {
            "amiri" -> "flutter_assets/assets/fonts/amiri/Amiri-Bold.ttf"
            "regular" ->
                "flutter_assets/assets/fonts/ibm_plex_sans_arabic/" +
                    "IBMPlexSansArabic-Regular.ttf"
            else ->
                "flutter_assets/assets/fonts/ibm_plex_sans_arabic/" +
                    "IBMPlexSansArabic-Bold.ttf"
        }
        val loaded = try {
            Typeface.createFromAsset(context.assets, path)
        } catch (_: Exception) {
            if (style == "regular") Typeface.DEFAULT else Typeface.DEFAULT_BOLD
        }
        measureTypefaces[style] = loaded
        return loaded
    }

    /**
     * Width of [value] when drawn at [size] in the same unit (dp in the
     * renderers, px in a bitmap). Linear, so it is used to shrink a line to
     * its available width only when the requested content size would clip.
     */
    private fun textWidth(
        context: Context,
        value: String,
        size: Float,
        style: String = "bold",
    ): Float {
        if (value.isEmpty() || size <= 0f) return 0f
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.typeface = measureTypeface(context, style)
        paint.textSize = size
        return paint.measureText(value)
    }

    /**
     * Shrink-to-fit helper: returns [desiredSize] when the line fits, else
     * the largest size that fits [maxWidth], never going below [minDp] unless
     * the caller passes a smaller floor. Shrinking is the last resort; the
     * requested content scale is applied first everywhere else.
     */
    private fun fitTextSize(
        context: Context,
        value: String,
        desiredSize: Float,
        maxWidth: Float,
        scale: Float = 1f,
        style: String = "bold",
        minDp: Float = FIT_TEXT_DP,
    ): Float {
        // At or below 100% keep the existing sizing untouched; only growth is
        // allowed to shrink-to-fit so the default look never changes.
        if (scale <= 1f || value.isEmpty() || maxWidth <= 0f) {
            return desiredSize
        }
        val reference = 100f
        val unitWidth = textWidth(context, value, reference, style)
        if (unitWidth <= 0.01f) return desiredSize
        val fit = (maxWidth / unitWidth) * reference * 0.96f
        return if (fit >= desiredSize) desiredSize else max(minDp, fit)
    }

    private fun floorDp(scale: Float): Float =
        if (scale > 1f) FIT_TEXT_DP else MIN_TEXT_DP

    private fun contentCap(desired: Float, fitMax: Float): Float {
        // Never shrink the default 100% look; only clamp growth to what fits.
        val cap = max(1f, fitMax)
        return desired.coerceIn(CONTENT_SCALE_MIN, cap)
    }

    private fun lineHeight(size: Float, factor: Float = 1.18f): Float =
        size * factor

    // ------------------------------------------------------------- surfaces

    /**
     * Paints the chosen surface behind a design as one rounded bitmap. The
     * bitmap is cached per family/background/size, so a resize regenerates it
     * once and a minute/text update never repaints the surface.
     */
    private fun applySurface(
        context: Context,
        views: RemoteViews,
        family: String,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
    ) {
        if (family == "gridImage") {
            val bitmap = heroCardBitmap(context, state.hero, w, h)
            if (bitmap != null) {
                views.setImageViewBitmap(R.id.widget_bg_image, bitmap)
            }
            return
        }
        val panelId = R.id.widget_panel
        if (theme.background == "transparent") {
            views.setViewVisibility(panelId, View.GONE)
            return
        }
        val bitmap = backgroundBitmap(family, theme.background, w, h)
        views.setViewVisibility(panelId, View.VISIBLE)
        views.setImageViewBitmap(panelId, bitmap)
    }

    private val surfaceCache = object : LruCache<String, Bitmap>(8 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap): Int = value.byteCount
    }

    private fun surfacePaint(): Paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        setDither(true)
    }

    private fun drawGradientRect(
        canvas: Canvas,
        rect: RectF,
        x0: Float,
        y0: Float,
        x1: Float,
        y1: Float,
        colors: IntArray,
        stops: FloatArray? = null,
    ) {
        val paint = surfacePaint()
        paint.shader = LinearGradient(
            x0, y0, x1, y1, colors, stops, Shader.TileMode.CLAMP,
        )
        canvas.drawRect(rect, paint)
    }

    private fun drawBlob(
        canvas: Canvas,
        cx: Float,
        cy: Float,
        radius: Float,
        colors: IntArray,
    ) {
        val r = max(1f, radius)
        val paint = surfacePaint()
        paint.shader = RadialGradient(
            cx, cy, r, colors, null, Shader.TileMode.CLAMP,
        )
        canvas.drawCircle(cx, cy, r, paint)
    }

    private fun wavePath(
        w: Float,
        h: Float,
        yStart: Float,
        yEnd: Float,
        dip: Float,
        close: Boolean,
    ): Path {
        val path = Path()
        path.moveTo(0f, h * yStart)
        path.cubicTo(
            w * 0.28f, h * (yStart - dip),
            w * 0.48f, h * (yEnd + dip),
            w * 0.72f, h * yEnd,
        )
        path.cubicTo(
            w * 0.86f, h * (yEnd - dip * 0.6f),
            w * 0.94f, h * (yEnd + dip * 0.3f),
            w, h * yEnd,
        )
        if (close) {
            path.lineTo(w, h)
            path.lineTo(0f, h)
            path.close()
        }
        return path
    }

    private fun drawWaveFill(
        canvas: Canvas,
        w: Float,
        h: Float,
        yStart: Float,
        yEnd: Float,
        dip: Float,
        colors: IntArray,
    ) {
        val paint = surfacePaint()
        paint.shader = LinearGradient(
            0f, h * 0.45f, 0f, h, colors, null, Shader.TileMode.CLAMP,
        )
        canvas.drawPath(wavePath(w, h, yStart, yEnd, dip, true), paint)
    }

    private fun drawWaveCrest(
        canvas: Canvas,
        w: Float,
        h: Float,
        yStart: Float,
        yEnd: Float,
        dip: Float,
        color: Int,
        width: Float,
    ) {
        val paint = surfacePaint()
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = width
        paint.strokeCap = Paint.Cap.ROUND
        paint.shader = LinearGradient(
            0f, 0f, w, 0f,
            intArrayOf(withAlpha(color, 0f), color, withAlpha(color, 0f)),
            floatArrayOf(0f, 0.5f, 1f),
            Shader.TileMode.CLAMP,
        )
        canvas.drawPath(wavePath(w, h, yStart, yEnd, dip, false), paint)
    }

    private fun backgroundBitmap(
        family: String,
        background: String,
        wDp: Float,
        hDp: Float,
    ): Bitmap {
        val key = "$family|$background|${wDp.toInt()}x${hDp.toInt()}"
        surfaceCache.get(key)?.let { return it }
        val scale = 2f
        val pw = (wDp * scale).toInt().coerceIn(160, 1400)
        val ph = (hDp * scale).toInt().coerceIn(100, 1100)
        val bitmap = Bitmap.createBitmap(pw, ph, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val w = pw.toFloat()
        val h = ph.toFloat()
        val rect = RectF(0f, 0f, w, h)
        val u = min(pw, ph).toFloat()
        val radius = when (family) {
            "glassBar" -> h / 2f
            "circular", "timeDate" -> u / 2f
            else -> u * 0.16f
        }
        val clip = Path().apply {
            addRoundRect(rect, radius, radius, Path.Direction.CW)
        }
        canvas.save()
        canvas.clipPath(clip)
        var edgeTop = 0
        var edgeMid = 0
        var edgeBottom = 0
        var highlight = 0
        when (background) {
            "glass" -> {
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h,
                    intArrayOf(
                        0x8CFFFFFF.toInt(), 0x4DF0FAF6.toInt(),
                        0x33122922.toInt(),
                    ),
                    floatArrayOf(0f, 0.34f, 1f),
                )
                drawBlob(
                    canvas, w * 0.18f, h * 0.10f, u * 0.86f,
                    intArrayOf(0x59FFFFFF.toInt(), 0x00FFFFFF.toInt()),
                )
                drawBlob(
                    canvas, w * 0.86f, h * 0.90f, u * 0.78f,
                    intArrayOf(0x4037B79A.toInt(), 0x0037B79A.toInt()),
                )
                drawBlob(
                    canvas, w * 0.50f, h * 0.42f, u * 0.95f,
                    intArrayOf(0x1FFFFFFF.toInt(), 0x00FFFFFF.toInt()),
                )
                drawGradientRect(
                    canvas, rect, 0f, 0f, w * 0.72f, h,
                    intArrayOf(
                        0x4DFFFFFF.toInt(), 0x0DFFFFFF.toInt(),
                        0x14FFFFFF.toInt(),
                    ),
                    floatArrayOf(0f, 0.48f, 1f),
                )
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h * 0.36f,
                    intArrayOf(0x38FFFFFF.toInt(), 0x00FFFFFF.toInt()),
                )
                drawGradientRect(
                    canvas, rect, 0f, h * 0.52f, 0f, h,
                    intArrayOf(0x00000000, 0x52071F19.toInt()),
                )
                edgeTop = 0xB3FFFFFF.toInt()
                edgeMid = 0x59FFFFFF.toInt()
                edgeBottom = 0x3D061C16.toInt()
                highlight = 0xCCFFFFFF.toInt()
            }
            "mist" -> {
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h,
                    intArrayOf(
                        0xF2FBF9F5.toInt(), 0xE8F5FAF7.toInt(),
                        0xDDEBF3EE.toInt(),
                    ),
                    floatArrayOf(0f, 0.45f, 1f),
                )
                drawBlob(
                    canvas, w * 0.20f, h * 0.20f, u * 0.95f,
                    intArrayOf(0x66D3ECE1.toInt(), 0x00D3ECE1.toInt()),
                )
                drawBlob(
                    canvas, w * 0.86f, h * 0.78f, u * 0.85f,
                    intArrayOf(0x55D9E9F3.toInt(), 0x00D9E9F3.toInt()),
                )
                drawBlob(
                    canvas, w * 0.55f, h * 0.05f, u * 0.85f,
                    intArrayOf(0x99FFFFFF.toInt(), 0x00FFFFFF.toInt()),
                )
                drawGradientRect(
                    canvas, rect, 0f, 0f, w * 0.72f, h,
                    intArrayOf(
                        0x33FFFFFF, 0x00FFFFFF, 0x1AFFFFFF.toInt(),
                    ),
                    floatArrayOf(0f, 0.50f, 1f),
                )
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h * 0.34f,
                    intArrayOf(0x40FFFFFF.toInt(), 0x00FFFFFF.toInt()),
                )
                drawGradientRect(
                    canvas, rect, 0f, h * 0.55f, 0f, h,
                    intArrayOf(0x00000000, 0x242B4C42.toInt()),
                )
                edgeTop = 0xE6FFFFFF.toInt()
                edgeMid = 0xA6FFFFFF.toInt()
                edgeBottom = 0x7A4D665D.toInt()
                highlight = 0xE6FFFFFF.toInt()
            }
            "dark" -> {
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h,
                    intArrayOf(
                        0xFF192E28.toInt(), 0xFF142520.toInt(),
                        0xFF11201B.toInt(),
                    ),
                    floatArrayOf(0f, 0.45f, 1f),
                )
                drawBlob(
                    canvas, w * 0.82f, h * 0.08f, u * 0.95f,
                    intArrayOf(0x1F2FB59A.toInt(), 0x002FB59A.toInt()),
                )
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h * 0.42f,
                    intArrayOf(0x331B332B.toInt(), 0x00142520.toInt()),
                )
                drawGradientRect(
                    canvas, rect, 0f, h * 0.50f, 0f, h,
                    intArrayOf(0x00000000, 0x52091310.toInt()),
                )
                edgeTop = 0x4D9BC7B8.toInt()
                edgeMid = 0x2E22372F.toInt()
                edgeBottom = 0x520B1513.toInt()
                highlight = 0x4DFFFFFF.toInt()
            }
            "light" -> {
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h,
                    intArrayOf(
                        0xFFFFFFFF.toInt(), 0xFFFFFFFF.toInt(),
                        0xFFF3F7F5.toInt(),
                    ),
                    floatArrayOf(0f, 0.56f, 1f),
                )
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h * 0.30f,
                    intArrayOf(0xFFFFFFFF.toInt(), 0x00F5FAF8.toInt()),
                )
                drawGradientRect(
                    canvas, rect, 0f, h * 0.55f, 0f, h,
                    intArrayOf(0x00000000, 0x1FBDD3CB.toInt()),
                )
                edgeTop = 0xFFEDF4F1.toInt()
                edgeMid = 0xFFE0E8E4.toInt()
                edgeBottom = 0xFFC9D9D2.toInt()
                highlight = 0xCCFFFFFF.toInt()
            }
            "golden" -> {
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h,
                    intArrayOf(
                        0xFFF9EDD1.toInt(), 0xFFEFD395.toInt(),
                        0xFFDDB566.toInt(), 0xFFC4933F.toInt(),
                    ),
                    floatArrayOf(0f, 0.30f, 0.68f, 1f),
                )
                drawBlob(
                    canvas, w * 0.22f, h * 0.10f, u * 1.0f,
                    intArrayOf(0x99FFF9E8.toInt(), 0x00FFF9E8.toInt()),
                )
                drawBlob(
                    canvas, w * 0.88f, h * 0.90f, u * 0.85f,
                    intArrayOf(0x55A86B1C.toInt(), 0x00A86B1C.toInt()),
                )
                drawGradientRect(
                    canvas, rect, 0f, 0f, w, h,
                    intArrayOf(
                        0x4DFFFFFF.toInt(), 0x00FFFFFF.toInt(),
                        0x267A5214.toInt(),
                    ),
                    floatArrayOf(0f, 0.42f, 1f),
                )
                drawGradientRect(
                    canvas, rect, 0f, h * 0.48f, 0f, h,
                    intArrayOf(0x00000000, 0x594A2C08.toInt()),
                )
                edgeTop = 0xCCFFF9E6.toInt()
                edgeMid = 0x80F4E2B2.toInt()
                edgeBottom = 0x805A3A0D.toInt()
                highlight = 0xCCFFFFFF.toInt()
            }
            "liquid" -> {
                drawGradientRect(
                    canvas, rect, 0f, 0f, w, h,
                    intArrayOf(
                        0xFF0D5A50.toInt(), 0xFF0A3D38.toInt(),
                        0xFF0B625B.toInt(), 0xFF072D29.toInt(),
                    ),
                    floatArrayOf(0f, 0.35f, 0.72f, 1f),
                )
                drawBlob(
                    canvas, w * 0.78f, h * 0.18f, u * 0.85f,
                    intArrayOf(0x8C4FD2BE.toInt(), 0x004FD2BE.toInt()),
                )
                drawBlob(
                    canvas, w * 0.12f, h * 0.58f, u * 0.80f,
                    intArrayOf(0x7A0FA488.toInt(), 0x000FA488.toInt()),
                )
                drawBlob(
                    canvas, w * 0.86f, h * 0.86f, u * 0.70f,
                    intArrayOf(0x6625B9A7.toInt(), 0x0025B9A7.toInt()),
                )
                drawBlob(
                    canvas, w * 0.22f, h * 0.84f, u * 0.55f,
                    intArrayOf(0x66E8C57A.toInt(), 0x00E8C57A.toInt()),
                )
                drawWaveFill(
                    canvas, w, h, 0.60f, 0.54f, 0.08f,
                    intArrayOf(0x552CC2AC.toInt(), 0x14072E29.toInt()),
                )
                drawWaveFill(
                    canvas, w, h, 0.72f, 0.66f, 0.06f,
                    intArrayOf(0x4D0B6B5D.toInt(), 0x14051C19.toInt()),
                )
                drawWaveFill(
                    canvas, w, h, 0.84f, 0.79f, 0.045f,
                    intArrayOf(0x400C8373.toInt(), 0x1A031512.toInt()),
                )
                drawWaveCrest(
                    canvas, w, h, 0.72f, 0.66f, 0.06f,
                    0x55F0D089.toInt(), max(2f, u * 0.006f),
                )
                drawGradientRect(
                    canvas, rect, 0f, 0f, w * 0.95f, h * 0.62f,
                    intArrayOf(0x38FFFFFF.toInt(), 0x00FFFFFF.toInt()),
                    floatArrayOf(0f, 0.58f),
                )
                drawGradientRect(
                    canvas, rect, 0f, h * 0.55f, 0f, h,
                    intArrayOf(0x00000000, 0x66031A16.toInt()),
                )
                edgeTop = 0x66D6F5EC.toInt()
                edgeMid = 0x33FFFFFF.toInt()
                edgeBottom = 0x26031612.toInt()
                highlight = 0x80FFFFFF.toInt()
            }
            "night" -> {
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h,
                    intArrayOf(
                        0xFF12332B.toInt(), 0xFF0A1F1A.toInt(),
                        0xFF040E0C.toInt(),
                    ),
                    floatArrayOf(0f, 0.42f, 1f),
                )
                drawBlob(
                    canvas, w * 0.76f, h * 0.14f, u * 0.90f,
                    intArrayOf(0x4D2CAE94.toInt(), 0x002CAE94.toInt()),
                )
                drawBlob(
                    canvas, w * 0.12f, h * 0.82f, u * 0.55f,
                    intArrayOf(0x1F0E6B5C.toInt(), 0x000E6B5C.toInt()),
                )
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h * 0.35f,
                    intArrayOf(0x1F8FD6C4.toInt(), 0x008FD6C4.toInt()),
                )
                drawGradientRect(
                    canvas, rect, 0f, h * 0.50f, 0f, h,
                    intArrayOf(0x00000000, 0x66020806.toInt()),
                )
                edgeTop = 0x4D8CC4B4.toInt()
                edgeMid = 0x262C4A41.toInt()
                edgeBottom = 0x33040B09.toInt()
                highlight = 0x66D6F1E9.toInt()
            }
            "waves" -> {
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h,
                    intArrayOf(
                        0xFF114A40.toInt(), 0xFF0B352F.toInt(),
                        0xFF07241F.toInt(),
                    ),
                    floatArrayOf(0f, 0.50f, 1f),
                )
                drawBlob(
                    canvas, w * 0.18f, h * 0.16f, u * 0.85f,
                    intArrayOf(0x332CB8A0.toInt(), 0x002CB8A0.toInt()),
                )
                drawWaveFill(
                    canvas, w, h, 0.58f, 0.50f, 0.095f,
                    intArrayOf(0x3D2FB8A2.toInt(), 0x141A5A4F.toInt()),
                )
                drawWaveFill(
                    canvas, w, h, 0.72f, 0.64f, 0.075f,
                    intArrayOf(0x4D12836F.toInt(), 0x140B3B34.toInt()),
                )
                drawWaveFill(
                    canvas, w, h, 0.86f, 0.78f, 0.055f,
                    intArrayOf(0x520E6558.toInt(), 0x1F051C18.toInt()),
                )
                drawWaveCrest(
                    canvas, w, h, 0.58f, 0.50f, 0.095f,
                    0x66E9C780.toInt(), max(2f, u * 0.0065f),
                )
                drawGradientRect(
                    canvas, rect, 0f, 0f, 0f, h * 0.32f,
                    intArrayOf(0x2EFFFFFF.toInt(), 0x00FFFFFF.toInt()),
                )
                drawGradientRect(
                    canvas, rect, 0f, h * 0.55f, 0f, h,
                    intArrayOf(0x00000000, 0x59030F0D.toInt()),
                )
                edgeTop = 0x59D9F3EA.toInt()
                edgeMid = 0x33FFFFFF.toInt()
                edgeBottom = 0x26031512.toInt()
                highlight = 0x73FFFFFF.toInt()
            }
            else -> {
                // Transparent has no panel; applySurface keeps it hidden.
            }
        }
        if (highlight != 0) {
            val lineY = max(2f, u * 0.010f)
            val lineWidth = max(2f, u * 0.0065f)
            val hi = surfacePaint().apply {
                style = Paint.Style.STROKE
                strokeWidth = lineWidth
                strokeCap = Paint.Cap.ROUND
                shader = LinearGradient(
                    w * 0.18f, 0f, w * 0.82f, 0f,
                    intArrayOf(0x00FFFFFF, highlight, 0x00FFFFFF),
                    floatArrayOf(0f, 0.5f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawLine(w * 0.18f, lineY, w * 0.82f, lineY, hi)
        }
        canvas.restore()
        if (edgeTop != 0) {
            val stroke = max(2f, u * 0.0075f)
            val inset = stroke / 2f
            val edgePath = Path().apply {
                addRoundRect(
                    RectF(inset, inset, w - inset, h - inset),
                    max(0f, radius - inset),
                    max(0f, radius - inset),
                    Path.Direction.CW,
                )
            }
            val edgePaint = surfacePaint().apply {
                style = Paint.Style.STROKE
                strokeWidth = stroke
                shader = LinearGradient(
                    0f, 0f, 0f, h,
                    intArrayOf(edgeTop, edgeMid, edgeBottom),
                    floatArrayOf(0f, 0.48f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawPath(edgePath, edgePaint)
        }
        surfaceCache.put(key, bitmap)
        return bitmap
    }

    /**
     * Hero photo, gradient shade and rounded corners in one bitmap — exactly
     * the image card the gallery preview draws.
     */
    private fun heroCardBitmap(
        context: Context,
        hero: String,
        wDp: Float,
        hDp: Float,
    ): Bitmap? {
        return try {
            val resId = context.resources.getIdentifier(
                "hero_$hero", "drawable", context.packageName,
            )
            if (resId == 0) return null
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeResource(context.resources, resId, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            val outW = (wDp * 2f).toInt().coerceIn(320, 1200)
            val outH = (hDp * 2f).toInt().coerceIn(200, 900)
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= outW &&
                bounds.outHeight / (sample * 2) >= outH
            ) {
                sample *= 2
            }
            val source = BitmapFactory.decodeResource(
                context.resources, resId,
                BitmapFactory.Options().apply { inSampleSize = sample },
            ) ?: return null
            val bitmap = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val pxPerDp = outW / max(1f, wDp)
            val radius = min(wDp, hDp) * 0.16f * pxPerDp
            val clip = Path().apply {
                addRoundRect(
                    RectF(0f, 0f, outW.toFloat(), outH.toFloat()),
                    radius, radius, Path.Direction.CW,
                )
            }
            canvas.clipPath(clip)
            val scale = max(
                outW.toFloat() / source.width, outH.toFloat() / source.height,
            )
            val srcW = (outW / scale).toInt().coerceAtMost(source.width)
            val srcH = (outH / scale).toInt().coerceAtMost(source.height)
            val srcX = (source.width - srcW) / 2
            val srcY = (source.height - srcH) / 2
            canvas.drawBitmap(
                source,
                Rect(srcX, srcY, srcX + srcW, srcY + srcH),
                Rect(0, 0, outW, outH),
                Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG),
            )
            if (source !== bitmap) source.recycle()
            val shade = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f, 0f, 0f, outH.toFloat(),
                    intArrayOf(0x240A0C1E, 0x000A0C1E, 0x610A0C1E),
                    floatArrayOf(0f, 0.45f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(0f, 0f, outW.toFloat(), outH.toFloat(), shade)
            bitmap
        } catch (_: Exception) {
            null
        }
    }

    // --------------------------------------------------------- the designs

    private fun renderCircular(
        context: Context,
        views: RemoteViews,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
    ) {
        val side = min(w, h)
        val desired = theme.contentScale
        val baseCount = 0.105f * side
        val baseLabel = 0.052f * side
        val baseName = 0.185f * side
        val baseTime = 0.115f * side
        val label = if (state.iqamaPhase) "متبقٍّ على الإقامة" else "متبقٍّ على الأذان"
        val (face, ampm) = clockParts(state.displayMs)
        val wideCountdown = "23:59:59"
        val availW = 0.58f * w
        val availH = 0.82f * side
        val baseW = max(
            max(
                textWidth(context, wideCountdown, baseCount),
                textWidth(context, label, baseLabel),
            ),
            max(
                textWidth(context, state.displayName, baseName, "amiri"),
                textWidth(context, face, baseTime) +
                    textWidth(context, ampm, baseTime * 0.55f) + 3f,
            ),
        )
        val baseH = lineHeight(baseCount, 1.22f) +
            lineHeight(baseLabel, 1.25f) +
            lineHeight(baseName, 1.38f) +
            lineHeight(baseTime, 1.22f)
        val effective = contentCap(
            desired,
            min(availW / max(1f, baseW), availH / max(1f, baseH)),
        )
        views.setImageViewBitmap(
            R.id.widget_ring,
            ringBitmap(theme.ring, state.progress, side),
        )
        val floor = floorDp(effective)
        val countSize = fitTextSize(
            context, wideCountdown, baseCount * effective, availW,
            effective, minDp = FIT_TEXT_DP,
        )
        val remainingMs = state.targetMs - System.currentTimeMillis()
        val staticId = id(context, "widget_countdown_static")
        if (state.countdownVisible && remainingMs >= 3_600_000L) {
            val totalMinutes = remainingMs / 60_000L
            val h = totalMinutes / 60L
            val m = totalMinutes % 60L
            views.setViewVisibility(R.id.widget_countdown, View.GONE)
            if (staticId != 0) {
                views.setViewVisibility(staticId, View.VISIBLE)
                text(
                    views, staticId, String.format(Locale.US, "%d:%02d", h, m),
                    theme.countdown, countSize, floor,
                )
            }
        } else {
            views.setViewVisibility(R.id.widget_countdown, View.VISIBLE)
            if (staticId != 0) views.setViewVisibility(staticId, View.GONE)
            countdown(
                views, R.id.widget_countdown, state,
                theme.countdown, countSize, floor,
            )
        }
        val labelSize = fitTextSize(
            context, label, baseLabel * effective, availW,
            effective, minDp = FIT_TEXT_DP,
        )
        text(
            views, R.id.widget_countdown_label, label,
            withAlpha(theme.countdown, 0.68f), labelSize, floor,
        )
        views.setViewVisibility(
            R.id.widget_countdown_label,
            if (state.countdownVisible) View.VISIBLE else View.GONE,
        )
        val nameSize = fitTextSize(
            context, state.displayName, baseName * effective, availW,
            effective, style = "amiri", minDp = FIT_TEXT_DP,
        )
        text(
            views, R.id.widget_next_name,
            state.displayName, theme.name, nameSize, floor,
        )
        var timeSize = baseTime * effective
        var ampmSize = timeSize * 0.55f
        if (effective > 1f) {
            val rowW = textWidth(context, face, timeSize) +
                textWidth(context, ampm, ampmSize) + 3f
            if (rowW > availW && rowW > 0f) {
                val f = (availW / rowW).coerceIn(0.5f, 1f)
                timeSize *= f
                ampmSize *= f
            }
        }
        text(
            views, R.id.widget_next_time,
            face, theme.time, timeSize, floor,
        )
        text(
            views, R.id.widget_next_ampm, ampm,
            withAlpha(theme.time, 0.68f), ampmSize, floor,
        )
    }

    private fun renderGlassBar(
        context: Context,
        views: RemoteViews,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
    ) {
        val desired = theme.contentScale
        val label = if (state.iqamaPhase) {
            "إقامة ${state.displayName}"
        } else {
            "الصلاة القادمة"
        }
        val (face, ampm) = clockParts(state.displayMs)
        val chipLabel = if (state.iqamaPhase) "الإقامة بعد" else "بعد"
        val wideCountdown = "23:59:59"
        // Keep the existing geometry fit at 100%: the bar shrinks its type
        // when the member makes it shorter or narrow enough to meet the chip.
        val heightScale = min(
            1f,
            (h - 10f).coerceAtLeast(24f) / (0.72f * h).coerceAtLeast(1f),
        )
        val innerPad = w * (0.053f + 0.035f)
        val gap = w * 0.055f
        val chipEstimate = 1.78f * h
        val colW = (w - innerPad - gap - chipEstimate).coerceAtLeast(40f)
        val rowNeed = 2.0f * h + 0.03f * w
        val fit = (colW / rowNeed).coerceIn(0.45f, 1f)
        val geom = min(heightScale, fit)
        val gapW = 20f
        val baseLeftH = lineHeight(0.2f * h * geom, 1.22f) +
            lineHeight(0.4f * h * geom, 1.25f)
        val baseChipH = lineHeight(0.18f * h * geom, 1.22f) +
            lineHeight(0.34f * h * geom, 1.22f) + 8f
        val baseNeedH = max(baseLeftH, baseChipH) + 8f
        val effective = contentCap(desired, h / max(1f, baseNeedH))
        val pStart = 18f * effective
        val pEnd = 12f * effective
        val pV = 4f * effective
        val cPadH = 16f * effective
        val cPadV = 4f * effective
        setPaddingDp(
            views, context, id(context, "widget_content"),
            pStart, pV, pEnd, pV,
        )
        setPaddingDp(
            views, context, R.id.widget_chip_bg,
            cPadH, cPadV, cPadH, cPadV,
        )
        val innerW = (w - pStart - pEnd).coerceAtLeast(24f)
        val maxChipW = max(24f, (innerW - gapW * effective) * 0.46f)
        val chipTextMax = max(12f, maxChipW - cPadH * 2f)
        val chipLabelSize = fitTextSize(
            context, chipLabel, 0.18f * h * geom * effective,
            chipTextMax, effective, minDp = FIT_TEXT_DP,
        )
        val chipCountSize = fitTextSize(
            context, wideCountdown, 0.34f * h * geom * effective,
            chipTextMax, effective, minDp = FIT_TEXT_DP,
        )
        val chipW = max(
            textWidth(context, chipLabel, chipLabelSize),
            textWidth(context, wideCountdown, chipCountSize),
        ) + cPadH * 2f
        val leftMaxW = max(20f, innerW - gapW * effective - chipW)
        val labelSize = fitTextSize(
            context, label, 0.2f * h * geom * effective,
            leftMaxW, effective, minDp = FIT_TEXT_DP,
        )
        val nameBase = 0.4f * h * geom * effective
        val timeBase = 0.36f * h * geom * effective
        val ampmBase = timeBase * 0.55f
        val rowNatural = textWidth(context, state.displayName, nameBase) +
            textWidth(context, face, timeBase) +
            textWidth(context, ampm, ampmBase) + 13f
        val rowFit = if (effective > 1f && rowNatural > leftMaxW) {
            (leftMaxW / rowNatural).coerceIn(0.45f, 1f)
        } else {
            1f
        }
        val nameSize = fitTextSize(
            context, state.displayName, nameBase * rowFit,
            leftMaxW, effective, minDp = FIT_TEXT_DP,
        )
        val timeSize = fitTextSize(
            context, face, timeBase * rowFit,
            leftMaxW, effective, minDp = FIT_TEXT_DP,
        )
        val ampmSize = fitTextSize(
            context, ampm, ampmBase * rowFit,
            leftMaxW, effective, minDp = FIT_TEXT_DP,
        )
        val floor = floorDp(effective)
        text(
            views, R.id.widget_next_label, label,
            withAlpha(theme.title, 0.68f), labelSize, floor,
        )
        text(
            views, R.id.widget_next_name,
            state.displayName, theme.name, nameSize, floor,
        )
        text(
            views, R.id.widget_next_time,
            face, theme.time, timeSize, floor,
        )
        text(
            views, R.id.widget_next_ampm, ampm,
            withAlpha(theme.time, 0.68f), ampmSize, floor,
        )
        // Solid capsule: the countdown colour is its fill, ink contrasts it.
        tintBackground(
            views, R.id.widget_chip_bg, theme.countdown, 0xFFFFFFFF.toInt(),
        )
        val ink = contrastInk(theme.countdown)
        text(
            views, R.id.widget_chip_label, chipLabel,
            withAlpha(ink, 0.75f), chipLabelSize, floor,
        )
        countdown(
            views, R.id.widget_countdown, state,
            ink, chipCountSize, floor,
        )
    }

    /**
     * Header title + subtitle (start-aligned) and the countdown pill. Returns
     * the measured header height in dp so the rows below can shrink-to-fit
     * inside the exact remaining height.
     */
    private fun renderHeader(
        context: Context,
        views: RemoteViews,
        theme: Theme,
        state: State,
        title: String,
        subtitle: String,
        baseTitleSize: Float,
        innerWidth: Float,
        scale: Float,
    ): Float {
        val chipLabel = if (state.iqamaPhase) "الإقامة بعد" else "بعد"
        val wideCount = "23:59:59"
        val chipFont = baseTitleSize * 0.82f * scale
        var padH = 11f * scale
        var padV = 5f * scale
        val gap = 5f
        val maxChipW = max(18f, innerWidth * 0.48f)
        var textMax = max(4f, maxChipW - padH * 2f - gap)
        var chipLabelSize = fitTextSize(
            context, chipLabel, chipFont, textMax, scale, minDp = FIT_TEXT_DP,
        )
        var chipCountSize = fitTextSize(
            context, wideCount, chipFont, textMax, scale, minDp = FIT_TEXT_DP,
        )
        var chipW = padH * 2f + gap + max(
            textWidth(context, chipLabel, chipLabelSize),
            textWidth(context, wideCount, chipCountSize),
        )
        if (chipW > maxChipW && chipW > 0f) {
            val f = (maxChipW / chipW).coerceIn(0.4f, 1f)
            padH = max(2f, padH * f)
            padV = max(1.5f, padV * f)
            val fittedFont = chipFont * f
            textMax = max(4f, maxChipW - padH * 2f - gap)
            chipLabelSize = fitTextSize(
                context, chipLabel, fittedFont, textMax, scale,
                minDp = FIT_TEXT_DP,
            )
            chipCountSize = fitTextSize(
                context, wideCount, fittedFont, textMax, scale,
                minDp = FIT_TEXT_DP,
            )
            chipW = padH * 2f + gap + max(
                textWidth(context, chipLabel, chipLabelSize),
                textWidth(context, wideCount, chipCountSize),
            )
        }
        val leftAvail = max(10f, innerWidth - 10f - chipW)
        val titleSize = fitTextSize(
            context, title, baseTitleSize * scale, leftAvail, scale,
            minDp = 6.5f,
        )
        val subSize = if (subtitle.isEmpty()) {
            0f
        } else {
            fitTextSize(
                context, subtitle, baseTitleSize * scale * 0.72f, leftAvail,
                scale, style = "regular", minDp = 6f,
            )
        }
        val floor = floorDp(scale)
        text(
            views, R.id.widget_location, title, theme.title,
            titleSize, floor,
        )
        text(
            views, R.id.widget_subtitle, subtitle,
            withAlpha(theme.title, 0.68f), subSize, floor,
        )
        views.setViewVisibility(
            R.id.widget_subtitle,
            if (subtitle.isEmpty()) View.GONE else View.VISIBLE,
        )
        setPaddingDp(views, context, R.id.widget_chip_bg, padH, padV, padH, padV)
        tintBackground(
            views, R.id.widget_chip_bg,
            withAlpha(theme.title, 0.16f), withAlpha(0xFFFFFFFF.toInt(), 0.16f),
        )
        text(
            views, R.id.widget_chip_label, chipLabel, theme.countdown,
            chipLabelSize, floor,
        )
        countdown(
            views, R.id.widget_countdown, state, theme.countdown,
            chipCountSize, floor,
        )
        val leftH = lineHeight(titleSize, 1.18f) +
            if (subtitle.isEmpty()) 0f else lineHeight(subSize, 1.18f)
        val chipH = max(chipLabelSize, chipCountSize) * 1.2f + padV * 2f
        return max(leftH, chipH)
    }

    /**
     * Tints a rounded shape background without replacing it. Android 12+
     * supports the remote `setBackgroundTintList` ColorStateList call, which
     * keeps the XML corners; older launchers fall back to a solid colour.
     * Default colours keep the XML shape untouched.
     */
    private fun tintBackground(
        views: RemoteViews,
        viewId: Int,
        color: Int,
        defaultColor: Int,
    ) {
        if (viewId == 0 || color == defaultColor) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            views.setColorStateList(
                viewId, "setBackgroundTintList", ColorStateList.valueOf(color),
            )
        } else {
            views.setInt(viewId, "setBackgroundColor", color)
        }
    }

    private fun renderGrid(
        context: Context,
        views: RemoteViews,
        family: String,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
    ) {
        val geom = min(1f, h / (0.34f * w).coerceAtLeast(1f))
        val baseHeader = 0.046f * w * geom
        val baseName = 0.039f * w * geom
        val baseTime = 0.047f * w * geom
        val basePadH = 18f
        val basePadV = 15f
        val baseHeaderH = max(
            lineHeight(baseHeader, 1.18f) +
                lineHeight(baseHeader * 0.72f, 1.18f),
            baseHeader * 0.82f * 1.2f + 10f,
        )
        val baseColH = lineHeight(baseName, 1.18f) +
            lineHeight(baseTime, 1.18f)
        val baseNeedH = basePadV * 2f + baseHeaderH + baseColH
        val effective = contentCap(theme.contentScale, h / max(1f, baseNeedH))
        setPaddingDp(
            views, context, id(context, "widget_content"),
            basePadH * effective, basePadV * effective,
            basePadH * effective, basePadV * effective,
        )
        val innerW = (w - basePadH * 2f * effective).coerceAtLeast(20f)
        val innerH = (h - basePadV * 2f * effective).coerceAtLeast(20f)
        val now = System.currentTimeMillis()
        val heading: String
        val subtitle: String
        if (family == "gridImage") {
            heading = state.location.ifEmpty { "خطوة" }
            subtitle = if (state.iqamaPhase) "إقامة ${state.displayName}"
            else "الصلاة القادمة ${state.displayName}"
        } else {
            heading = "مواقيت اليوم"
            subtitle = "${weekdayLabel(now)} ${dateLine(now)}"
        }
        val headerH = renderHeader(
            context, views, theme, state, heading, subtitle,
            baseHeader, innerW, effective,
        )
        val remaining = max(4f, innerH - headerH)
        val colSpace = if (family == "gridImage") remaining / 1.5f else remaining / 1.1f
        val cellW = max(8f, innerW / 5f - 4f)
        var nameSize = baseName * effective
        var timeSize = baseTime * effective
        val byKey = state.entries.filter { it.dayIndex == state.shownDay }
            .associateBy { it.key }
        if (effective > 1f) {
            var maxNameW = 0f
            var maxTimeW = 0f
            for (key in PRAYER_KEYS) {
                val entry = byKey[key]
                val label = entry?.label ?: PRAYER_LABELS[key] ?: key
                maxNameW = max(maxNameW, textWidth(context, label, nameSize))
                val (face, ampm) = clockParts(entry?.ms ?: 0L)
                maxTimeW = max(
                    maxTimeW,
                    textWidth(context, face, timeSize) +
                        textWidth(context, ampm, timeSize * 0.55f) + 2f,
                )
            }
            val maxCellW = cellW * 0.94f
            val fitW = min(
                maxCellW / max(1f, maxNameW),
                maxCellW / max(1f, maxTimeW),
            )
            val needH = lineHeight(nameSize, 1.18f) +
                lineHeight(timeSize, 1.18f)
            val fitColH = (colSpace * 0.92f) / max(1f, needH)
            val f = min(1f, min(fitW, fitColH)).coerceAtLeast(0.35f)
            nameSize *= f
            timeSize *= f
        }
        val floor = floorDp(effective)
        for (key in PRAYER_KEYS) {
            val entry = byKey[key]
            val highlighted = state.highlightedKey == key
            val past = entry != null && entry.ms <= now && !highlighted
            val bgId = id(context, "widget_col_bg_$key")
            if (bgId != 0) {
                views.setViewVisibility(bgId, if (highlighted) View.VISIBLE else View.GONE)
                if (highlighted) {
                    views.setInt(bgId, "setColorFilter", theme.highlight)
                    views.setInt(bgId, "setImageAlpha", 255)
                }
            }
            val nameColor = when {
                highlighted -> withAlpha(theme.highlightInk, 0.68f)
                past -> withAlpha(theme.name, 0.45f)
                else -> withAlpha(theme.name, 0.68f)
            }
            val timeColor = when {
                highlighted -> theme.highlightInk
                past -> withAlpha(theme.time, 0.45f)
                else -> theme.time
            }
            val label = entry?.label ?: PRAYER_LABELS[key] ?: key
            val fittedName = fitTextSize(
                context, label, nameSize, cellW * 0.94f, effective,
                minDp = FIT_TEXT_DP,
            )
            text(
                views, id(context, "widget_name_$key"),
                label, nameColor, fittedName, floor,
            )
            val (face, ampm) = clockParts(entry?.ms ?: 0L)
            var faceSize = timeSize
            var ampmSize = faceSize * 0.55f
            if (effective > 1f) {
                val natural = textWidth(context, face, faceSize) +
                    textWidth(context, ampm, ampmSize) + 2f
                if (natural > cellW * 0.94f && natural > 0f) {
                    val f = (cellW * 0.94f / natural).coerceIn(0.4f, 1f)
                    faceSize *= f
                    ampmSize *= f
                }
            }
            text(
                views, id(context, "widget_time_$key"), face,
                timeColor, faceSize, floor,
            )
            text(
                views, id(context, "widget_ampm_$key"), ampm,
                withAlpha(timeColor, 0.68f), ampmSize, floor,
            )
        }
    }

    private fun renderArc(
        context: Context,
        views: RemoteViews,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
    ) {
        val geom = min(1f, h / (0.42f * w).coerceAtLeast(1f))
        val baseHeader = 0.046f * w * geom
        val baseHeaderH = max(
            lineHeight(baseHeader, 1.18f) +
                lineHeight(baseHeader * 0.72f, 1.18f),
            baseHeader * 0.82f * 1.2f + 10f,
        )
        val basePadH = 18f
        val basePadTop = 15f
        val basePadBottom = 10f
        val fitH = (h - 12f) / max(
            1f,
            basePadTop + basePadBottom + baseHeaderH,
        )
        val effective = contentCap(theme.contentScale, fitH)
        setPaddingDp(
            views, context, id(context, "widget_content"),
            basePadH * effective, basePadTop * effective,
            basePadH * effective, basePadBottom * effective,
        )
        val innerW = (w - basePadH * 2f * effective).coerceAtLeast(20f)
        val (face, ampm) = clockParts(state.displayMs)
        val heading = if (state.iqamaPhase) {
            "إقامة ${state.displayName} $face $ampm".trim()
        } else {
            "${state.displayName} $face $ampm".trim()
        }
        renderHeader(
            context, views, theme, state, heading,
            if (state.iqamaPhase) "عدّاد الإقامة" else "الصلاة القادمة",
            baseHeader, innerW, effective,
        )
        views.setImageViewBitmap(
            R.id.widget_arc,
            arcBitmap(context, theme, state, effective),
        )
    }

    private fun renderList(
        context: Context,
        views: RemoteViews,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
    ) {
        val baseHeader = 0.05f * w
        val basePadH = 18f
        val basePadV = 15f
        val baseRowPadH = 16f
        val baseGap = 8f
        val rowH = h / 7f
        val baseFont = min(0.058f * w, rowH * 0.54f)
        val baseIqamaFont = min(0.055f * w, rowH * 0.52f)
        val rows = if (state.iqamaPhase) 6 else 5
        val baseHeaderH = max(
            lineHeight(baseHeader, 1.18f) +
                lineHeight(baseHeader * 0.72f, 1.18f),
            baseHeader * 0.82f * 1.2f + 10f,
        )
        val baseRowTextH = lineHeight(max(baseFont, baseIqamaFont), 1.22f)
        val baseNeedH = basePadV * 2f + baseHeaderH + baseGap +
            rows * baseRowTextH
        val effective = contentCap(theme.contentScale, h / max(1f, baseNeedH))
        setPaddingDp(
            views, context, id(context, "widget_content"),
            basePadH * effective, basePadV * effective,
            basePadH * effective, basePadV * effective,
        )
        val innerW = (w - basePadH * 2f * effective).coerceAtLeast(20f)
        val innerH = (h - basePadV * 2f * effective).coerceAtLeast(20f)
        val headerH = renderHeader(
            context, views, theme, state, "اليوم", state.location,
            baseHeader, innerW, effective,
        )
        val rowAvailH = max(
            6f,
            (innerH - headerH - baseGap) / max(1, rows),
        )
        val rowPadH = baseRowPadH * effective
        val rowContentW = max(12f, innerW - rowPadH * 2f)
        var fontSize = baseFont * effective
        var iqamaFont = baseIqamaFont * effective
        val byKey = state.entries.filter { it.dayIndex == state.shownDay }
            .associateBy { it.key }
        if (effective > 1f) {
            var maxNatural = 0f
            for (key in PRAYER_KEYS) {
                val entry = byKey[key]
                val label = entry?.label ?: PRAYER_LABELS[key] ?: key
                val (face, ampm) = clockParts(entry?.ms ?: 0L)
                val timeSize = fontSize * 1.08f
                val tagW = if (state.highlightedKey == key) {
                    textWidth(context, "القادمة", fontSize * 0.66f) + 8f
                } else {
                    0f
                }
                val natural = textWidth(context, label, fontSize) +
                    tagW +
                    textWidth(context, face, timeSize) +
                    textWidth(context, ampm, timeSize * 0.55f) + 2f
                maxNatural = max(maxNatural, natural)
            }
            val iqamaNatural = textWidth(context, "الإقامة", iqamaFont) +
                textWidth(context, "23:59:59", iqamaFont * 1.05f)
            val fitW = (rowContentW * 0.96f) / max(1f, max(maxNatural, iqamaNatural))
            val fitH = (rowAvailH * 0.92f) /
                max(1f, lineHeight(max(fontSize, iqamaFont), 1.22f))
            val f = min(1f, min(fitW, fitH)).coerceAtLeast(0.35f)
            fontSize *= f
            iqamaFont *= f
        }
        val floor = floorDp(effective)
        val now = System.currentTimeMillis()
        for (key in PRAYER_KEYS) {
            val entry = byKey[key]
            val highlighted = state.highlightedKey == key
            val done = entry != null && entry.ms <= now && !highlighted
            setPaddingDp(
                views, context, id(context, "widget_row_content_$key"),
                rowPadH, 0f, rowPadH, 0f,
            )
            val bgId = id(context, "widget_row_bg_$key")
            if (bgId != 0) {
                views.setViewVisibility(bgId, if (highlighted) View.VISIBLE else View.GONE)
                if (highlighted) {
                    views.setInt(bgId, "setColorFilter", theme.highlight)
                    views.setInt(bgId, "setImageAlpha", 41)
                }
            }
            val nameColor = if (done) withAlpha(theme.name, 0.42f) else theme.name
            val timeColor = if (done) withAlpha(theme.time, 0.42f) else theme.time
            val label = entry?.label ?: PRAYER_LABELS[key] ?: key
            val fittedName = fitTextSize(
                context, label, fontSize, rowContentW * 0.98f, effective,
                minDp = FIT_TEXT_DP,
            )
            text(
                views, id(context, "widget_name_$key"),
                label, nameColor, fittedName, floor,
            )
            val tagId = id(context, "widget_next_tag_$key")
            if (tagId != 0) {
                views.setViewVisibility(tagId, if (highlighted) View.VISIBLE else View.GONE)
                if (highlighted) {
                    text(
                        views, tagId, "القادمة",
                        withAlpha(theme.countdown, 0.68f),
                        fontSize * 0.66f, floor,
                    )
                }
            }
            val (face, ampm) = clockParts(entry?.ms ?: 0L)
            val timeSize = fontSize * 1.08f
            text(
                views, id(context, "widget_time_$key"), face,
                timeColor, timeSize, floor,
            )
            text(
                views, id(context, "widget_ampm_$key"), ampm,
                withAlpha(timeColor, 0.68f), timeSize * 0.55f, floor,
            )
            // The iqama row is its own row under its own prayer, exactly as
            // the preview inserts it; GONE rows take no weight.
            val iqamaRow = id(context, "widget_iqama_row_$key")
            val showRow = state.iqamaPhase && state.active?.key == key
            if (iqamaRow != 0) {
                views.setViewVisibility(iqamaRow, if (showRow) View.VISIBLE else View.GONE)
            }
            setPaddingDp(
                views, context, id(context, "widget_iqama_content_$key"),
                rowPadH, 0f, rowPadH, 0f,
            )
            if (showRow) {
                val iqamaBg = id(context, "widget_iqama_bg_$key")
                if (iqamaBg != 0) {
                    views.setInt(iqamaBg, "setColorFilter", theme.highlight)
                    views.setInt(iqamaBg, "setImageAlpha", 31)
                }
                text(
                    views, id(context, "widget_iqama_label_$key"), "الإقامة",
                    theme.name, iqamaFont, floor,
                )
                countdown(
                    views, id(context, "widget_iqama_countdown_$key"), state,
                    theme.countdown, iqamaFont * 1.05f, floor,
                )
            }
        }
    }

    private fun renderMinimal(
        context: Context,
        views: RemoteViews,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
    ) {
        val baseName = min(0.24f * w, 0.52f * h)
        val baseSub = min(0.075f * w, 0.17f * h)
        val (face, ampm) = clockParts(state.displayMs)
        val chipLabel = if (state.iqamaPhase) "الإقامة بعد" else "بعد"
        val wideCount = "23:59:59"
        val baseRowW = textWidth(context, face, baseSub) +
            textWidth(context, ampm, baseSub) +
            textWidth(context, "·", baseSub) +
            textWidth(context, chipLabel, baseSub) +
            textWidth(context, wideCount, baseSub) + 21f
        val baseW = max(textWidth(context, state.displayName, baseName, "amiri"), baseRowW)
        val baseH = lineHeight(baseName, 1.38f) + lineHeight(baseSub, 1.22f)
        val basePad = 8f
        val effective = contentCap(
            theme.contentScale,
            min(
                w / max(1f, baseW + basePad * 2f),
                (h * 0.92f) / max(1f, baseH),
            ),
        )
        setPaddingDp(
            views, context, id(context, "widget_content"),
            basePad * effective, 0f, basePad * effective, 0f,
        )
        val innerW = (w - basePad * 2f * effective).coerceAtLeast(12f)
        val nameSize = fitTextSize(
            context, state.displayName, baseName * effective, innerW,
            effective, style = "amiri", minDp = FIT_TEXT_DP,
        )
        var subSize = baseSub * effective
        if (effective > 1f) {
            val natural = textWidth(context, face, subSize) +
                textWidth(context, ampm, subSize) +
                textWidth(context, "·", subSize) +
                textWidth(context, chipLabel, subSize) +
                textWidth(context, wideCount, subSize) + 21f
            if (natural > innerW * 0.96f && natural > 0f) {
                subSize *= (innerW * 0.96f / natural).coerceIn(0.4f, 1f)
            }
        }
        val floor = floorDp(effective)
        text(
            views, R.id.widget_next_name,
            state.displayName, theme.name, nameSize, floor,
        )
        text(
            views, R.id.widget_next_time,
            face, theme.time, subSize, floor,
        )
        text(
            views, R.id.widget_next_ampm, ampm,
            theme.time, subSize, floor,
        )
        text(
            views, R.id.widget_separator, "·",
            withAlpha(theme.time, 0.68f), subSize, floor,
        )
        text(
            views, R.id.widget_next_label, chipLabel,
            withAlpha(theme.time, 0.68f), subSize, floor,
        )
        countdown(
            views, R.id.widget_countdown, state,
            theme.countdown, subSize, floor,
        )
        val tailVisibility = if (state.countdownVisible) View.VISIBLE else View.GONE
        views.setViewVisibility(R.id.widget_separator, tailVisibility)
        views.setViewVisibility(R.id.widget_next_label, tailVisibility)
    }

    private fun renderTimeDate(
        context: Context,
        views: RemoteViews,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
    ) {
        val side = min(w, h)
        val desired = theme.contentScale
        val baseDay = 0.135f * side
        val baseMonth = 0.06f * side
        val baseClock = 0.175f * side
        val baseNext = 0.072f * side
        val baseRemaining = 0.064f * side
        val now = System.currentTimeMillis()
        val (hijriDay, hijriMonth) = hijriDayMonth(now)
        val (nowFace, nowAmpm) = clockParts(now)
        val (prayerFace, _) = clockParts(state.displayMs)
        val nextText = "${state.displayName} $prayerFace"
        val remaining = compactRemaining(state.targetMs - now)
        val remainingText = if (state.iqamaPhase) "الإقامة $remaining" else remaining
        val availW = 0.58f * w
        val availH = 0.82f * side
        val baseW = max(
            max(
                textWidth(context, hijriDay, baseDay),
                textWidth(context, hijriMonth, baseMonth),
            ),
            max(
                max(
                    textWidth(context, nowFace, baseClock, "regular") +
                        textWidth(context, nowAmpm, baseClock * 0.42f) + 3f,
                    textWidth(context, nextText, baseNext),
                ),
                textWidth(context, remainingText, baseRemaining),
            ),
        )
        val baseH = side * 0.6271f
        val effective = contentCap(
            desired,
            min(availW / max(1f, baseW), availH / max(1f, baseH)),
        )
        views.setImageViewBitmap(
            R.id.widget_ring,
            ringBitmap(theme.ring, state.progress, side),
        )
        val daySize = fitTextSize(
            context, hijriDay, baseDay * effective, availW, effective,
            minDp = FIT_TEXT_DP,
        )
        val monthSize = fitTextSize(
            context, hijriMonth, baseMonth * effective, availW, effective,
            minDp = FIT_TEXT_DP,
        )
        var clockSize = baseClock * effective
        var ampmSize = clockSize * 0.42f
        if (effective > 1f) {
            val natural = textWidth(context, nowFace, clockSize, "regular") +
                textWidth(context, nowAmpm, ampmSize) + 3f
            if (natural > availW && natural > 0f) {
                val f = (availW / natural).coerceIn(0.4f, 1f)
                clockSize *= f
                ampmSize *= f
            }
        }
        val nextSize = fitTextSize(
            context, nextText, baseNext * effective, availW, effective,
            minDp = FIT_TEXT_DP,
        )
        val remainingSize = fitTextSize(
            context, remainingText, baseRemaining * effective, availW, effective,
            minDp = FIT_TEXT_DP,
        )
        val floor = floorDp(effective)
        text(
            views, R.id.widget_hijri_day, hijriDay,
            theme.date, daySize, floor,
        )
        text(
            views, R.id.widget_hijri_month, hijriMonth,
            withAlpha(theme.date, 0.72f), monthSize, floor,
        )
        text(
            views, R.id.widget_clock_face, nowFace,
            theme.clock, clockSize, floor,
        )
        text(
            views, R.id.widget_clock_ampm, nowAmpm,
            withAlpha(theme.clock, 0.72f), ampmSize, floor,
        )
        text(
            views, R.id.widget_next_line, nextText,
            theme.prayerLine, nextSize, floor,
        )
        text(
            views, R.id.widget_remaining, remainingText,
            theme.remaining, remainingSize, floor,
        )
    }

    // -------------------------------------------------------------- bitmaps

    private fun ringBitmap(
        ringColor: Int,
        progress: Float,
        sideDp: Float,
    ): Bitmap {
        val size = (sideDp * 3f).toInt().coerceIn(384, 900)
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val centre = size / 2f
        // The ring is part of the frame: the content-size control scales the
        // text and countdown inside it, never the ring's size or thickness.
        val stroke = size * 0.05f
        val radius = size * 0.41f
        val track = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
            color = withAlpha(ringColor, 0.34f)
        }
        val arc = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
            color = ringColor
        }
        canvas.drawCircle(centre, centre, radius, track)
        if (progress > 0.002f) {
            val rect = RectF(centre - radius, centre - radius, centre + radius, centre + radius)
            canvas.drawArc(rect, -90f, 360f * progress.coerceIn(0f, 1f), false, arc)
        }
        return bitmap
    }

    private var arcTypeface: Typeface? = null

    private fun labelTypeface(context: Context): Typeface {
        arcTypeface?.let { return it }
        val loaded = try {
            Typeface.createFromAsset(
                context.assets,
                "flutter_assets/assets/fonts/ibm_plex_sans_arabic/" +
                    "IBMPlexSansArabic-Bold.ttf",
            )
        } catch (_: Exception) {
            Typeface.create("sans-serif", Typeface.BOLD)
        }
        arcTypeface = loaded
        return loaded
    }

    /**
     * The day arc: five obligatory prayers on five evenly spaced nodes along
     * a clean arch. Done prayers carry a check, the next prayer is ringed,
     * upcoming prayers are hollow, and the filled arc grows from node to node.
     * Mirrors the Dart _ArcPainter geometry exactly.
     */
    private fun arcBitmap(
        context: Context,
        theme: Theme,
        state: State,
        requestedScale: Float = theme.contentScale,
    ): Bitmap {
        val width = 1080
        val height = 420
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val cw = width.toFloat()
        val ch = height.toFloat()
        val baseLabel = min(cw * 0.036f, ch * 0.15f)
        val cellW = cw / PRAYER_KEYS.size
        val maxUnitW = PRAYER_KEYS.maxOf { key ->
            textWidth(context, PRAYER_LABELS[key] ?: key, baseLabel)
        }
        val labelWCap = (cellW * 0.94f) / max(1f, maxUnitW)
        val labelHCap = (ch * 0.24f / 1.4f) / max(1f, baseLabel)
        val effective = requestedScale.coerceIn(
            CONTENT_SCALE_MIN,
            max(1f, min(labelWCap, labelHCap)),
        )
        val labelSize = baseLabel * effective
        val labelH = labelSize * 1.4f
        val labelTop = ch - labelH - ch * 0.01f

        val baseDotR = max(4.5f, min(cw * 0.022f, ch * 0.065f))
        val dotR = max(3.2f, baseDotR * effective)
        val baseStroke = max(2.5f, baseDotR * 0.45f)
        val stroke = max(2f, baseStroke * effective)
        val outer = dotR * 2.05f
        val baselineY: Float
        var top = ch * 0.06f
        if (effective > 1f) {
            val margin = max(ch * 0.05f, outer + 1f)
            baselineY = labelTop - margin
            top = min(
                max(top, outer + 1f),
                max(ch * 0.06f, baselineY - 4f),
            )
        } else {
            baselineY = labelTop - ch * 0.05f
        }
        val cx = cw / 2f
        val radiusX = cw * 0.40f
        val radiusY = max(4f, baselineY - top)

        val day = state.entries.filter { it.dayIndex == state.shownDay }
            .associateBy { it.key }
        val times = PRAYER_KEYS.map { day[it]?.ms ?: 0L }
        val now = System.currentTimeMillis()
        val progress = when {
            times.any { it <= 0L } -> 0f
            now <= times.first() -> 0f
            now >= times.last() -> 1f
            else -> {
                var p = 1f
                for (i in 0 until times.size - 1) {
                    val start = times[i]
                    val end = times[i + 1]
                    if (now >= start && now < end) {
                        val span = (end - start).toFloat()
                        val within = if (span <= 0f) 0f else (now - start).toFloat() / span
                        p = (i + within.coerceIn(0f, 1f)) / (times.size - 1)
                        break
                    }
                }
                p
            }
        }

        val rect = RectF(
            cx - radiusX, baselineY - radiusY,
            cx + radiusX, baselineY + radiusY,
        )
        val track = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
            color = withAlpha(theme.ring, 0.22f)
        }
        val progressPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
            color = theme.ring
        }
        canvas.drawArc(rect, 180f, 180f, false, track)
        if (progress > 0.002f) {
            canvas.drawArc(
                rect, 180f, 180f * progress.coerceIn(0f, 1f), false,
                progressPaint,
            )
        }

        val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textAlign = Paint.Align.CENTER
            typeface = labelTypeface(context)
            textSize = labelSize
        }
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
        }
        val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val ink = contrastInk(theme.ring)
        for (i in PRAYER_KEYS.indices) {
            val key = PRAYER_KEYS[i]
            val entry = day[key]
            val next = state.highlightedKey == key
            val done = entry != null && entry.ms <= now && !next
            val x = cw * (i + 0.5f) / PRAYER_KEYS.size
            val ratio = ((x - cx) / radiusX).coerceIn(-1f, 1f)
            val y = baselineY - radiusY * sqrt(max(0f, 1f - ratio * ratio))
            when {
                next -> {
                    fillPaint.color = withAlpha(theme.ring, 0.18f)
                    canvas.drawCircle(x, y, dotR * 2.05f, fillPaint)
                    strokePaint.strokeWidth = stroke * 0.8f
                    strokePaint.color = withAlpha(theme.ring, 0.65f)
                    canvas.drawCircle(x, y, dotR * 1.55f, strokePaint)
                    fillPaint.color = theme.ring
                    canvas.drawCircle(x, y, dotR, fillPaint)
                }
                done -> {
                    fillPaint.color = theme.ring
                    canvas.drawCircle(x, y, dotR, fillPaint)
                    val check = Path().apply {
                        moveTo(x - dotR * 0.46f, y)
                        lineTo(x - dotR * 0.08f, y + dotR * 0.38f)
                        lineTo(x + dotR * 0.50f, y - dotR * 0.38f)
                    }
                    strokePaint.strokeWidth = max(1.4f, dotR * 0.32f)
                    strokePaint.color = ink
                    canvas.drawPath(check, strokePaint)
                }
                else -> {
                    fillPaint.color = withAlpha(theme.ring, 0.10f)
                    canvas.drawCircle(x, y, dotR, fillPaint)
                    strokePaint.strokeWidth = stroke * 0.78f
                    strokePaint.color = withAlpha(theme.name, 0.55f)
                    canvas.drawCircle(x, y, dotR, strokePaint)
                }
            }
            labelPaint.color = when {
                next -> theme.name
                done -> withAlpha(theme.ring, 0.9f)
                else -> withAlpha(theme.name, 0.68f)
            }
            val label = entry?.label ?: PRAYER_LABELS[key] ?: key
            val textBaseline = labelTop + labelH * 0.5f + labelSize * 0.36f
            canvas.drawText(label, x, textBaseline, labelPaint)
        }
        return bitmap
    }
}
