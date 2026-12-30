package pt.kartommy.kartommy

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var installer: UpdateInstaller? = null
    private var files: SessionFiles? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val updates = UpdateInstaller(this)
        installer = updates
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kartommy/update")
            .setMethodCallHandler { call, result ->
                val path = call.arguments as? String
                if (call.method == "install" && path != null) {
                    updates.install(path, result)
                } else {
                    result.notImplemented()
                }
            }
        files = SessionFiles(this).also {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kartommy/files")
                .setMethodCallHandler(it)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (files?.onAnswer(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        installer?.close()
        installer = null
        files = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
