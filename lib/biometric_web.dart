import 'dart:js_interop';

@JS('deviceLock.available')
external JSPromise<JSBoolean> _available();
@JS('deviceLock.enroll')
external JSPromise<JSString> _enroll();
@JS('deviceLock.check')
external JSPromise<JSBoolean> _check(JSString id);

Future<bool> available() async {
  try {
    return (await _available().toDart).toDart;
  } catch (_) {
    return false;
  }
}

Future<String?> enroll(String reason, String cancel) async {
  try {
    final id = (await _enroll().toDart).toDart;
    return id.isEmpty ? null : id;
  } catch (_) {
    return null;
  }
}

Future<bool> check(String saved, String reason, String cancel) async {
  try {
    return (await _check(saved.toJS).toDart).toDart;
  } catch (_) {
    return false;
  }
}
