package local.peel.android

import android.app.Application
import android.content.Context
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import local.peel.android.data.Store
import local.peel.android.sync.SyncManager
import local.peel.android.widget.Widgets
import java.util.concurrent.TimeUnit

class PeelApp : Application() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var widgetRefresh: Job? = null

    override fun onCreate() {
        super.onCreate()
        SyncManager.init(this)
        local.peel.android.ui.Prefs.load(this)
        val store = Store.get(this)
        store.onLocalChange = { SyncManager.requestSync() }
        store.onAnyChange = {
            // Widgets follow the notes, but not on every keystroke.
            widgetRefresh?.cancel()
            widgetRefresh = scope.launch {
                delay(600)
                Widgets.refreshAll(this@PeelApp)
            }
        }

        ProcessLifecycleOwner.get().lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onStart(owner: LifecycleOwner) = SyncManager.startLive()
            override fun onStop(owner: LifecycleOwner) {
                SyncManager.stopLive()
                store.saveNow()
            }
        })
        SyncWorker.schedule(this)
        // Wide share banners saved as covers are swapped for the real poster.
        scope.launch { runCatching { local.peel.android.clip.CoverRepair.run(this@PeelApp) } }
        // After an update the widgets redraw with the new version.
        scope.launch { Widgets.refreshAll(this@PeelApp) }
    }
}

/** Every 15 minutes on Wi-Fi, so widgets stay fresh even when the app is closed. */
class SyncWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        if (SyncManager.pairedMac == null) return Result.success()
        SyncManager.syncNow()
        return Result.success()
    }

    companion object {
        /** Sync once soon (after a tick on a widget, when the app may not be running). */
        fun kick(context: Context) {
            val request = androidx.work.OneTimeWorkRequestBuilder<SyncWorker>()
                .setInitialDelay(2, TimeUnit.SECONDS)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork("peel-sync-now", androidx.work.ExistingWorkPolicy.REPLACE, request)
        }

        fun schedule(context: Context) {
            val request = PeriodicWorkRequestBuilder<SyncWorker>(15, TimeUnit.MINUTES)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.UNMETERED).build())
                .build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork("peel-sync", ExistingPeriodicWorkPolicy.KEEP, request)
        }
    }
}
