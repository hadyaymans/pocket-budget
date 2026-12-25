import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

final _auth = LocalAuthentication();

Future<bool> available() async {
  try {
    return await _auth.isDeviceSupported() && (await _auth.getAvailableBiometrics()).isNotEmpty;
  } catch (e) {
    debugPrint('Biometrics: $e');
    return false;
  }
}

Future<bool> _ask(String reason, String cancel) async {
  try {
    return await _auth.authenticate(localizedReason: reason, biometricOnly: true, authMessages: [AndroidAuthMessages(signInTitle: 'Pocket Budget', cancelButton: cancel)]);
  } catch (e) {
    debugPrint('Biometrics: $e');
    return false;
  }
}

Future<String?> enroll(String reason, String cancel) async => await _ask(reason, cancel) ? 'device' : null;
Future<bool> check(String saved, String reason, String cancel) => _ask(reason, cancel);
