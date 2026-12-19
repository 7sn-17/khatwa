%PACKAGE%

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.icu.util.IslamicCalendar
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * The native home-screen prayer widgets: eight designs, three sizes each.
 *
 * Dart writes the schedule snapshot; this file only reads it. Every text size
 * is a proportion of the widget's real size (AppWidgetManager options), so
 * resizing scales the whole design and nothing ever crosses the ring, the
 * bar or the card — including with a large system font, whose scale is
 * capped before it can push text out of its safe area.
 */
open class KhatwaWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val id = KhatwaWidgetUpdater.familyAndSize(javaClass) ?: return
        for (widgetId in appWidgetIds) {
            KhatwaWidgetUpdater.render(context, appWidgetManager, widgetId, id.first, id.second)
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
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        val id = KhatwaWidgetUpdater.familyAndSize(javaClass) ?: return
        KhatwaWidgetUpdater.render(context, appWidgetManager, appWidgetId, id.first, id.second)
        KhatwaWidgetUpdater.scheduleNext(context)
    }
}

class KhatwaWidgetCircularSmall : KhatwaWidgetProvider()
class KhatwaWidgetCircularMedium : KhatwaWidgetProvider()
class KhatwaWidgetCircularLarge : KhatwaWidgetProvider()
class KhatwaWidgetGlassBarSmall : KhatwaWidgetProvider()
class KhatwaWidgetGlassBarMedium : KhatwaWidgetProvider()
class KhatwaWidgetGlassBarLarge : KhatwaWidgetProvider()
class KhatwaWidgetGridImageSmall : KhatwaWidgetProvider()
class KhatwaWidgetGridImageMedium : KhatwaWidgetProvider()
class KhatwaWidgetGridImageLarge : KhatwaWidgetProvider()
class KhatwaWidgetGridSmall : KhatwaWidgetProvider()
class KhatwaWidgetGridMedium : KhatwaWidgetProvider()
class KhatwaWidgetGridLarge : KhatwaWidgetProvider()
class KhatwaWidgetArcSmall : KhatwaWidgetProvider()
class KhatwaWidgetArcMedium : KhatwaWidgetProvider()
class KhatwaWidgetArcLarge : KhatwaWidgetProvider()
class KhatwaWidgetListSmall : KhatwaWidgetProvider()
class KhatwaWidgetListMedium : KhatwaWidgetProvider()
class KhatwaWidgetListLarge : KhatwaWidgetProvider()
class KhatwaWidgetMinimalSmall : KhatwaWidgetProvider()
class KhatwaWidgetMinimalMedium : KhatwaWidgetProvider()
class KhatwaWidgetMinimalLarge : KhatwaWidgetProvider()
class KhatwaWidgetDateSmall : KhatwaWidgetProvider()
class KhatwaWidgetDateMedium : KhatwaWidgetProvider()
class KhatwaWidgetDateLarge : KhatwaWidgetProvider()

class KhatwaWidgetTickReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        try {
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
    private const val TICK_ACTION = "khatwa.widget.TICK"
    private const val ALARM_REQUEST = 0x5701
    private const val SOON_REQUEST = 0x5702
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
    // Sunday first, matching Calendar.DAY_OF_WEEK.
    private val WEEKDAYS = listOf(
        "الأحَد", "الاثنين", "الثُّلاثاء", "الأربعاء", "الخميس", "الجُمُعَة", "السَّبْت",
    )

    // Order matters for familyAndSize prefix matching: gridImage before grid.
    private val providers: Map<String, Map<String, Class<*>>> = mapOf(
        "circular" to mapOf(
            "small" to KhatwaWidgetCircularSmall::class.java,
            "medium" to KhatwaWidgetCircularMedium::class.java,
            "large" to KhatwaWidgetCircularLarge::class.java,
        ),
        "glassBar" to mapOf(
            "small" to KhatwaWidgetGlassBarSmall::class.java,
            "medium" to KhatwaWidgetGlassBarMedium::class.java,
            "large" to KhatwaWidgetGlassBarLarge::class.java,
        ),
        "gridImage" to mapOf(
            "small" to KhatwaWidgetGridImageSmall::class.java,
            "medium" to KhatwaWidgetGridImageMedium::class.java,
            "large" to KhatwaWidgetGridImageLarge::class.java,
        ),
        "grid" to mapOf(
            "small" to KhatwaWidgetGridSmall::class.java,
            "medium" to KhatwaWidgetGridMedium::class.java,
            "large" to KhatwaWidgetGridLarge::class.java,
        ),
        "arc" to mapOf(
            "small" to KhatwaWidgetArcSmall::class.java,
            "medium" to KhatwaWidgetArcMedium::class.java,
            "large" to KhatwaWidgetArcLarge::class.java,
        ),
        "list" to mapOf(
            "small" to KhatwaWidgetListSmall::class.java,
            "medium" to KhatwaWidgetListMedium::class.java,
            "large" to KhatwaWidgetListLarge::class.java,
        ),
        "minimal" to mapOf(
            "small" to KhatwaWidgetMinimalSmall::class.java,
            "medium" to KhatwaWidgetMinimalMedium::class.java,
            "large" to KhatwaWidgetMinimalLarge::class.java,
        ),
        "date" to mapOf(
            "small" to KhatwaWidgetDateSmall::class.java,
            "medium" to KhatwaWidgetDateMedium::class.java,
            "large" to KhatwaWidgetDateLarge::class.java,
        ),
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
        val background: Int,
        val opacity: Float,
        val mode: String,
        val showIqama: Boolean,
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

    fun familyAndSize(clazz: Class<*>): Pair<String, String>? {
        val name = clazz.simpleName
        if (!name.startsWith("KhatwaWidget")) return null
        val rest = name.removePrefix("KhatwaWidget")
        for (family in providers.keys) {
            val cap = family.replaceFirstChar { it.uppercase() }
            if (rest.startsWith(cap)) {
                val tail = rest.removePrefix(cap)
                for (size in listOf("Small", "Medium", "Large")) {
                    if (tail == size) return family to size.lowercase()
                }
            }
        }
        return null
    }

    fun widgetClass(family: String, size: String): Class<*>? =
        providers[family]?.get(size)

    private fun configPrefs(context: Context) =
        context.getSharedPreferences(PRAYER_PREFS, Context.MODE_PRIVATE)

    private fun widgetConfigKey(widgetId: Int) = "widget_config_$widgetId"

    private fun pendingConfigKey(family: String, size: String) =
        "widget_pending_${family}_${size}"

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
        size: String,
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
        // same family/size keep their own appearance.
        val key = pendingConfigKey(family, size)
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
        size: String,
        configJson: String = "",
    ): Boolean {
        if (Build.VERSION.SDK_INT < 26) return false
        val clazz = widgetClass(family, size) ?: return false
        return try {
            val manager = AppWidgetManager.getInstance(context)
            if (!manager.isRequestPinAppWidgetSupported) return false
            if (configJson.isNotEmpty()) {
                configPrefs(context).edit()
                    .putString(pendingConfigKey(family, size), configJson)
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
            for ((family, sizes) in providers) {
                for ((size, clazz) in sizes) {
                    val ids = try {
                        manager.getAppWidgetIds(ComponentName(context, clazz))
                    } catch (_: Exception) {
                        IntArray(0)
                    }
                    if (ids.contains(widgetId)) {
                        render(context, manager, widgetId, family, size)
                        return true
                    }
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
        for ((family, sizes) in providers) {
            for ((size, clazz) in sizes) {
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
                            "size" to size,
                            "config" to (stored ?: ""),
                        ),
                    )
                }
            }
        }
        return out
    }

    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for ((family, sizes) in providers) {
            for ((size, clazz) in sizes) {
                val ids = try {
                    manager.getAppWidgetIds(ComponentName(context, clazz))
                } catch (_: Exception) {
                    IntArray(0)
                }
                for (id in ids) render(context, manager, id, family, size)
            }
        }
    }

    fun scheduleSoon(context: Context) {
        scheduleAt(context, System.currentTimeMillis() + 4000L, SOON_REQUEST)
    }

    /**
     * One alarm at the next moment anything can change: a prayer, an iqama,
     * or midnight (date widget, hero image, a fresh day of times). The
     * chronometers tick by themselves, so nothing wakes per second; a
     * quarter-hour watchdog re-arms the chain if an exact alarm was refused.
     */
    fun scheduleNext(context: Context) {
        try {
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
            val watchdog = now + 15 * 60_000L
            if (next > watchdog) {
                scheduleAt(context, watchdog, ALARM_REQUEST, exact = false)
            } else {
                scheduleAt(context, next, ALARM_REQUEST, exact = true)
            }
        } catch (_: Exception) {
            scheduleAt(context, System.currentTimeMillis() + 15 * 60_000L, ALARM_REQUEST)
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
            cal.calculationType = IslamicCalendar.CalculationType.ISLAMIC_UMMALQURA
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

    private fun defaultMode(family: String): String = when (family) {
        "circular", "minimal" -> "transparent"
        "glassBar" -> "glass"
        "gridImage" -> "image"
        else -> "dark"
    }

    private fun theme(config: JSONObject, family: String): Theme {
        val white = 0xFFFFFFFF.toInt()
        val ring = config.optInt("ringColor", white)
        val mode = config.optString("backgroundMode", "")
            .ifEmpty { defaultMode(family) }
        val background = if (config.has("backgroundColor")) {
            config.optInt("backgroundColor", white)
        } else {
            when (mode) {
                "dark" -> 0xFF0A100D.toInt()
                else -> white
            }
        }
        val opacity = if (config.has("opacity")) {
            config.optDouble("opacity", 1.0).coerceIn(0.0, 1.0).toFloat()
        } else {
            when (mode) {
                "glass" -> 0.16f
                "dark" -> 0.62f
                "light" -> 0.88f
                "transparent" -> 0f
                else -> 1f
            }
        }
        return Theme(
            ring = ring,
            countdown = config.optInt("countdownColor", ring),
            name = config.optInt("nameColor", ring),
            time = config.optInt("timeColor", ring),
            title = config.optInt("titleColor", config.optInt("nameColor", ring)),
            background = background,
            opacity = opacity,
            mode = mode,
            showIqama = config.optBoolean("showIqama", true),
        )
    }

    private fun withAlpha(color: Int, alpha: Float): Int = Color.argb(
        (Color.alpha(color) * alpha.coerceIn(0f, 1f)).toInt(),
        Color.red(color), Color.green(color), Color.blue(color),
    )

    private fun contrastInk(color: Int): Int {
        val luminance = (0.299 * Color.red(color) +
            0.587 * Color.green(color) +
            0.114 * Color.blue(color)) / 255.0
        return if (luminance > 0.62) 0xFF14181A.toInt() else 0xFFFFFFFF.toInt()
    }

    // ------------------------------------------------------------ rendering

    /** Real widget size in dp, falling back to the provider's default. */
    private fun widgetSize(
        manager: AppWidgetManager,
        widgetId: Int,
        family: String,
        size: String,
    ): Pair<Float, Float> {
        val fallback = when (family to size) {
            "circular" to "small" -> 105f to 105f
            "circular" to "medium" -> 135f to 135f
            "circular" to "large" -> 175f to 175f
            "glassBar" to "small" -> 250f to 56f
            "glassBar" to "medium" -> 320f to 72f
            "glassBar" to "large" -> 360f to 92f
            "minimal" to "small" -> 120f to 110f
            "minimal" to "medium" -> 180f to 130f
            "minimal" to "large" -> 250f to 165f
            "list" to "small" -> 180f to 200f
            "list" to "medium" -> 250f to 260f
            "list" to "large" -> 320f to 320f
            "arc" to "small" -> 250f to 150f
            "arc" to "medium" -> 320f to 185f
            "arc" to "large" -> 360f to 225f
            "date" to "small" -> 250f to 110f
            "date" to "medium" -> 320f to 140f
            "date" to "large" -> 360f to 180f
            else -> when (size) {
                "small" -> 210f to 140f
                "large" -> 340f to 210f
                else -> 280f to 170f
            }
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

    /** Layout bucket (padding scale only); text scales from the real size. */
    private fun layoutBucket(family: String, w: Float, h: Float): String {
        val score = if (family == "circular") min(w, h) else w
        return when {
            family == "circular" && score < 120f -> "small"
            family == "circular" && score < 165f -> "medium"
            family == "circular" -> "large"
            score < 215f -> "small"
            score < 305f -> "medium"
            else -> "large"
        }
    }

    fun render(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        family: String,
        size: String,
    ) {
        val (w, h) = widgetSize(manager, widgetId, family, size)
        val resourceFamily = when (family) {
            "gridImage" -> "grid_image"
            "glassBar" -> "glass_bar"
            else -> family
        }
        val layoutId = context.resources.getIdentifier(
            "widget_${resourceFamily}_${layoutBucket(family, w, h)}",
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
        val openIntent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra("khatwa_open_prayer", true)
        }
        views.setOnClickPendingIntent(
            R.id.widget_root,
            PendingIntent.getActivity(
                context,
                widgetId,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )

        val config = resolveConfig(context, widgetId, family, size, snapshot)
        val theme = theme(config, family)
        val state = buildState(snapshot, theme)
        val fontDivisor = fontDivisor(context)
        applyBackground(context, views, family, theme, state, w, h)

        when (family) {
            "circular" -> renderCircular(views, theme, state, w, h, fontDivisor)
            "glassBar" -> renderGlassBar(views, theme, state, w, h, fontDivisor)
            "gridImage", "grid" ->
                renderGrid(context, views, family, theme, state, w, h, fontDivisor)
            "arc" -> renderArc(context, views, theme, state, w, h, fontDivisor)
            "list" -> renderList(context, views, theme, state, w, h, fontDivisor)
            "minimal" -> renderMinimal(views, theme, state, w, h, fontDivisor)
            "date" -> renderDate(views, theme, w, h, fontDivisor)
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

    /** Cap the system font scale so large fonts cannot clip the design. */
    private fun fontDivisor(context: Context): Float {
        val scale = context.resources.configuration.fontScale
        return if (scale > 1.15f) scale / 1.15f else 1f
    }

    private fun id(context: Context, name: String): Int =
        context.resources.getIdentifier(name, "id", context.packageName)

    private fun text(
        views: RemoteViews,
        viewId: Int,
        value: String,
        color: Int,
        sizeSp: Float,
        fontDivisor: Float,
    ) {
        if (viewId == 0) return
        views.setTextViewText(viewId, value)
        views.setTextColor(viewId, color)
        views.setTextViewTextSize(
            viewId, TypedValue.COMPLEX_UNIT_SP, max(7f, sizeSp) / fontDivisor,
        )
    }

    private fun countdown(
        views: RemoteViews,
        viewId: Int,
        state: State,
        color: Int,
        sizeSp: Float,
        fontDivisor: Float,
    ) {
        if (viewId == 0) return
        views.setTextColor(viewId, color)
        views.setTextViewTextSize(
            viewId, TypedValue.COMPLEX_UNIT_SP, max(7f, sizeSp) / fontDivisor,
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

    private fun applyBackground(
        context: Context,
        views: RemoteViews,
        family: String,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
    ) {
        val imageMode = family == "gridImage" && theme.mode == "image"
        if (family == "gridImage") {
            views.setViewVisibility(
                R.id.widget_bg_image, if (imageMode) View.VISIBLE else View.GONE,
            )
            views.setViewVisibility(
                R.id.widget_shade, if (imageMode) View.VISIBLE else View.GONE,
            )
            if (imageMode) {
                val bitmap = heroBitmap(context, state.hero, w, h)
                if (bitmap != null) {
                    views.setImageViewBitmap(R.id.widget_bg_image, bitmap)
                } else {
                    val imageId = context.resources.getIdentifier(
                        "hero_${state.hero}", "drawable", context.packageName,
                    )
                    if (imageId != 0) views.setImageViewResource(R.id.widget_bg_image, imageId)
                }
            }
        }
        val panelId = id(context, "widget_panel")
        val borderId = id(context, "widget_panel_border")
        if (theme.mode == "transparent" || imageMode || theme.opacity <= 0.001f) {
            if (panelId != 0) views.setViewVisibility(panelId, View.GONE)
            if (borderId != 0) {
                if (imageMode) {
                    views.setViewVisibility(borderId, View.VISIBLE)
                    views.setInt(borderId, "setColorFilter", 0xFFFFFFFF.toInt())
                    views.setInt(borderId, "setImageAlpha", 64)
                } else {
                    views.setViewVisibility(borderId, View.GONE)
                }
            }
            return
        }
        if (panelId != 0) {
            views.setViewVisibility(panelId, View.VISIBLE)
            views.setInt(panelId, "setColorFilter", theme.background)
            views.setInt(panelId, "setImageAlpha", (theme.opacity * 255f).toInt())
        }
        if (borderId != 0) {
            val borderAlpha = when (theme.mode) {
                "glass" -> 0.28f
                "light" -> 0.14f
                else -> 0.18f
            }
            views.setViewVisibility(borderId, View.VISIBLE)
            views.setInt(borderId, "setColorFilter", theme.title)
            views.setInt(borderId, "setImageAlpha", (borderAlpha * 255f).toInt())
        }
    }

    /** Translucent countdown capsule used by the card headers. */
    private fun headerChip(
        views: RemoteViews,
        theme: Theme,
        state: State,
        w: Float,
        fontDivisor: Float,
        scale: Float = 1f,
    ) {
        views.setInt(R.id.widget_chip_bg, "setColorFilter", theme.title)
        views.setInt(R.id.widget_chip_bg, "setImageAlpha", 36)
        text(
            views, R.id.widget_chip_label,
            if (state.iqamaPhase) "الإقامة بعد" else "بعد",
            withAlpha(theme.countdown, 0.8f), 0.036f * w * scale, fontDivisor,
        )
        countdown(
            views, R.id.widget_countdown, state,
            theme.countdown, 0.04f * w * scale, fontDivisor,
        )
    }

    private fun header(
        views: RemoteViews,
        theme: Theme,
        title: String,
        subtitle: String,
        w: Float,
        fontDivisor: Float,
        scale: Float = 1f,
    ) {
        text(views, R.id.widget_location, title, theme.title, 0.047f * w * scale, fontDivisor)
        text(
            views, R.id.widget_subtitle, subtitle,
            theme.dimTitle, 0.034f * w * scale, fontDivisor,
        )
        views.setViewVisibility(
            R.id.widget_subtitle, if (subtitle.isEmpty()) View.GONE else View.VISIBLE,
        )
    }

    // --------------------------------------------------------- the designs

    private fun renderCircular(
        views: RemoteViews,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
        fontDivisor: Float,
    ) {
        val side = min(w, h)
        views.setImageViewBitmap(
            R.id.widget_ring, ringBitmap(theme.ring, state.progress, side),
        )
        // Everything lives in the central 66% safe area (layout weights);
        // sizes are fractions of the diameter, as in the approved design.
        countdown(views, R.id.widget_countdown, state, theme.countdown, 0.112f * side, fontDivisor)
        text(
            views, R.id.widget_countdown_label,
            if (state.iqamaPhase) "متبقٍّ على الإقامة" else "متبقٍّ على الأذان",
            theme.dimName, 0.052f * side, fontDivisor,
        )
        views.setViewVisibility(
            R.id.widget_countdown_label,
            if (state.countdownVisible) View.VISIBLE else View.GONE,
        )
        text(views, R.id.widget_next_name, state.displayName, theme.name, 0.195f * side, fontDivisor)
        val (face, ampm) = clockParts(state.displayMs)
        text(views, R.id.widget_next_time, face, theme.time, 0.118f * side, fontDivisor)
        text(
            views, R.id.widget_next_ampm, ampm,
            withAlpha(theme.time, 0.68f), 0.056f * side, fontDivisor,
        )
    }

    private fun renderGlassBar(
        views: RemoteViews,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
        fontDivisor: Float,
    ) {
        // Shrink with height so a short bar never squeezes its text out.
        val scale = min(1f, h / (0.215f * w))
        text(
            views, R.id.widget_next_label,
            if (state.iqamaPhase) "إقامة ${state.displayName}" else "الصلاة القادمة",
            theme.dimName, 0.034f * w * scale, fontDivisor,
        )
        text(views, R.id.widget_next_name, state.displayName, theme.name, 0.07f * w * scale, fontDivisor)
        val (face, ampm) = clockParts(state.displayMs)
        text(views, R.id.widget_next_time, face, theme.time, 0.062f * w * scale, fontDivisor)
        text(
            views, R.id.widget_next_ampm, ampm,
            withAlpha(theme.time, 0.68f), 0.034f * w * scale, fontDivisor,
        )
        // Solid capsule: the countdown colour is its fill, ink contrasts it.
        views.setInt(R.id.widget_chip_bg, "setColorFilter", theme.countdown)
        views.setInt(R.id.widget_chip_bg, "setImageAlpha", 255)
        val ink = contrastInk(theme.countdown)
        text(
            views, R.id.widget_chip_label,
            if (state.iqamaPhase) "الإقامة بعد" else "بعد",
            withAlpha(ink, 0.75f), 0.03f * w * scale, fontDivisor,
        )
        countdown(views, R.id.widget_countdown, state, ink, 0.055f * w * scale, fontDivisor)
    }

    private fun renderGrid(
        context: Context,
        views: RemoteViews,
        family: String,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
        fontDivisor: Float,
    ) {
        val scale = min(1f, h / (0.34f * w))
        if (family == "gridImage") {
            header(
                views, theme,
                state.location.ifEmpty { "خطوة" },
                if (state.iqamaPhase) "إقامة ${state.displayName}"
                else "الصلاة القادمة ${state.displayName}",
                w, fontDivisor, scale,
            )
        } else {
            header(
                views, theme, "مواقيت اليوم",
                dateLine(System.currentTimeMillis()), w, fontDivisor, scale,
            )
        }
        headerChip(views, theme, state, w, fontDivisor, scale)
        val byKey = state.entries.filter { it.dayIndex == state.shownDay }
            .associateBy { it.key }
        val now = System.currentTimeMillis()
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
                highlighted -> withAlpha(theme.highlightInk, 0.72f)
                past -> withAlpha(theme.name, 0.45f)
                else -> theme.dimName
            }
            val timeColor = when {
                highlighted -> theme.highlightInk
                past -> withAlpha(theme.time, 0.45f)
                else -> theme.time
            }
            text(
                views, id(context, "widget_name_$key"),
                entry?.label ?: PRAYER_LABELS[key] ?: key,
                nameColor, 0.039f * w * scale, fontDivisor,
            )
            val (face, ampm) = clockParts(entry?.ms ?: 0L)
            text(
                views, id(context, "widget_time_$key"), face,
                timeColor, 0.047f * w * scale, fontDivisor,
            )
            text(
                views, id(context, "widget_ampm_$key"), ampm,
                withAlpha(timeColor, 0.68f), 0.029f * w * scale, fontDivisor,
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
        fontDivisor: Float,
    ) {
        val scale = min(1f, h / (0.42f * w))
        val (face, ampm) = clockParts(state.displayMs)
        header(
            views, theme,
            if (state.iqamaPhase) {
                "إقامة ${state.displayName} $face $ampm".trim()
            } else {
                "${state.displayName} $face $ampm".trim()
            },
            if (state.iqamaPhase) "العدّاد حتى الإقامة" else "الصلاة القادمة",
            w, fontDivisor, scale,
        )
        headerChip(views, theme, state, w, fontDivisor, scale)
        views.setImageViewBitmap(R.id.widget_arc, arcBitmap(context, theme, state))
    }

    private fun renderList(
        context: Context,
        views: RemoteViews,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
        fontDivisor: Float,
    ) {
        val headerScale = min(1.25f, 280f / w)
        header(
            views, theme, "اليوم", state.location, w, fontDivisor, headerScale,
        )
        headerChip(views, theme, state, w, fontDivisor, headerScale)
        val byKey = state.entries.filter { it.dayIndex == state.shownDay }
            .associateBy { it.key }
        val now = System.currentTimeMillis()
        // Row height drives the type so five rows always fit the card.
        val rowH = max(24f, (h - 0.24f * w) / 5f)
        val nameSize = min(0.047f * w, 0.44f * rowH)
        val timeSize = min(0.049f * w, 0.46f * rowH)
        for (key in PRAYER_KEYS) {
            val entry = byKey[key]
            val highlighted = state.highlightedKey == key
            val done = entry != null && entry.ms <= now && !highlighted
            val bgId = id(context, "widget_row_bg_$key")
            if (bgId != 0) {
                views.setViewVisibility(bgId, if (highlighted) View.VISIBLE else View.GONE)
                if (highlighted) {
                    views.setInt(bgId, "setColorFilter", theme.highlight)
                    views.setInt(bgId, "setImageAlpha", 255)
                }
            }
            val ink = if (highlighted) theme.highlightInk else theme.name
            val nameColor = if (done) withAlpha(theme.name, 0.5f) else ink
            val timeColor = when {
                highlighted -> theme.highlightInk
                done -> withAlpha(theme.time, 0.5f)
                else -> theme.time
            }
            // Status circle: filled check for what passed, dot for next.
            val statusBg = id(context, "widget_status_bg_$key")
            if (statusBg != 0) {
                val drawable = if (done) "widget_circle_shape" else "widget_circle_border"
                val drawableId = context.resources.getIdentifier(
                    drawable, "drawable", context.packageName,
                )
                if (drawableId != 0) views.setImageViewResource(statusBg, drawableId)
                views.setInt(
                    statusBg, "setColorFilter",
                    when {
                        done -> theme.highlight
                        highlighted -> theme.highlightInk
                        else -> withAlpha(theme.name, 0.4f)
                    },
                )
                views.setInt(statusBg, "setImageAlpha", 255)
            }
            text(
                views, id(context, "widget_status_$key"),
                when {
                    done -> "✓"
                    highlighted -> "●"
                    else -> ""
                },
                when {
                    done -> theme.highlightInk
                    highlighted -> theme.highlightInk
                    else -> theme.name
                },
                nameSize * 0.72f, fontDivisor,
            )
            text(
                views, id(context, "widget_name_$key"),
                entry?.label ?: PRAYER_LABELS[key] ?: key,
                nameColor, nameSize, fontDivisor,
            )
            val (face, ampm) = clockParts(entry?.ms ?: 0L)
            text(
                views, id(context, "widget_time_$key"), face,
                timeColor, timeSize, fontDivisor,
            )
            text(
                views, id(context, "widget_ampm_$key"), ampm,
                withAlpha(timeColor, 0.68f), timeSize * 0.62f, fontDivisor,
            )
            // The iqama sub-row appears under its own prayer only.
            val iqamaRow = id(context, "widget_iqama_row_$key")
            val showRow = state.iqamaPhase && state.active?.key == key
            if (iqamaRow != 0) {
                views.setViewVisibility(iqamaRow, if (showRow) View.VISIBLE else View.GONE)
            }
            if (showRow) {
                val subInk = withAlpha(theme.highlightInk, 0.8f)
                text(
                    views, id(context, "widget_iqama_label_$key"), "الإقامة",
                    subInk, nameSize * 0.78f, fontDivisor,
                )
                countdown(
                    views, id(context, "widget_iqama_countdown_$key"), state,
                    theme.highlightInk, timeSize * 0.82f, fontDivisor,
                )
                val (iqamaFace, iqamaAmpm) = clockParts(state.active!!.iqamaMs)
                text(
                    views, id(context, "widget_iqama_time_$key"),
                    "$iqamaFace $iqamaAmpm".trim(),
                    subInk, timeSize * 0.82f, fontDivisor,
                )
            }
        }
    }

    private fun renderMinimal(
        views: RemoteViews,
        theme: Theme,
        state: State,
        w: Float,
        h: Float,
        fontDivisor: Float,
    ) {
        val nameSize = min(0.24f * w, 0.4f * h)
        val subSize = min(0.064f * w, 0.125f * h)
        text(views, R.id.widget_next_name, state.displayName, theme.name, nameSize, fontDivisor)
        val (face, ampm) = clockParts(state.displayMs)
        text(views, R.id.widget_next_time, face, theme.time, subSize, fontDivisor)
        text(
            views, R.id.widget_next_ampm, ampm,
            withAlpha(theme.time, 0.68f), subSize * 0.72f, fontDivisor,
        )
        text(
            views, R.id.widget_separator, "·",
            theme.dimName, subSize, fontDivisor,
        )
        text(
            views, R.id.widget_next_label,
            if (state.iqamaPhase) "الإقامة بعد" else "بعد",
            theme.dimName, subSize * 0.92f, fontDivisor,
        )
        countdown(views, R.id.widget_countdown, state, theme.countdown, subSize, fontDivisor)
        val tailVisibility = if (state.countdownVisible) View.VISIBLE else View.GONE
        views.setViewVisibility(R.id.widget_separator, tailVisibility)
        views.setViewVisibility(R.id.widget_next_label, tailVisibility)
    }

    private fun renderDate(
        views: RemoteViews,
        theme: Theme,
        w: Float,
        h: Float,
        fontDivisor: Float,
    ) {
        val now = System.currentTimeMillis()
        text(
            views, R.id.widget_weekday, weekdayLabel(now), theme.name,
            min(0.135f * w, 0.38f * h), fontDivisor,
        )
        text(
            views, R.id.widget_date_line, dateLine(now), theme.dimTitle,
            min(0.042f * w, 0.11f * h), fontDivisor,
        )
    }

    // -------------------------------------------------------------- bitmaps

    private fun ringBitmap(ringColor: Int, progress: Float, sideDp: Float): Bitmap {
        val size = (sideDp * 3f).toInt().coerceIn(384, 768)
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val centre = size / 2f
        val stroke = size * 0.028f
        val radius = centre - stroke / 2f - 2f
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

    /** Hero image centre-cropped to the card with rounded corners. */
    private fun heroBitmap(context: Context, hero: String, w: Float, h: Float): Bitmap? {
        return try {
            val resId = context.resources.getIdentifier(
                "hero_$hero", "drawable", context.packageName,
            )
            if (resId == 0) return null
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeResource(context.resources, resId, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            val outW = (w * 2f).toInt().coerceIn(320, 1024)
            val outH = (h * 2f).toInt().coerceIn(200, 768)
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
            val radius = 28f * (outW / max(1f, w))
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
            bitmap
        } catch (_: Exception) {
            null
        }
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
     * The day arc: Fajr at the left horizon, Isha at the right, each prayer a
     * dot on the sun's path, the elapsed part filled, the next prayer glowing
     * and the sun marking now. Drawn as one bitmap so the geometry is exact
     * at any widget size.
     */
    private fun arcBitmap(context: Context, theme: Theme, state: State): Bitmap {
        val width = 1080
        val height = 500
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val cx = width / 2f
        val cy = 442f
        val radius = 382f
        val startDeg = 172f
        val endDeg = 8f
        val rect = RectF(cx - radius, cy - radius, cx + radius, cy + radius)

        val day = state.entries.filter { it.dayIndex == state.shownDay }
            .associateBy { it.key }
        val fajr = day["fajr"]?.ms
        val isha = day["isha"]?.ms
        fun fraction(ms: Long): Float {
            if (fajr == null || isha == null || isha <= fajr) return 0f
            return ((ms - fajr).toFloat() / (isha - fajr).toFloat()).coerceIn(0f, 1f)
        }
        fun angle(frac: Float): Float = startDeg + (endDeg - startDeg) * frac
        fun point(deg: Float, r: Float = radius): Pair<Float, Float> {
            val rad = Math.toRadians(deg.toDouble())
            return (cx + r * cos(rad)).toFloat() to (cy - r * sin(rad)).toFloat()
        }

        val track = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 7f
            strokeCap = Paint.Cap.ROUND
            color = withAlpha(theme.ring, 0.34f)
        }
        val elapsed = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 7f
            strokeCap = Paint.Cap.ROUND
            color = theme.ring
        }
        // Android arc angles run clockwise from 3 o'clock: -172° is the left
        // horizon, sweeping +164° passes over the top to the right horizon.
        canvas.drawArc(rect, -startDeg, startDeg - endDeg, false, track)
        val now = System.currentTimeMillis()
        val nowFrac = fraction(now)
        if (fajr != null && now > fajr) {
            canvas.drawArc(rect, -startDeg, (startDeg - endDeg) * nowFrac, false, elapsed)
        }

        // The sun, where the day has reached.
        if (fajr != null && isha != null && now in fajr..isha) {
            val (sx, sy) = point(angle(nowFrac))
            val halo = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = withAlpha(theme.ring, 0.3f)
            }
            canvas.drawCircle(sx, sy, 30f, halo)
            val sun = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = theme.ring }
            canvas.drawCircle(sx, sy, 15f, sun)
        }

        val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textAlign = Paint.Align.CENTER
            typeface = labelTypeface(context)
        }
        for (key in PRAYER_KEYS) {
            val entry = day[key] ?: continue
            val (x, y) = point(angle(fraction(entry.ms)))
            val highlighted = state.highlightedKey == key
            val done = entry.ms <= now && !highlighted
            if (highlighted) {
                val glow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = withAlpha(theme.ring, 0.3f)
                }
                canvas.drawCircle(x, y, 34f, glow)
            }
            val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = if (done || highlighted) Paint.Style.FILL else Paint.Style.STROKE
                strokeWidth = 6f
                color = when {
                    done || highlighted -> theme.ring
                    else -> withAlpha(theme.name, 0.55f)
                }
            }
            canvas.drawCircle(x, y, if (highlighted) 17f else 14f, dot)
            labelPaint.textSize = if (highlighted) 50f else 44f
            labelPaint.color = when {
                highlighted -> theme.name
                done -> withAlpha(theme.name, 0.5f)
                else -> theme.dimName
            }
            val labelX = x.coerceIn(84f, width - 84f)
            val labelY = min(y + 66f, height - 14f)
            canvas.drawText(entry.label, labelX, labelY, labelPaint)
        }
        // Sunrise: the arc's sixth dot (simulation), label above the dot so
        // it never collides with Fajr's label below its own.
        if (state.sunriseMs > 0L) {
            val (x, y) = point(angle(fraction(state.sunriseMs)))
            val done = state.sunriseMs <= now
            val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = if (done) Paint.Style.FILL else Paint.Style.STROKE
                strokeWidth = 6f
                color = if (done) theme.ring else withAlpha(theme.name, 0.55f)
            }
            canvas.drawCircle(x, y, 14f, dot)
            labelPaint.textSize = 44f
            labelPaint.color =
                if (done) withAlpha(theme.name, 0.5f) else theme.dimName
            canvas.drawText(
                "الشروق",
                x.coerceIn(84f, width - 84f),
                max(y - 34f, 48f),
                labelPaint,
            )
        }
        return bitmap
    }
}
