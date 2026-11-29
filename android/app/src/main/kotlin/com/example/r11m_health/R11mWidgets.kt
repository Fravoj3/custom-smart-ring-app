package com.example.r11m_health

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Bundle
import android.text.TextPaint
import android.text.TextUtils
import android.widget.RemoteViews
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

object R11mWidgetStore {
    private const val PREFS_NAME = "r11m_widgets"

    fun saveAndRefreshAll(context: Context, data: Map<String, Any?>) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val editor = prefs.edit()
        for ((k, v) in data) {
            when (v) {
                is Number -> editor.putFloat(k, v.toFloat())
                is String -> editor.putString(k, v)
                null -> editor.remove(k)
            }
        }
        editor.apply()
        refreshAll(context)
    }

    fun refreshAll(context: Context) {
        val mgr = AppWidgetManager.getInstance(context)
        updateProviders(context, mgr, RecoveryRingsWidgetProvider::class.java) { ctx, m, id ->
            RecoveryRingsWidgetProvider.updateOne(ctx, m, id)
        }
        updateProviders(context, mgr, HeartWidgetProvider::class.java) { ctx, m, id ->
            HeartWidgetProvider.updateOne(ctx, m, id)
        }
        updateProviders(context, mgr, ActivityWidgetProvider::class.java) { ctx, m, id ->
            ActivityWidgetProvider.updateOne(ctx, m, id)
        }
        updateProviders(context, mgr, SleepWidgetProvider::class.java) { ctx, m, id ->
            SleepWidgetProvider.updateOne(ctx, m, id)
        }
    }

    private fun updateProviders(
        context: Context,
        mgr: AppWidgetManager,
        cls: Class<*>,
        fn: (Context, AppWidgetManager, Int) -> Unit
    ) {
        val ids = mgr.getAppWidgetIds(ComponentName(context, cls))
        for (id in ids) {
            fn(context, mgr, id)
        }
    }

    fun launchAppIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun prefs(context: Context) =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
}

internal object NothingWidgetRenderer {
    private const val RED = "#D71921"
    private const val WHITE = "#FFFFFF"
    private const val SECONDARY = "#8A8A8A"
    private const val DIM_DOT = "#222222"

    private var cachedNdot: Typeface? = null
    private var cachedMono: Typeface? = null
    private var cachedGrotesk: Typeface? = null

    private fun fonts(context: Context): Triple<Typeface, Typeface, Typeface> {
        val ndot = cachedNdot ?: Typeface.createFromAsset(context.assets, "fonts/Ndot55-Regular.otf")
            .also { cachedNdot = it }
        val mono = cachedMono ?: Typeface.createFromAsset(context.assets, "fonts/SpaceMono-Regular.otf")
            .also { cachedMono = it }
        val grotesk = cachedGrotesk ?: Typeface.createFromAsset(context.assets, "fonts/SpaceGrotesk-Regular.otf")
            .also { cachedGrotesk = it }
        return Triple(ndot, mono, grotesk)
    }

    private fun paint(
        tf: Typeface,
        sizePx: Float,
        colorHex: String,
        letterSpacing: Float = 0f,
        thickDots: Boolean = false
    ): TextPaint =
        TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = tf
            textSize = sizePx
            color = Color.parseColor(colorHex)
            this.letterSpacing = if (thickDots && letterSpacing == 0f) 0.03f else letterSpacing
            style = Paint.Style.FILL
        }

    private fun ellipsize(text: String, p: TextPaint, maxWidth: Float): String =
        TextUtils.ellipsize(text, p, maxWidth, TextUtils.TruncateAt.END).toString()

    /**
     * Computes responsive bitmap dimensions (in px) from the widget's live
     * AppWidgetOptions (in dp) so resizing on the home screen scales cleanly.
     */
    private fun targetBitmapSize(
        context: Context,
        mgr: AppWidgetManager,
        widgetId: Int,
        defaultDpW: Int,
        defaultDpH: Int
    ): Pair<Int, Int> {
        val opts = mgr.getAppWidgetOptions(widgetId)
        val minW = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        val maxH = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
        val dpW = max(110, if (minW > 0) minW - 20 else defaultDpW)
        val dpH = max(100, if (maxH > 0) maxH - 20 else defaultDpH)
        val pxScale = (context.resources.displayMetrics.density * 1.5f).coerceIn(3.0f, 4.5f)
        val w = (dpW * pxScale).roundToInt().coerceIn(420, 1800)
        val h = (dpH * pxScale).roundToInt().coerceIn(360, 1400)
        return w to h
    }

    fun renderRings(
        context: Context,
        mgr: AppWidgetManager,
        widgetId: Int,
        move: Float,
        steps: Float,
        sleep: Float,
        moveText: String,
        stepsText: String,
        sleepText: String
    ): Bitmap {
        val (w, h) = targetBitmapSize(context, mgr, widgetId, 300, 150)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val (ndot, mono, _) = fonts(context)

        val ringSize = min(h * 0.90f, w * 0.42f)
        val cx = ringSize * 0.50f + 4f
        val cy = h / 2f
        val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        val dimColor = Color.parseColor(DIM_DOT)

        val specs = listOf(
            Triple(ringSize * 0.42f, Color.parseColor(RED), move.coerceIn(0f, 1f) to 28),
            Triple(ringSize * 0.30f, Color.parseColor(WHITE), steps.coerceIn(0f, 1f) to 22),
            Triple(ringSize * 0.18f, Color.parseColor(SECONDARY), sleep.coerceIn(0f, 1f) to 16)
        )
        for ((idx, spec) in specs.withIndex()) {
            val (r, activeCol, progCount) = spec
            val (prog, count) = progCount
            val dotR = ringSize * (if (idx == 0) 0.040f else 0.034f)
            val filled = (prog * count).roundToInt()
            for (d in 0 until count) {
                val angle = -PI / 2.0 + (2.0 * PI * d / count)
                val x = cx + (r * cos(angle)).toFloat()
                val y = cy + (r * sin(angle)).toFloat()
                dotPaint.color = if (d < filled) activeCol else dimColor
                canvas.drawCircle(x, y, dotR, dotPaint)
            }
        }

        val tx = cx + ringSize * 0.55f
        val maxW = max(120f, w - tx - 6f)

        val labelPaint = paint(mono, h * 0.072f, SECONDARY, 0.12f)
        val valSize = min(h * 0.135f, maxW * 0.13f)
        val movePaint = paint(ndot, valSize, RED, thickDots = true)
        val stepsPaint = paint(ndot, valSize, WHITE, thickDots = true)
        val sleepPaint = paint(ndot, valSize, SECONDARY, thickDots = true)

        val topY = h * 0.19f
        val stepY = h * 0.23f
        canvas.drawText(ellipsize("RECOVERY RINGS", labelPaint, maxW), tx, topY, labelPaint)
        canvas.drawText(ellipsize("MOVE  $moveText", movePaint, maxW), tx, topY + stepY, movePaint)
        canvas.drawText(ellipsize("STEPS $stepsText", stepsPaint, maxW), tx, topY + stepY * 2f, stepsPaint)
        canvas.drawText(ellipsize("SLEEP $sleepText", sleepPaint, maxW), tx, topY + stepY * 3f, sleepPaint)
        return bmp
    }

    fun renderStatCard(
        context: Context,
        mgr: AppWidgetManager,
        widgetId: Int,
        title: String,
        titleDotColor: String,
        badge: String,
        badgeColor: String,
        hero: String,
        subtitle: String,
        subtitleColor: String,
        footer: String
    ): Bitmap {
        val (w, h) = targetBitmapSize(context, mgr, widgetId, 160, 160)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val (ndot, mono, grotesk) = fonts(context)
        val maxW = max(120f, w - 12f)

        val headerSize = min(h * 0.072f, w * 0.064f)
        val dotR = headerSize * 0.34f
        val headerY = h * 0.13f
        val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor(titleDotColor)
            style = Paint.Style.FILL
        }
        canvas.drawCircle(dotR + 4f, headerY - headerSize * 0.32f, dotR, dotPaint)

        val titlePaint = paint(mono, headerSize, WHITE, 0.12f)
        canvas.drawText(title, dotR * 2f + 12f, headerY, titlePaint)

        val badgePaint = paint(mono, headerSize * 0.88f, badgeColor, 0.08f).apply {
            textAlign = Paint.Align.RIGHT
        }
        canvas.drawText(ellipsize(badge.uppercase(), badgePaint, w * 0.45f), w - 4f, headerY, badgePaint)

        // Crisp Ndot55 hero value scaled cleanly inside the card
        var heroSize = h * 0.27f
        var heroPaint = paint(ndot, heroSize, WHITE, thickDots = true)
        val measured = heroPaint.measureText(hero)
        if (measured > maxW && measured > 0f) {
            heroSize *= (maxW / measured)
            heroPaint = paint(ndot, heroSize, WHITE, thickDots = true)
        }
        canvas.drawText(hero, 4f, h * 0.54f, heroPaint)

        val subPaint = paint(grotesk, min(h * 0.088f, w * 0.075f), subtitleColor)
        canvas.drawText(ellipsize(subtitle, subPaint, maxW), 4f, h * 0.75f, subPaint)

        val footPaint = paint(mono, min(h * 0.070f, w * 0.058f), SECONDARY, 0.06f)
        canvas.drawText(ellipsize(footer.uppercase(), footPaint, maxW), 4f, h * 0.92f, footPaint)

        return bmp
    }
}

class RecoveryRingsWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) updateOne(context, mgr, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        mgr: AppWidgetManager,
        widgetId: Int,
        newOptions: Bundle
    ) {
        updateOne(context, mgr, widgetId)
    }

    companion object {
        fun updateOne(context: Context, mgr: AppWidgetManager, widgetId: Int) {
            val p = R11mWidgetStore.prefs(context)
            val views = RemoteViews(context.packageName, R.layout.widget_recovery_rings)
            views.setOnClickPendingIntent(R.id.widget_root, R11mWidgetStore.launchAppIntent(context))

            val bmp = NothingWidgetRenderer.renderRings(
                context = context,
                mgr = mgr,
                widgetId = widgetId,
                move = p.getFloat("moveProgress", 0f).coerceIn(0f, 1f),
                steps = p.getFloat("stepsProgress", 0f).coerceIn(0f, 1f),
                sleep = p.getFloat("sleepProgress", 0f).coerceIn(0f, 1f),
                moveText = p.getString("moveText", "-- kcal") ?: "-- kcal",
                stepsText = p.getString("stepsText", "--") ?: "--",
                sleepText = p.getString("sleepShortText", "--h") ?: "--h"
            )
            views.setImageViewBitmap(R.id.widget_canvas, bmp)
            mgr.updateAppWidget(widgetId, views)
        }
    }
}

class HeartWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) updateOne(context, mgr, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        mgr: AppWidgetManager,
        widgetId: Int,
        newOptions: Bundle
    ) {
        updateOne(context, mgr, widgetId)
    }

    companion object {
        fun updateOne(context: Context, mgr: AppWidgetManager, widgetId: Int) {
            val p = R11mWidgetStore.prefs(context)
            val views = RemoteViews(context.packageName, R.layout.widget_heart)
            views.setOnClickPendingIntent(R.id.widget_root, R11mWidgetStore.launchAppIntent(context))

            val bmp = NothingWidgetRenderer.renderStatCard(
                context = context,
                mgr = mgr,
                widgetId = widgetId,
                title = "HEART",
                titleDotColor = "#D71921",
                badge = p.getString("heartStress", "STRESS --") ?: "STRESS --",
                badgeColor = "#8A8A8A",
                hero = p.getString("heartHr", "-- bpm") ?: "-- bpm",
                subtitle = p.getString("heartVitals", "BP --/--  •  SpO2 --%") ?: "BP --/--  •  SpO2 --%",
                subtitleColor = "#8A8A8A",
                footer = p.getString("heartRhr", "Resting -- bpm") ?: "Resting -- bpm"
            )
            views.setImageViewBitmap(R.id.widget_canvas, bmp)
            mgr.updateAppWidget(widgetId, views)
        }
    }
}

class ActivityWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) updateOne(context, mgr, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        mgr: AppWidgetManager,
        widgetId: Int,
        newOptions: Bundle
    ) {
        updateOne(context, mgr, widgetId)
    }

    companion object {
        fun updateOne(context: Context, mgr: AppWidgetManager, widgetId: Int) {
            val p = R11mWidgetStore.prefs(context)
            val views = RemoteViews(context.packageName, R.layout.widget_activity)
            views.setOnClickPendingIntent(R.id.widget_root, R11mWidgetStore.launchAppIntent(context))

            val bmp = NothingWidgetRenderer.renderStatCard(
                context = context,
                mgr = mgr,
                widgetId = widgetId,
                title = "ACTIVITY",
                titleDotColor = "#FFFFFF",
                badge = p.getString("activityVibe", "TODAY") ?: "TODAY",
                badgeColor = "#8A8A8A",
                hero = p.getString("stepsText", "--") ?: "--",
                subtitle = p.getString("activitySpeed", "Avg -- km/h") ?: "Avg -- km/h",
                subtitleColor = "#D71921",
                footer = p.getString("activityDistCal", "-- km  •  -- kcal") ?: "-- km  •  -- kcal"
            )
            views.setImageViewBitmap(R.id.widget_canvas, bmp)
            mgr.updateAppWidget(widgetId, views)
        }
    }
}

class SleepWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) updateOne(context, mgr, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        mgr: AppWidgetManager,
        widgetId: Int,
        newOptions: Bundle
    ) {
        updateOne(context, mgr, widgetId)
    }

    companion object {
        fun updateOne(context: Context, mgr: AppWidgetManager, widgetId: Int) {
            val p = R11mWidgetStore.prefs(context)
            val views = RemoteViews(context.packageName, R.layout.widget_sleep)
            views.setOnClickPendingIntent(R.id.widget_root, R11mWidgetStore.launchAppIntent(context))

            val bmp = NothingWidgetRenderer.renderStatCard(
                context = context,
                mgr = mgr,
                widgetId = widgetId,
                title = "SLEEP",
                titleDotColor = "#8A8A8A",
                badge = p.getString("sleepScore", "SCORE --") ?: "SCORE --",
                badgeColor = "#D71921",
                hero = p.getString("sleepDuration", "--h --m") ?: "--h --m",
                subtitle = p.getString("sleepStages", "Deep --  •  REM --") ?: "Deep --  •  REM --",
                subtitleColor = "#8A8A8A",
                footer = p.getString("sleepEff", "Efficiency --%") ?: "Efficiency --%"
            )
            views.setImageViewBitmap(R.id.widget_canvas, bmp)
            mgr.updateAppWidget(widgetId, views)
        }
    }
}
