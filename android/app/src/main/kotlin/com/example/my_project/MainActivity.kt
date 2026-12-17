package com.mycompany.courtsideiq

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity: FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Debug builds only: the real bridge lives in src/debug. Profile and
        // release get an empty stub, so no on-device AI library ships yet.
        OnDeviceAi.register(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
    }
}
