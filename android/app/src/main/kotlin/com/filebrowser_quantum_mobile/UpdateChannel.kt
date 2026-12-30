package com.filebrowser_quantum_mobile

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.CancellationException
import java.util.concurrent.Executors

private const val LATEST = "https://api.github.com/repos/adacch1/ametsuyu-files/releases/latest"
private const val APK = "Ametsuyu-Files-arm64.apk"
private const val UPDATING = "updating"

private fun Context.updates() = getSharedPreferences("updates", Context.MODE_PRIVATE)
private fun Context.updateFile() = File(cacheDir, "update/$APK")
private val Context.version: String
    get() = packageManager.getPackageInfo(packageName, 0).versionName.orEmpty()

/** Lets the Dart class `Updates` use the functions in Release.kt. */
class UpdateChannel private constructor(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "net.ametsuyu.files/updates")
    private val main = Handler(Looper.getMainLooper())

    /** One step after the other, because a canceled download can still write into the file. */
    private val worker = Executors.newSingleThreadExecutor()
    private val installer = Installer(context)

    /** The download that may go on. */
    @Volatile
    private var download: Any? = null

    /** The release in the file, after all checks. */
    private var checked: Release? = null

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "app" -> context.packageManager.getPackageInfo(context.packageName, 0).run {
                val updated = firstInstallTime != lastUpdateTime
                result.success(mapOf("version" to versionName, "updated" to updated))
            }
            "offer" -> work(result) { offer(call.arguments()!!) }
            "metered" -> result.success(
                context.getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered
            )
            "browse" -> result.success(browse(call.arguments()!!))
            "ask" -> work(result) { askGitHub(LATEST) }
            "download" -> {
                val turn = Any().also { download = it }
                work(result) { download(release(call.arguments()!!, APK), turn) }
            }
            "install" -> work(result, answers = false) { install(result) }
            "cancel" -> {
                download = null
                work(result) { installer.cancel() }
            }
            else -> result.notImplemented()
        }
    }

    /** Runs [step] in the background. If the step [answers], its end is the answer to Dart. */
    private fun work(
        result: MethodChannel.Result, answers: Boolean = true, step: () -> Any?,
    ) = worker.execute {
        try {
            val value = step()
            if (answers) main.post { result.success(value.takeIf { it != Unit }) }
        } catch (e: Exception) {
            // The file with the functions adds a cause from the network if GitHub got no question.
            val code = if (e.cause is IOException) "offline" else "update"
            main.post { result.error(code, e.message, null) }
        }
    }

    /** What the page shows about the release in the [answer] of GitHub, or null if it isn't newer than this app. */
    private fun offer(answer: String): Map<String, Any>? {
        val release = release(answer, APK)
        if (!isNewer(release.version, context.version)) return null
        return mapOf("version" to release.version, "news" to release.news, "size" to release.size)
    }

    /** Asks the person again if Android still waits for an answer. */
    fun ask() = installer.ask()

    private fun download(release: Release, turn: Any) {
        checked = null
        if (!isNewer(release.version, context.version)) throw IOException("GitHub doesn't offer this update anymore.")
        val file = context.updateFile()
        val app = context.identity()
            ?: throw IOException("Android doesn't tell the signing key of this app.")
        fun refusal() = release.refusal(file, context.identity(file), app)
        try {
            // The download is there already if the person canceled the installation.
            if (refusal() != null) {
                var shown = -1
                release.download(file) { part ->
                    if (download !== turn) throw CancellationException()
                    val percent = (part * 100).toInt()
                    if (percent != shown) main.post { channel.invokeMethod("progress", part.toDouble()) }
                    shown = percent
                }
            }
            refusal()?.let { throw IOException(it) }
        } catch (e: Exception) {
            file.delete()
            throw e
        }
        checked = release
    }

    /** Ends the app if everything goes well, so [result] only gets a failure, or null after a cancel. */
    private fun install(result: MethodChannel.Result) {
        val release = checked ?: throw IOException("There is no update.")
        context.updates().edit().putString(UPDATING, release.version).commit()
        fun check() {
            if (download == null) throw CancellationException()
        }
        installer.install(context.updateFile(), ::check) { reason ->
            if (reason == null) result.success(null) else result.error("update", reason, null)
        }
    }

    private fun browse(page: String): Boolean = try {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(page))
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    companion object {
        fun register(messenger: BinaryMessenger, context: Context): UpdateChannel {
            val updates = UpdateChannel(context.applicationContext, messenger)
            updates.channel.setMethodCallHandler(updates::onCall)
            return updates
        }
    }
}

/**
 * Leads back to the app after an update, because the first one ends in the settings of Android.
 * Later, Android opens the app again by itself, and [close] removes the notification.
 */
class UpdatedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        context.updateFile().delete()
        val version = context.updates().getString(UPDATING, null)
        context.updates().edit().remove(UPDATING).apply()
        if (version != context.version || MainActivity.open) return
        val notifications = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    context.getString(R.string.update_notification_channel),
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
        }
        val app = Intent.makeMainActivity(ComponentName(context, MainActivity::class.java))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        notifications.notify(
            ID,
            NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_update_notification)
                .setContentTitle(context.getString(R.string.update_notification_title, version))
                .setContentText(context.getString(R.string.update_notification_text))
                .setContentIntent(
                    PendingIntent.getActivity(context, ID, app, PendingIntent.FLAG_IMMUTABLE)
                )
                .setAutoCancel(true)
                .build(),
        )
    }

    companion object {
        private const val CHANNEL = "updates"
        private const val ID = 0x55504454

        fun close(context: Context) =
            context.getSystemService(NotificationManager::class.java).cancel(ID)
    }
}
