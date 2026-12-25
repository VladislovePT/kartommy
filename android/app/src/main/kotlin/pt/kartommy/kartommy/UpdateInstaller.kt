package pt.kartommy.kartommy

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/**
 * Hands a downloaded version of the app to Android, which asks the user before
 * it installs it. The codes of the errors are explained in updater.dart.
 */
class UpdateInstaller(private val activity: Activity) {
    private val action = "${activity.packageName}.UPDATE"
    private var waiting: MethodChannel.Result? = null
    private var session = -1

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = onStatus(intent)
    }

    init {
        val filter = IntentFilter(action)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            activity.registerReceiver(receiver, filter)
        }
    }

    fun close() {
        waiting = null
        activity.unregisterReceiver(receiver)
    }

    /** Answers only when it failed: Android closes the app to update it. */
    fun install(path: String, result: MethodChannel.Result) {
        fail("cancelled")
        waiting = result
        thread {
            val problem = try {
                val file = File(path)
                problemWith(file).also { if (it == null) commit(file) }
            } catch (e: Exception) {
                "failed"
            }
            if (problem != null) {
                activity.runOnUiThread { if (waiting === result) fail(problem) }
            }
        }
    }

    private fun fail(code: String) {
        val result = waiting
        waiting = null
        result?.error(code, null, null)
    }

    /** Android would refuse these as well, but only after asking the user. */
    @Suppress("DEPRECATION")
    private fun problemWith(file: File): String? {
        val packages = activity.packageManager
        val signatures = PackageManager.GET_SIGNATURES
        val mine = packages.getPackageInfo(activity.packageName, signatures)
        val update = packages.getPackageArchiveInfo(file.path, signatures) ?: return "wrong"
        if (update.packageName != mine.packageName || update.versionCode <= mine.versionCode) {
            return "wrong"
        }
        val theirs = signers(update)
        // Some phones do not tell. Then the installer has the last word.
        return if (theirs.isEmpty() || theirs == signers(mine)) null else "signature"
    }

    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo) =
        info.signatures?.map { it.toCharsString() }?.toSet() ?: emptySet()

    private fun commit(file: File) {
        val installer = activity.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(activity.packageName)
        params.setSize(file.length())
        val id = installer.createSession(params)
        session = id
        try {
            installer.openSession(id).use { open ->
                open.openWrite("update", 0, file.length()).use { out ->
                    file.inputStream().use { it.copyTo(out) }
                    open.fsync(out)
                }
                // Android adds the outcome, so the intent has to be mutable.
                val mutable =
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
                val answer = PendingIntent.getBroadcast(
                    activity,
                    id,
                    Intent(action).setPackage(activity.packageName),
                    PendingIntent.FLAG_UPDATE_CURRENT or mutable,
                )
                open.commit(answer.intentSender)
            }
        } catch (e: Exception) {
            installer.abandonSession(id)
            throw e
        }
    }

    private fun onStatus(intent: Intent) {
        // An earlier try that was given up on.
        if (intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1) != session) return
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                @Suppress("DEPRECATION")
                val question = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                if (question == null) fail("failed") else activity.startActivity(question)
            }
            PackageInstaller.STATUS_SUCCESS -> {
                waiting?.success(null)
                waiting = null
            }
            PackageInstaller.STATUS_FAILURE_ABORTED -> fail("cancelled")
            PackageInstaller.STATUS_FAILURE_BLOCKED -> fail("blocked")
            PackageInstaller.STATUS_FAILURE_CONFLICT -> fail("signature")
            PackageInstaller.STATUS_FAILURE_STORAGE -> fail("storage")
            else -> fail("failed")
        }
    }
}
