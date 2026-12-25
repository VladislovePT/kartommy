package pt.kartommy.kartommy

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var installer: UpdateInstaller? = null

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
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        installer?.close()
        installer = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
