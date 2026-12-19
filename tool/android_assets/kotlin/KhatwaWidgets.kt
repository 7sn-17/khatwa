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
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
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
import kotlin.math.pow
import kotlin.math.sin

/**
 * The native home-screen prayer widgets: eight designs, one resizable provider
 * each. Every design paints the exact same fixed surface (transparent ring,
 * glass pill, hero image card, or dark frosted card) and the same relative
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
class KhatwaWidgetDate : KhatwaWidgetProvider()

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
    // Sunday first, matching Calendar.DAY_OF_WEEK and the Dart preview.
    private val WEEKDAYS = listOf(
        "الأَحَد", "الاثنين", "الثُّلَاثَاء", "الأَرْبِعَاء",
        "الخَمِيس", "الجُمُعَة", "السَّبْت",
    )

    // The eight families, one resizable provider each. The member resizes a
    // placed widget on the home screen; there is no size picker.
    private val providers: Map<String, Class<*>> = linkedMapOf(
        "circular" to KhatwaWidgetCircular::class.java,
        "glassBar" to KhatwaWidgetGlassBar::class.java,
        "gridImage" to KhatwaWidgetGridImage::class.java,
        "grid" to KhatwaWidgetGrid::class.java,
        "arc" to KhatwaWidgetArc::class.java,
        "list" to KhatwaWidgetList::class.java,
        "minimal" to KhatwaWidgetMinimal::class.java,
        "date" to KhatwaWidgetDate::class.java,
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

    private fun theme(config: JSONObject): Theme {
        val white = 0xFFFFFFFF.toInt()
        val ring = config.optInt("ringColor", white)
        return Theme(
            ring = ring,
            countdown = config.optInt("countdownColor", ring),
            name = config.optInt("nameColor", ring),
            time = config.optInt("timeColor", ring),
            title = config.optInt("titleColor", config.optInt("nameColor", ring)),
            showIqama = config.optBoolean("showIqama", true),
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
            "circular" -> 175f to 175f
            "glassBar" -> 320f to 72f
            "gridImage", "grid" -> 320f to 170f
            "arc" -> 320f to 185f
            "list" -> 320f to 255f
            "minimal" -> 190f to 175f
            "date" -> 320f to 170f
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
        val (w, h) = widgetSize(manager, widgetId, family)
        val resourceFamily = when (family) {
            "gridImage" -> "grid_image"
            "glassBar" -> "glass_bar"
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

        val config = resolveConfig(context, widgetId, family, snapshot)
        val theme = theme(config)
        val state = buildState(snapshot, theme)
        val fontDivisor = fontDivisor(context)
        applySurface(context, views, family, theme, state, w, h)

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

    // ------------------------------------------------------------- surfaces

    /**
     * Paints each family's own fixed surface as one bitmap: the same radius,
     * fill and border the Dart preview draws. There is no background picker.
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
        when (family) {
            "circular", "minimal" -> {}
            "gridImage" -> {
                val bitmap = heroCardBitmap(context, state.hero, w, h)
                if (bitmap != null) {
                    views.setImageViewBitmap(R.id.widget_bg_image, bitmap)
                }
            }
            else -> {
                val bitmap = panelBitmap(family, theme, w, h)
                views.setImageViewBitmap(R.id.widget_panel, bitmap)
            }
        }
    }

    /** Dark frosted card / glass pill, matching widget_preview.dart _shell. */
    private fun panelBitmap(
        family: String,
        theme: Theme,
        wDp: Float,
        hDp: Float,
    ): Bitmap {
        val scale = 2f
        val pw = (wDp * scale).toInt().coerceIn(160, 1400)
        val ph = (hDp * scale).toInt().coerceIn(100, 1100)
        val bitmap = Bitmap.createBitmap(pw, ph, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val rect = RectF(0f, 0f, pw.toFloat(), ph.toFloat())
        val radius = if (family == "glassBar") {
            ph / 2f
        } else {
            min(wDp, hDp) * 0.16f * scale
        }
        val fill: Int
        val edge: Int
        if (family == "glassBar") {
            val darkInk = luminance(theme.title) < 0.3
            fill = Color.argb(
                (255 * if (darkInk) 0.42f else 0.13f).toInt(),
                255, 255, 255,
            )
            edge = if (darkInk) {
                Color.argb((255 * 0.16f).toInt(), 0, 0, 0)
            } else {
                Color.argb((255 * 0.24f).toInt(), 255, 255, 255)
            }
        } else {
            fill = Color.argb((255 * 0.9f).toInt(), 0x13, 0x21, 0x1D)
            edge = Color.argb((255 * 0.16f).toInt(), 255, 255, 255)
        }
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = fill
        }
        canvas.drawRoundRect(rect, radius, radius, fillPaint)
        val edgePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1f * scale
            color = edge
        }
        val inset = edgePaint.strokeWidth / 2f
        val edgeRect = RectF(inset, inset, pw - inset, ph - inset)
        canvas.drawRoundRect(edgeRect, radius, radius, edgePaint)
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
        countdown(
            views, R.id.widget_countdown, state,
            theme.countdown, 0.115f * side, fontDivisor,
        )
        text(
            views, R.id.widget_countdown_label,
            if (state.iqamaPhase) "متبقٍّ على الإقامة" else "متبقٍّ على الأذان",
            withAlpha(theme.countdown, 0.68f), 0.056f * side, fontDivisor,
        )
        views.setViewVisibility(
            R.id.widget_countdown_label,
            if (state.countdownVisible) View.VISIBLE else View.GONE,
        )
        text(
            views, R.id.widget_next_name,
            state.displayName, theme.name, 0.2f * side, fontDivisor,
        )
        val (face, ampm) = clockParts(state.displayMs)
        text(
            views, R.id.widget_next_time,
            face, theme.time, 0.125f * side, fontDivisor,
        )
        text(
            views, R.id.widget_next_ampm, ampm,
            withAlpha(theme.time, 0.68f), 0.125f * side * 0.55f, fontDivisor,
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
        // The bar is 76dp tall at its natural size; shrink only if the member
        // makes it shorter so both lines always fit. Ratios match preview.
        val scale = min(
            1f,
            (h - 14f).coerceAtLeast(24f) / (0.72f * h).coerceAtLeast(1f),
        )
        val label = if (state.iqamaPhase) {
            "إقامة ${state.displayName}"
        } else {
            "الصلاة القادمة"
        }
        text(
            views, R.id.widget_next_label, label,
            withAlpha(theme.title, 0.68f), 0.2f * h * scale, fontDivisor,
        )
        text(
            views, R.id.widget_next_name,
            state.displayName, theme.name, 0.4f * h * scale, fontDivisor,
        )
        val (face, ampm) = clockParts(state.displayMs)
        text(
            views, R.id.widget_next_time,
            face, theme.time, 0.36f * h * scale, fontDivisor,
        )
        text(
            views, R.id.widget_next_ampm, ampm,
            withAlpha(theme.time, 0.68f), 0.36f * h * scale * 0.55f, fontDivisor,
        )
        // Solid capsule: the countdown colour is its fill, ink contrasts it.
        tintBackground(
            views, R.id.widget_chip_bg, theme.countdown, 0xFFFFFFFF.toInt(),
        )
        val ink = contrastInk(theme.countdown)
        text(
            views, R.id.widget_chip_label,
            if (state.iqamaPhase) "الإقامة بعد" else "بعد",
            withAlpha(ink, 0.75f), 0.18f * h * scale, fontDivisor,
        )
        countdown(
            views, R.id.widget_countdown, state,
            ink, 0.34f * h * scale, fontDivisor,
        )
    }

    /** Header title + subtitle (both start-aligned) and countdown pill. */
    private fun header(
        views: RemoteViews,
        theme: Theme,
        title: String,
        subtitle: String,
        titleSize: Float,
        fontDivisor: Float,
    ) {
        text(views, R.id.widget_location, title, theme.title, titleSize, fontDivisor)
        text(
            views, R.id.widget_subtitle, subtitle,
            withAlpha(theme.title, 0.68f), titleSize * 0.72f, fontDivisor,
        )
        views.setViewVisibility(
            R.id.widget_subtitle, if (subtitle.isEmpty()) View.GONE else View.VISIBLE,
        )
    }

    /** Translucent countdown capsule used by the card headers. */
    private fun headerChip(
        views: RemoteViews,
        theme: Theme,
        state: State,
        chipSize: Float,
        fontDivisor: Float,
    ) {
        tintBackground(
            views, R.id.widget_chip_bg,
            withAlpha(theme.title, 0.16f), 0x29FFFFFF,
        )
        text(
            views, R.id.widget_chip_label,
            if (state.iqamaPhase) "الإقامة بعد" else "بعد",
            theme.countdown, chipSize, fontDivisor,
        )
        countdown(
            views, R.id.widget_countdown, state,
            theme.countdown, chipSize, fontDivisor,
        )
    }

    /** Tints a rounded shape background; keeps the XML shape on default colours. */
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
            // Older launchers have no remote ColorStateList tint; a solid
            // colour is better than an unreadable capsule.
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
        fontDivisor: Float,
    ) {
        val scale = min(1f, h / (0.34f * w).coerceAtLeast(1f))
        val headerSize = 0.046f * w * scale
        if (family == "gridImage") {
            header(
                views, theme,
                state.location.ifEmpty { "خطوة" },
                if (state.iqamaPhase) "إقامة ${state.displayName}"
                else "الصلاة القادمة ${state.displayName}",
                headerSize, fontDivisor,
            )
        } else {
            val now = System.currentTimeMillis()
            header(
                views, theme, "مواقيت اليوم",
                "${weekdayLabel(now)} ${dateLine(now)}",
                headerSize, fontDivisor,
            )
        }
        headerChip(views, theme, state, headerSize * 0.82f, fontDivisor)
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
                highlighted -> withAlpha(theme.highlightInk, 0.68f)
                past -> withAlpha(theme.name, 0.45f)
                else -> withAlpha(theme.name, 0.68f)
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
            val timeSize = 0.047f * w * scale
            text(
                views, id(context, "widget_time_$key"), face,
                timeColor, timeSize, fontDivisor,
            )
            text(
                views, id(context, "widget_ampm_$key"), ampm,
                withAlpha(timeColor, 0.68f), timeSize * 0.55f, fontDivisor,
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
        val scale = min(1f, h / (0.42f * w).coerceAtLeast(1f))
        val headerSize = 0.046f * w * scale
        val (face, ampm) = clockParts(state.displayMs)
        val heading = if (state.iqamaPhase) {
            "إقامة ${state.displayName} $face $ampm".trim()
        } else {
            "${state.displayName} $face $ampm".trim()
        }
        header(
            views, theme, heading,
            if (state.iqamaPhase) "عدّاد الإقامة" else "الصلاة القادمة",
            headerSize, fontDivisor,
        )
        headerChip(views, theme, state, headerSize * 0.82f, fontDivisor)
        views.setImageViewBitmap(
            R.id.widget_arc,
            arcBitmap(context, theme, state),
        )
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
        val headerSize = 0.05f * w
        header(
            views, theme, "اليوم", state.location, headerSize, fontDivisor,
        )
        headerChip(views, theme, state, headerSize * 0.82f, fontDivisor)
        val byKey = state.entries.filter { it.dayIndex == state.shownDay }
            .associateBy { it.key }
        val now = System.currentTimeMillis()
        // Same ratios as the preview: the day is seven slots tall, so five
        // rows (or six with the iqama row) always fit the card.
        val rowH = h / 7f
        val fontSize = min(0.058f * w, rowH * 0.54f)
        val iqamaFont = min(0.055f * w, rowH * 0.52f)
        for (key in PRAYER_KEYS) {
            val entry = byKey[key]
            val highlighted = state.highlightedKey == key
            val done = entry != null && entry.ms <= now && !highlighted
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
            text(
                views, id(context, "widget_name_$key"),
                entry?.label ?: PRAYER_LABELS[key] ?: key,
                nameColor, fontSize, fontDivisor,
            )
            val tagId = id(context, "widget_next_tag_$key")
            if (tagId != 0) {
                views.setViewVisibility(tagId, if (highlighted) View.VISIBLE else View.GONE)
                if (highlighted) {
                    text(
                        views, tagId, "القادمة",
                        withAlpha(theme.countdown, 0.68f),
                        fontSize * 0.66f, fontDivisor,
                    )
                }
            }
            val (face, ampm) = clockParts(entry?.ms ?: 0L)
            val timeSize = fontSize * 1.08f
            text(
                views, id(context, "widget_time_$key"), face,
                timeColor, timeSize, fontDivisor,
            )
            text(
                views, id(context, "widget_ampm_$key"), ampm,
                withAlpha(timeColor, 0.68f), timeSize * 0.55f, fontDivisor,
            )
            // The iqama row is its own row under its own prayer, exactly as
            // the preview inserts it; GONE rows take no weight.
            val iqamaRow = id(context, "widget_iqama_row_$key")
            val showRow = state.iqamaPhase && state.active?.key == key
            if (iqamaRow != 0) {
                views.setViewVisibility(iqamaRow, if (showRow) View.VISIBLE else View.GONE)
            }
            if (showRow) {
                val iqamaBg = id(context, "widget_iqama_bg_$key")
                if (iqamaBg != 0) {
                    views.setInt(iqamaBg, "setColorFilter", theme.highlight)
                    views.setInt(iqamaBg, "setImageAlpha", 31)
                }
                text(
                    views, id(context, "widget_iqama_label_$key"), "الإقامة",
                    theme.name, iqamaFont, fontDivisor,
                )
                countdown(
                    views, id(context, "widget_iqama_countdown_$key"), state,
                    theme.countdown, iqamaFont * 1.05f, fontDivisor,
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
        val nameSize = min(0.24f * w, 0.52f * h)
        val subSize = min(0.075f * w, 0.17f * h)
        text(
            views, R.id.widget_next_name,
            state.displayName, theme.name, nameSize, fontDivisor,
        )
        val (face, ampm) = clockParts(state.displayMs)
        text(
            views, R.id.widget_next_time,
            face, theme.time, subSize, fontDivisor,
        )
        text(
            views, R.id.widget_next_ampm, ampm,
            theme.time, subSize, fontDivisor,
        )
        text(
            views, R.id.widget_separator, "·",
            withAlpha(theme.time, 0.68f), subSize, fontDivisor,
        )
        text(
            views, R.id.widget_next_label,
            if (state.iqamaPhase) "الإقامة بعد" else "بعد",
            withAlpha(theme.time, 0.68f), subSize, fontDivisor,
        )
        countdown(
            views, R.id.widget_countdown, state,
            theme.countdown, subSize, fontDivisor,
        )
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
            min(0.135f * w, 0.42f * h), fontDivisor,
        )
        text(
            views, R.id.widget_date_line, dateLine(now),
            withAlpha(theme.title, 0.85f),
            min(0.042f * w, 0.14f * h), fontDivisor,
        )
    }

    // -------------------------------------------------------------- bitmaps

    private fun ringBitmap(ringColor: Int, progress: Float, sideDp: Float): Bitmap {
        val size = (sideDp * 3f).toInt().coerceIn(384, 900)
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val centre = size / 2f
        val stroke = size * 0.0275f
        val radius = size * 0.465f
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
     * The day arc: Fajr at the left horizon, Isha at the right, each prayer
     * (and sunrise) a dot on one elliptical sun path, the elapsed part filled,
     * the next prayer glowing. Mirrors the Dart _ArcPainter geometry exactly.
     */
    private fun arcBitmap(context: Context, theme: Theme, state: State): Bitmap {
        val width = 1080
        val height = 440
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val cw = width.toFloat()
        val ch = height.toFloat()
        val radiusX = cw * 0.44f
        val radiusY = ch * 0.8f
        val cx = cw / 2f
        val cy = ch * 0.86f
        val rect = RectF(cx - radiusX, cy - radiusY, cx + radiusX, cy + radiusY)
        val stroke = max(2f, radiusY * 0.025f)
        val dotR = max(3f, radiusY * 0.045f)
        val labelSize = min(cw * 0.038f, ch * 0.13f)
        val labelW = cw * 0.17f

        val day = state.entries.filter { it.dayIndex == state.shownDay }
            .associateBy { it.key }
        val fajr = day["fajr"]?.ms
        val isha = day["isha"]?.ms
        fun fraction(ms: Long): Float {
            if (fajr == null || isha == null || isha <= fajr) return 0f
            return ((ms - fajr).toFloat() / (isha - fajr).toFloat()).coerceIn(0f, 1f)
        }
        fun point(frac: Float): Pair<Float, Float> {
            val angle = Math.PI * frac
            return (cx - radiusX * cos(angle)).toFloat() to
                (cy - radiusY * sin(angle)).toFloat()
        }

        val track = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
            color = withAlpha(theme.ring, 0.34f)
        }
        val elapsed = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
            color = theme.ring
        }
        // Android angles run clockwise from +x (O'clock): 180 is the left
        // horizon, sweeping 180° over the top to the right horizon.
        canvas.drawArc(rect, 180f, 180f, false, track)
        val now = System.currentTimeMillis()
        val nowFrac = fraction(now)
        if (fajr != null && now > fajr) {
            canvas.drawArc(rect, 180f, 180f * nowFrac, false, elapsed)
        }

        val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textAlign = Paint.Align.CENTER
            typeface = labelTypeface(context)
            textSize = labelSize
        }
        val dotFill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        val dotStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }

        fun drawPoint(
            frac: Float,
            label: String,
            done: Boolean,
            highlighted: Boolean,
            sunrise: Boolean,
        ) {
            val (x, y) = point(frac)
            if (highlighted) {
                dotFill.color = withAlpha(theme.ring, 0.3f)
                canvas.drawCircle(x, y, dotR * 2.1f, dotFill)
            }
            if (done || highlighted) {
                dotFill.color = theme.ring
                canvas.drawCircle(x, y, dotR, dotFill)
            }
            dotStroke.strokeWidth = stroke * 0.8f
            dotStroke.color = if (done || highlighted) {
                theme.ring
            } else {
                withAlpha(theme.name, 0.68f)
            }
            canvas.drawCircle(x, y, dotR, dotStroke)

            labelPaint.color = if (highlighted) {
                theme.name
            } else {
                withAlpha(theme.name, 0.68f)
            }
            val labelX = (x - labelW / 2f).coerceIn(0f, cw - labelW) + labelW / 2f
            val top = if (sunrise) {
                (y - labelSize * 1.9f).coerceIn(0f, max(0f, ch - labelSize * 1.5f))
            } else {
                (y + labelSize * 0.7f).coerceIn(0f, max(0f, ch - labelSize * 1.5f))
            }
            val rawBaseline = if (sunrise) {
                top + labelSize * 0.95f
            } else {
                top + labelSize * 1.55f
            }
            val baseline = rawBaseline.coerceIn(
                labelSize * 0.85f, ch - labelSize * 0.25f,
            )
            canvas.drawText(label, labelX, baseline, labelPaint)
        }

        for (key in PRAYER_KEYS) {
            val entry = day[key] ?: continue
            val highlighted = state.highlightedKey == key
            val done = entry.ms <= now && !highlighted
            drawPoint(fraction(entry.ms), entry.label, done, highlighted, false)
        }
        if (state.sunriseMs > 0L) {
            drawPoint(
                fraction(state.sunriseMs), "الشروق",
                state.sunriseMs <= now, false, true,
            )
        }
        return bitmap
    }
}
