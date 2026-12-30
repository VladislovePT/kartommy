package pt.kartommy.kartommy

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import kotlin.concurrent.thread

/**
 * Copies a file of sessions to or from a place that the user chooses, which can
 * also be Google Drive. Answers true when it is done and false when the user
 * changed their mind.
 */
class SessionFiles(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private var waiting: MethodChannel.Result? = null
    private var file: File? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        if (path == null || call.method !in setOf("save", "open")) {
            return result.notImplemented()
        }
        // The user came back without an answer, for example through the home screen.
        waiting?.success(false)
        waiting = result
        file = File(path)
        val saving = call.method == "save"
        val question =
            Intent(if (saving) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                // Some apps save a zip as another type, so any file can be chosen.
                .setType(if (saving) "application/zip" else "*/*")
        if (saving) question.putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(question, if (saving) SAVE else OPEN)
        } catch (e: Exception) {
            waiting = null
            result.error("failed", e.toString(), null)
        }
    }

    /** Whether the answer was to a question of this class. */
    fun onAnswer(request: Int, code: Int, data: Intent?): Boolean {
        if (request != SAVE && request != OPEN) return false
        // Null when Android closed the app in the meantime.
        val result = waiting ?: return true
        waiting = null
        val place = data?.data
        val file = file
        if (code != Activity.RESULT_OK || place == null || file == null) {
            result.success(false)
            return true
        }
        thread {
            val problem = try {
                if (request == SAVE) write(file, place) else read(place, file)
                null
            } catch (e: Exception) {
                if (request == SAVE) discard(place)
                e.toString()
            }
            activity.runOnUiThread {
                if (problem == null) result.success(true) else result.error("failed", problem, null)
            }
        }
        return true
    }

    private fun write(file: File, place: Uri) {
        val out = activity.contentResolver.openOutputStream(place, "wt")
            ?: throw IOException("Nothing to write to")
        out.use { to -> file.inputStream().use { it.copyTo(to) } }
    }

    private fun read(place: Uri, file: File) {
        val from = activity.contentResolver.openInputStream(place)
            ?: throw IOException("Nothing to read")
        from.use { input -> file.outputStream().use { input.copyTo(it) } }
    }

    /** Half a file would look like a good one. */
    private fun discard(place: Uri) {
        try {
            DocumentsContract.deleteDocument(activity.contentResolver, place)
        } catch (_: Exception) {
            // Not every place allows it.
        }
    }

    private companion object {
        const val SAVE = 4801
        const val OPEN = 4802
    }
}
