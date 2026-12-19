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
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale

/** The native home-screen widgets. Dart writes the schedule; this reads it. */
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

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        val id = KhatwaWidgetUpdater.familyAndSize(javaClass) ?: return
        KhatwaWidgetUpdater.render(
            context,
            appWidgetManager,
            appWidgetId,
            id.first,
            id.second,
        )
        KhatwaWidgetUpdater.scheduleNext(context)
    }
}

class KhatwaWidgetCircularSmall : KhatwaWidgetProvider()
class KhatwaWidgetCircularMedium : KhatwaWidgetProvider()
class KhatwaWidgetCircularLarge : KhatwaWidgetProvider()
class KhatwaWidgetMinimalSmall : KhatwaWidgetProvider()
class KhatwaWidgetMinimalMedium : KhatwaWidgetProvider()
class KhatwaWidgetMinimalLarge : KhatwaWidgetProvider()
class KhatwaWidgetGridImageSmall : KhatwaWidgetProvider()
class KhatwaWidgetGridImageMedium : KhatwaWidgetProvider()
class KhatwaWidgetGridImageLarge : KhatwaWidgetProvider()
class KhatwaWidgetGridSmall : KhatwaWidgetProvider()
class KhatwaWidgetGridMedium : KhatwaWidgetProvider()
class KhatwaWidgetGridLarge : KhatwaWidgetProvider()
class KhatwaWidgetListSmall : KhatwaWidgetProvider()
class KhatwaWidgetListMedium : KhatwaWidgetProvider()
class KhatwaWidgetListLarge : KhatwaWidgetProvider()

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

    private val providers: Map<String, Map<String, Class<*>>> = mapOf(
        "circular" to mapOf(
            "small" to KhatwaWidgetCircularSmall::class.java,
            "medium" to KhatwaWidgetCircularMedium::class.java,
            "large" to KhatwaWidgetCircularLarge::class.java,
        ),
        "minimal" to mapOf(
            "small" to KhatwaWidgetMinimalSmall::class.java,
            "medium" to KhatwaWidgetMinimalMedium::class.java,
            "large" to KhatwaWidgetMinimalLarge::class.java,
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
        "list" to mapOf(
            "small" to KhatwaWidgetListSmall::class.java,
            "medium" to KhatwaWidgetListMedium::class.java,
            "large" to KhatwaWidgetListLarge::class.java,
        ),
    )

    data class PrayerEntry(
        val key: String,
        val label: String,
        val ms: Long,
        val iqamaMinutes: Int,
        val dayIndex: Int,
        val timeLabel: String,
        val timeShort: String,
    )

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

    private fun readWidgetConfig(context: Context, widgetId: Int): JSONObject? {
        val raw = configPrefs(context).getString(widgetConfigKey(widgetId), null)
            ?: return null
        return try {
            JSONObject(raw)
        } catch (_: Exception) {
            null
        }
    }

    private fun resolveConfig(
        context: Context,
        widgetId: Int,
        family: String,
        size: String,
        snapshot: JSONObject?,
    ): JSONObject {
        var config = readWidgetConfig(context, widgetId)
        if (config == null) {
            // A freshly pinned widget consumes the gallery's pending config
            // once and stores it against its own id, so other placed widgets
            // with the same family/size are untouched.
            val key = pendingConfigKey(family, size)
            val raw = configPrefs(context).getString(key, null)
            if (!raw.isNullOrEmpty()) {
                try {
                    config = JSONObject(raw)
                    configPrefs(context).edit()
                        .putString(widgetConfigKey(widgetId), raw)
                        .remove(key)
                        .apply()
                } catch (_: Exception) {}
            }
        }
        return config ?: snapshot?.optJSONObject("config") ?: JSONObject()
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
                    val stored = configPrefs(context)
                        .getString(widgetConfigKey(id), null)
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

    fun scheduleNext(context: Context) {
        try {
            val snapshot = readSnapshot(context) ?: return scheduleAt(
                context,
                System.currentTimeMillis() + 15 * 60_000L,
                ALARM_REQUEST,
            )
            val now = System.currentTimeMillis()
            val entries = parseEntries(snapshot)
            var next = Long.MAX_VALUE
            for (entry in entries) {
                if (entry.ms > now + 500L && entry.ms < next) next = entry.ms
                if (entry.iqamaMinutes > 0) {
                    val iqama = entry.ms + entry.iqamaMinutes * 60_000L
                    if (iqama > now + 500L && iqama < next) next = iqama
                }
            }
            if (next == Long.MAX_VALUE) next = now + 15 * 60_000L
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
                val short = item.optString("timeShort", "").ifEmpty {
                    formatTimeShort(ms)
                }
                out.add(
                    PrayerEntry(
                        key = key,
                        label = labels.optString(key, PRAYER_LABELS[key] ?: key),
                        ms = ms,
                        iqamaMinutes = item.optInt("iqamaMinutes", 0),
                        dayIndex = d,
                        timeLabel = item.optString("time", short),
                        timeShort = short,
                    ),
                )
            }
        }
        out.sortBy { it.ms }
        return out
    }

    private fun formatTimeShort(ms: Long): String {
        val cal = Calendar.getInstance()
        cal.timeInMillis = ms
        val h24 = cal.get(Calendar.HOUR_OF_DAY)
        var h = h24 % 12
        if (h == 0) h = 12
        return String.format(
            Locale.US,
            "%02d:%02d",
            h,
            cal.get(Calendar.MINUTE),
        )
    }

    private fun layoutSize(
        manager: AppWidgetManager,
        widgetId: Int,
        family: String,
        fallback: String,
    ): String {
        val options = try {
            manager.getAppWidgetOptions(widgetId)
        } catch (_: Exception) {
            null
        } ?: return fallback
        val w = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
        val h = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        if (w <= 0 || h <= 0) return fallback
        if (family == "circular") {
            val side = minOf(w, h)
            return when {
                side < 120 -> "small"
                side < 165 -> "medium"
                else -> "large"
            }
        }
        return when {
            w < 180 || h < 132 -> "small"
            w < 250 || h < 165 -> "medium"
            else -> "large"
        }
    }

    private fun applyPanel(
        views: RemoteViews,
        family: String,
        bgColor: Int,
        opacity: Float,
    ) {
        if (family == "circular") return
        if (opacity <= 0.001f) {
            views.setViewVisibility(R.id.widget_panel, View.GONE)
            return
        }
        views.setViewVisibility(R.id.widget_panel, View.VISIBLE)
        views.setInt(R.id.widget_panel, "setColorFilter", bgColor)
        views.setInt(R.id.widget_panel, "setImageAlpha", (opacity * 255f).toInt())
    }

    fun render(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        family: String,
        size: String,
    ) {
        val resourceFamily = if (family == "gridImage") "grid_image" else family
        val bucket = layoutSize(manager, widgetId, family, size)
        val layoutId = context.resources.getIdentifier(
            "widget_${resourceFamily}_$bucket",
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
        val openPending = PendingIntent.getActivity(
            context,
            widgetId,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        views.setOnClickPendingIntent(R.id.widget_root, openPending)

        val config = resolveConfig(context, widgetId, family, size, snapshot)
        val ringColor = config.optInt("ringColor", 0xFFFFFFFF.toInt())
        val countdownColor = config.optInt("countdownColor", ringColor)
        val nameColor = config.optInt("nameColor", ringColor)
        val timeColor = config.optInt("timeColor", ringColor)
        val titleColor = config.optInt("titleColor", 0xFFE8EFEC.toInt())
        val bgColor = config.optInt("backgroundColor", 0xFF13211D.toInt())
        val opacity = config.optDouble("opacity", 0.9)
            .coerceIn(0.0, 1.0)
            .toFloat()

        applyPanel(views, family, bgColor, opacity)

        val entries = try {
            snapshot?.let { parseEntries(it) } ?: emptyList()
        } catch (_: Exception) {
            emptyList()
        }
        if (entries.isEmpty()) {
            renderEmpty(
                context,
                views,
                family,
                ringColor,
                countdownColor,
                nameColor,
                timeColor,
                titleColor,
            )
            manager.updateAppWidget(widgetId, views)
            return
        }

        val now = System.currentTimeMillis()
        val active = entries.lastOrNull { it.ms <= now }
        val next = entries.firstOrNull { it.ms > now }
        val iqamaPhase = active != null && active.iqamaMinutes > 0 &&
            now < active.ms + active.iqamaMinutes * 60_000L
        val target = if (iqamaPhase) {
            active!!.ms + active.iqamaMinutes * 60_000L
        } else {
            next?.ms ?: (active?.ms ?: now)
        }
        val displayName = if (iqamaPhase) {
            active!!.label
        } else {
            next?.label ?: active?.label ?: "—"
        }
        val displayTime = if (iqamaPhase) {
            active!!.timeShort
        } else {
            (next ?: active)?.timeShort ?: formatTimeShort(target)
        }
        val startMs = if (iqamaPhase) {
            active!!.ms
        } else if (active != null) {
            active.ms
        } else {
            snapshot?.optLong("previousIshaMs", 0L)?.takeIf { it > 0L }
                ?: (target - 6 * 60 * 60_000L)
        }
        val total = (target - startMs).coerceAtLeast(1L)
        val progress = ((now - startMs).toFloat() / total.toFloat())
            .coerceIn(0f, 1f)
        val base = SystemClock.elapsedRealtime() +
            (target - now).coerceAtLeast(0L)
        val location = snapshot?.optString("location", "") ?: ""
        val hero = snapshot?.optString("hero", "day") ?: "day"

        if (family == "circular") {
            views.setImageViewBitmap(R.id.widget_ring, ringBitmap(ringColor, progress))
            views.setTextViewText(R.id.widget_next_name, displayName)
            views.setTextViewText(R.id.widget_next_time, displayTime)
            views.setTextColor(R.id.widget_next_name, nameColor)
            views.setTextColor(R.id.widget_next_time, timeColor)
            views.setTextColor(R.id.widget_countdown, countdownColor)
            views.setChronometer(R.id.widget_countdown, base, null, true)
            views.setChronometerCountDown(R.id.widget_countdown, true)
            views.setViewVisibility(R.id.widget_countdown, View.VISIBLE)
        } else if (family == "minimal") {
            views.setTextViewText(R.id.widget_location, location)
            views.setTextColor(R.id.widget_location, titleColor)
            views.setTextColor(R.id.widget_next_label, ringColor)
            views.setTextViewText(R.id.widget_next_name, displayName)
            views.setTextColor(R.id.widget_next_name, nameColor)
            views.setTextViewText(R.id.widget_next_time, displayTime)
            views.setTextColor(R.id.widget_next_time, timeColor)
            views.setTextColor(R.id.widget_countdown, countdownColor)
            views.setChronometer(R.id.widget_countdown, base, null, true)
            views.setChronometerCountDown(R.id.widget_countdown, true)
            views.setViewVisibility(R.id.widget_countdown, View.VISIBLE)
            views.setImageViewBitmap(R.id.widget_progress, barBitmap(ringColor, progress))
        } else {
            if (family == "gridImage") {
                views.setViewVisibility(R.id.widget_bg_image, View.VISIBLE)
                val imageId = context.resources.getIdentifier(
                    "hero_$hero",
                    "drawable",
                    context.packageName,
                )
                views.setImageViewResource(
                    R.id.widget_bg_image,
                    if (imageId != 0) imageId else R.drawable.hero_day,
                )
            }
            views.setTextViewText(R.id.widget_location, location)
            views.setTextColor(R.id.widget_location, titleColor)
            views.setTextColor(R.id.widget_countdown, countdownColor)
            views.setChronometer(R.id.widget_countdown, base, null, true)
            views.setChronometerCountDown(R.id.widget_countdown, true)
            views.setViewVisibility(R.id.widget_countdown, View.VISIBLE)
            val shownDay = active?.dayIndex ?: next?.dayIndex ?: 0
            val highlightedKey = when {
                iqamaPhase -> active?.key
                next != null && next.dayIndex == shownDay -> next.key
                else -> null
            }
            val byKey = entries.filter { it.dayIndex == shownDay }
                .associateBy { it.key }
            for (key in PRAYER_KEYS) {
                val entry = byKey[key]
                val nameId = context.resources.getIdentifier(
                    "widget_name_$key",
                    "id",
                    context.packageName,
                )
                val timeId = context.resources.getIdentifier(
                    "widget_time_$key",
                    "id",
                    context.packageName,
                )
                if (nameId != 0) {
                    val highlighted = highlightedKey == key
                    views.setTextViewText(
                        nameId,
                        entry?.label ?: PRAYER_LABELS[key] ?: key,
                    )
                    views.setTextColor(
                        nameId,
                        if (highlighted) ringColor else nameColor,
                    )
                }
                if (timeId != 0) {
                    val highlighted = highlightedKey == key
                    views.setTextViewText(
                        timeId,
                        entry?.timeShort ?: "--:--",
                    )
                    views.setTextColor(
                        timeId,
                        if (highlighted) ringColor else timeColor,
                    )
                }
            }
        }
        manager.updateAppWidget(widgetId, views)
    }

    private fun renderEmpty(
        context: Context,
        views: RemoteViews,
        family: String,
        ringColor: Int,
        countdownColor: Int,
        nameColor: Int,
        timeColor: Int,
        titleColor: Int,
    ) {
        if (family == "circular") {
            views.setImageViewBitmap(R.id.widget_ring, ringBitmap(ringColor, 0f))
            views.setTextViewText(R.id.widget_next_name, "خطوة")
            views.setTextViewText(R.id.widget_next_time, "--:--")
            views.setTextColor(R.id.widget_next_name, nameColor)
            views.setTextColor(R.id.widget_next_time, timeColor)
            views.setViewVisibility(R.id.widget_countdown, View.GONE)
            return
        }
        if (family == "minimal") {
            views.setTextViewText(R.id.widget_location, "خطوة")
            views.setTextColor(R.id.widget_location, titleColor)
            views.setTextColor(R.id.widget_next_label, ringColor)
            views.setTextViewText(R.id.widget_next_name, "—")
            views.setTextViewText(R.id.widget_next_time, "--:--")
            views.setTextColor(R.id.widget_next_name, nameColor)
            views.setTextColor(R.id.widget_next_time, timeColor)
            views.setViewVisibility(R.id.widget_countdown, View.GONE)
            views.setImageViewBitmap(R.id.widget_progress, barBitmap(ringColor, 0f))
            return
        }
        views.setTextViewText(R.id.widget_location, "خطوة")
        views.setTextColor(R.id.widget_location, titleColor)
        views.setViewVisibility(R.id.widget_countdown, View.GONE)
        views.setTextColor(R.id.widget_countdown, countdownColor)
        for (key in PRAYER_KEYS) {
            val nameId = context.resources.getIdentifier(
                "widget_name_$key",
                "id",
                context.packageName,
            )
            val timeId = context.resources.getIdentifier(
                "widget_time_$key",
                "id",
                context.packageName,
            )
            if (nameId != 0) {
                views.setTextViewText(nameId, PRAYER_LABELS[key] ?: key)
                views.setTextColor(nameId, nameColor)
            }
            if (timeId != 0) {
                views.setTextViewText(timeId, "--:--")
                views.setTextColor(timeId, timeColor)
            }
        }
    }

    private fun ringBitmap(ringColor: Int, progress: Float): Bitmap {
        val size = 512
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val centre = size / 2f
        val radius = 218f
        val stroke = 16f
        val track = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
            color = Color.argb(
                55,
                Color.red(ringColor),
                Color.green(ringColor),
                Color.blue(ringColor),
            )
        }
        val arc = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
            color = ringColor
        }
        canvas.drawCircle(centre, centre, radius, track)
        if (progress > 0.002f) {
            val rect = RectF(
                centre - radius,
                centre - radius,
                centre + radius,
                centre + radius,
            )
            canvas.drawArc(rect, -90f, 360f * progress.coerceIn(0f, 1f), false, arc)
        }
        return bitmap
    }

    private fun barBitmap(color: Int, progress: Float): Bitmap {
        val width = 512
        val height = 20
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val radius = height / 2f
        val track = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = Color.argb(
                55,
                Color.red(color),
                Color.green(color),
                Color.blue(color),
            )
        }
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
        canvas.drawRoundRect(
            RectF(0f, 0f, width.toFloat(), height.toFloat()),
            radius,
            radius,
            track,
        )
        val w = width.toFloat() * progress.coerceIn(0f, 1f)
        if (w > 0f) {
            canvas.drawRoundRect(
                RectF(0f, 0f, w.coerceAtLeast(height.toFloat()), height.toFloat()),
                radius,
                radius,
                fill,
            )
        }
        return bitmap
    }
}
