package com.rdcparasite.console

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import android.content.Intent

class MainActivity : FlutterActivity() {
    private var module: ModuleChannel? = null
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        // Before super.onCreate: FlutterActivity starts the engine (and configureFlutterEngine)
        // inside it, so the language mirror must already hold the stored preference.
        AppLocale.load(this)
        super.onCreate(savedInstanceState)
        CaptureNotificationTap.accept(intent)
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        CaptureNotificationTap.accept(intent)
    }
    override fun onResume() {
        super.onResume()
        TargetLease.renew(this)
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        module = ModuleChannel(flutterEngine, this).also { it.register() }
    }
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        module?.dispose()
        module = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        module?.notifications?.completed(requestCode)
    }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 7302) module?.saveResult(resultCode, data)
        if (requestCode == 7303) module?.wallpaperResult(resultCode, data)
    }
}
