package com.mycompany.courtsideiq

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

// FlutterFragmentActivity, not FlutterActivity: local_auth's fingerprint
// prompt (BiometricPrompt) needs a FragmentActivity to attach to (LF17 PR 5).
class MainActivity: FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Debug builds only: the real bridge lives in src/debug. Profile and
        // release get an empty stub, so no on-device AI library ships yet.
        OnDeviceAi.register(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
    }
}
