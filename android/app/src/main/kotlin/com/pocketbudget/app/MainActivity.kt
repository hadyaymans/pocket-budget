package com.pocketbudget.app

import android.content.Context
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// A fragment activity, as the fingerprint prompt requires.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Reads what the earlier (Capacitor) version of this app saved, so an update keeps the data.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pocket_budget/earlier_app")
            .setMethodCallHandler { call, result ->
                if (call.method == "read") {
                    val saved = getSharedPreferences("CapacitorStorage", Context.MODE_PRIVATE)
                    result.success(saved.getString(call.arguments as String, null))
                } else {
                    result.notImplemented()
                }
            }
    }
}
