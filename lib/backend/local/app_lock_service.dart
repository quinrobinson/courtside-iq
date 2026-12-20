// App lock storage and the device check - local-first LF17 (PR 5)
//
// The setting lives in SharedPreferences, per phone. It is not part of a
// backup: a backup opened on a new phone should not lock a parent out of a
// phone whose Face ID they have not set up for this app.

import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '/courtside_iq/app_lock/app_lock_policy.dart';

const String _kAppLockKey = 'ciq_app_lock_on';

Future<bool> isAppLockOn() async =>
    (await SharedPreferences.getInstance()).getBool(_kAppLockKey) ?? false;

Future<void> setAppLockOn(bool on) async =>
    (await SharedPreferences.getInstance()).setBool(_kAppLockKey, on);

/// Whether this phone can check its owner at all (Face ID, a fingerprint,
/// or at least a passcode). A phone with none can never unlock, so the lock
/// must never stand in its way.
Future<bool> deviceCanLock() async {
  try {
    return await LocalAuthentication().isDeviceSupported();
  } catch (e) {
    debugPrint('[app-lock] support check failed: $e');
    return false;
  }
}

/// Asks the phone to check its owner. Face ID or a fingerprint first; the
/// phone's own passcode or PIN when that fails or is chosen. True on success.
Future<bool> unlockWithDevice() async {
  try {
    return await LocalAuthentication().authenticate(
      localizedReason: AppLockCopy.reason,
      // Not biometric-only: the passcode or PIN is the way back in when a
      // face or finger is not recognised.
      biometricOnly: false,
    );
  } catch (e) {
    debugPrint('[app-lock] unlock failed: $e');
    return false;
  }
}
