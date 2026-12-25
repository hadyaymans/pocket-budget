/// Fingerprint or face, as a quicker way past the PIN. Phones use their own prompt; the web version uses a
/// passkey kept by the device. The app only ever learns yes or no.
library;

import 'biometric_native.dart' if (dart.library.js_interop) 'biometric_web.dart' as device;

class Biometric {
  /// True when this device has a fingerprint or face set up that apps may use.
  Future<bool> available() => device.available();

  /// Asks once to turn it on. Returns what to remember, or null when refused.
  Future<String?> enroll(String reason, String cancel) => device.enroll(reason, cancel);

  /// Asks to open the app.
  Future<bool> check(String saved, String reason, String cancel) => device.check(saved, reason, cancel);
}

/// Replaced in tests.
Biometric biometric = Biometric();
