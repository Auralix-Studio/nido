package dev.auralix.nido

import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity: lo necesita el diálogo de huella de local_auth.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.auralix.nido/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "name") result.success("${Build.MANUFACTURER} ${Build.MODEL}")
                else result.notImplemented()
            }
    }
}
