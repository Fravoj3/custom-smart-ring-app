package com.example.r11m_health

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit

object R11mBackgroundScheduler {
    private const val JOB_ID = 48231
    @Volatile
    var isAppInForeground: Boolean = false

    fun configure(context: Context, enabled: Boolean, intervalMinutes: Int) {
        val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
        if (!enabled) {
            scheduler.cancel(JOB_ID)
            return
        }
        val mins = intervalMinutes.coerceAtLeast(15).toLong()
        val info = JobInfo.Builder(
            JOB_ID,
            ComponentName(context, R11mSyncJobService::class.java)
        )
            .setPeriodic(TimeUnit.MINUTES.toMillis(mins))
            .setPersisted(true)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .build()
        scheduler.schedule(info)
    }
}

class R11mSyncJobService : JobService() {
    private var engine: FlutterEngine? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var timeoutRunnable: Runnable? = null

    override fun onStartJob(params: JobParameters?): Boolean {
        if (R11mBackgroundScheduler.isAppInForeground) {
            return false
        }
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)

        val bgEngine = FlutterEngine(applicationContext)
        engine = bgEngine

        val finishJob: () -> Unit = {
            timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
            timeoutRunnable = null
            engine?.destroy()
            engine = null
            jobFinished(params, false)
        }

        MethodChannel(
            bgEngine.dartExecutor.binaryMessenger,
            "com.example.r11m_health/background"
        ).setMethodCallHandler { call, result ->
            if (call.method == "backgroundSyncDone") {
                result.success(true)
                mainHandler.post { finishJob() }
            } else {
                result.notImplemented()
            }
        }

        val timeout = Runnable { finishJob() }
        timeoutRunnable = timeout
        mainHandler.postDelayed(timeout, 45_000L)

        val entrypoint = DartExecutor.DartEntrypoint(
            loader.findAppBundlePath(),
            "backgroundSyncMain"
        )
        bgEngine.dartExecutor.executeDartEntrypoint(entrypoint)
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean {
        timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        timeoutRunnable = null
        engine?.destroy()
        engine = null
        return true
    }
}
