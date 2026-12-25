/// App state: saving, bringing in the earlier app's data, undo, backup reminder and the PIN lock.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core.dart';

const _key = 'pocket_budget_v1', _lockKey = '${_key}_lock', _metaKey = '${_key}_meta';

/// Runs away from the screen's thread, so the keypad stays smooth.
Future<String> Function(List<String>) hasher = (a) => compute(pinHash, a);

class AppState extends ChangeNotifier {
  final Budget b = Budget();
  late SharedPreferences _prefs;
  Json lock = {}, meta = {};
  bool damaged = false;

  /* what is on screen */
  int tab = 0;
  String month = curMonth();
  String search = '', filter = 'all';
  bool allMonths = true, descOnly = false;

  Json get s => b.s;
  String t(String k, [List<Object?> v = const []]) => b.t(k, v);
  String fmt(num n, [String sign = '']) => b.fmt(n, sign);

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    if (_prefs.getString(_key) == null) await _importEarlierApp();
    final raw = _prefs.getString(_key);
    if (raw != null) {
      try {
        b.s = clean(jsonDecode(raw), true);
      } catch (_) {
        damaged = true;
        // Keep an untouched copy before anything overwrites damaged data.
        await _prefs.setString('${_key}_damaged', raw);
        try {
          b.s = clean(jsonDecode(raw), false);
        } catch (_) {}
      }
    }
    lock = _obj(_lockKey);
    meta = _obj(_metaKey);
    b.changed();
    if (b.genRecurring()) _store();
  }

  Json _obj(String k) {
    try {
      return Map<String, dynamic>.from(jsonDecode(_prefs.getString(k) ?? '{}'));
    } catch (_) {
      return {};
    }
  }

  /// Installed over the earlier Android app, this reads the data that app saved.
  Future<void> _importEarlierApp() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      const ch = MethodChannel('pocket_budget/earlier_app');
      for (final k in [_lockKey, _metaKey, _key]) {
        final v = await ch.invokeMethod<String>('read', k);
        if (v != null) await _prefs.setString(k, v);
      }
    } catch (e) {
      debugPrint('No earlier data: $e');
    }
  }

  void _store() => unawaited(_prefs.setString(_key, jsonEncode(b.s)));

  /// Called after every change to the data.
  void save() {
    b.changed();
    _store();
    notifyListeners();
  }

  void refresh() {
    b.changed();
    notifyListeners();
  }

  void go(int i) {
    tab = i;
    notifyListeners();
  }

  /// A new day or month may have started while the app was in the background.
  void resumed() {
    if (b.genRecurring()) _store();
    refresh();
  }

  String snapshot() => jsonEncode(b.s);
  void restore(String snap) {
    b.s = jsonDecode(snap) as Json;
    save();
  }

  /* backup */
  /// null when no reminder is due, otherwise the days since the last backup (-1: never).
  int? get backupDue {
    if (b.txns.length < 10) return null;
    final sn = meta['snooze'], bk = meta['backup'];
    if (sn is String && daysSince(sn) >= 0 && daysSince(sn) < 7) return null;
    if (bk is! String) return -1;
    final n = daysSince(bk);
    return n >= 14 ? n : null;
  }

  void _setMeta(Json m) {
    meta = m;
    unawaited(_prefs.setString(_metaKey, jsonEncode(m)));
    notifyListeners();
  }

  void backedUp() => _setMeta({'backup': today()});
  void snoozeBackup() => _setMeta({...meta, 'snooze': today()});

  /* lock */
  bool get lockOn => lock['hash'] is String;
  void _setLock(Json l) {
    lock = l;
    unawaited(_prefs.setString(_lockKey, jsonEncode(l)));
    notifyListeners();
  }

  Future<void> setPin(String pin) async {
    final salt = uid() + uid();
    _setLock({'salt': salt, 'hash': await hasher([pin, salt]), if (biometricKey != null) 'bio': biometricKey});
  }

  void removePin() => _setLock({});

  /// What the device gave when fingerprint or face was turned on; null when it is off.
  String? get biometricKey => lock['bio'] is String ? lock['bio'] : null;
  void setBiometric(String? key) => _setLock({...lock..remove('bio'), if (key != null) 'bio': key});

  /// Forgets earlier wrong tries.
  void unlocked() => _setLock({'salt': lock['salt'], 'hash': lock['hash'], if (biometricKey != null) 'bio': biometricKey});

  int get _wait => (((lock['until'] as num?) ?? 0) - clock().millisecondsSinceEpoch) / 1000 > 0
      ? ((((lock['until'] as num)) - clock().millisecondsSinceEpoch) / 1000).ceil()
      : 0;

  /// Returns null when the PIN is right, otherwise the message to show.
  Future<String?> checkPin(String pin) async {
    if (_wait > 0) return t('Too many tries. Wait {0} seconds.', [_wait]);
    if (await hasher([pin, lock['salt'] as String]) == lock['hash']) {
      unlocked();
      return null;
    }
    final fails = ((lock['fails'] as num?) ?? 0).toInt() + 1;
    final until = fails >= 5 ? clock().millisecondsSinceEpoch + math.min(300, 30 * math.pow(2, math.min(fails - 5, 5))).toInt() * 1000 : 0;
    _setLock({...lock, 'fails': fails, 'until': until});
    return fails >= 5 ? t('Too many tries. Wait {0} seconds.', [_wait]) : t('Wrong PIN');
  }

  void eraseAll({bool andLock = false}) {
    final lang = s['lang'];
    b.s = defaults();
    if (andLock) {
      b.s['lang'] = lang;
      _setLock({});
      _setMeta({});
    }
    month = curMonth();
    tab = 0;
    search = '';
    save();
  }
}

final app = AppState();

/* ---------- PBKDF2-HMAC-SHA256, the same as the earlier app so an existing PIN keeps working ---------- */
const _k = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, //
  0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa,
  0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85,
  0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
  0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f,
  0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];
const _iv = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
final Uint32List _w = Uint32List(64);

/// One SHA-256 block: updates [h] with the 16 words in [m].
void _block(Uint32List h, Uint32List m) {
  final w = _w;
  for (var i = 0; i < 16; i++) {
    w[i] = m[i];
  }
  for (var i = 16; i < 64; i++) {
    final x = w[i - 15], y = w[i - 2];
    final s0 = ((x >>> 7) | (x << 25)) ^ ((x >>> 18) | (x << 14)) ^ (x >>> 3);
    final s1 = ((y >>> 17) | (y << 15)) ^ ((y >>> 19) | (y << 13)) ^ (y >>> 10);
    w[i] = w[i - 16] + (s0 & 0xffffffff) + w[i - 7] + (s1 & 0xffffffff);
  }
  var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], z = h[7];
  for (var i = 0; i < 64; i++) {
    final s1 = (((e >>> 6) | (e << 26)) ^ ((e >>> 11) | (e << 21)) ^ ((e >>> 25) | (e << 7))) & 0xffffffff;
    final t1 = z + s1 + ((e & f) ^ ((e ^ 0xffffffff) & g)) + _k[i] + w[i];
    final s0 = (((a >>> 2) | (a << 30)) ^ ((a >>> 13) | (a << 19)) ^ ((a >>> 22) | (a << 10))) & 0xffffffff;
    final t2 = s0 + ((a & b) ^ (a & c) ^ (b & c));
    z = g;
    g = f;
    f = e;
    e = (d + t1) & 0xffffffff;
    d = c;
    c = b;
    b = a;
    a = (t1 + t2) & 0xffffffff;
  }
  h[0] += a;
  h[1] += b;
  h[2] += c;
  h[3] += d;
  h[4] += e;
  h[5] += f;
  h[6] += g;
  h[7] += z;
}

/// [a] is `[pin, salt]`. The PIN is 4 digits and the salt is short, so each fits in one block.
String pinHash(List<String> a) {
  final pin = utf8.encode(a[0]), salt = utf8.encode(a[1]);
  assert(pin.length <= 64 && salt.length <= 51);
  Uint32List words(List<int> bytes) {
    final p = Uint8List(64)..setAll(0, bytes), d = ByteData.sublistView(p);
    return Uint32List.fromList([for (var i = 0; i < 16; i++) d.getUint32(i * 4)]);
  }

  Uint32List start(int x) {
    final h = Uint32List.fromList(_iv);
    _block(h, words([for (var i = 0; i < 64; i++) (i < pin.length ? pin[i] : 0) ^ x]));
    return h;
  }

  final inner = start(0x36), outer = start(0x5c), h = Uint32List(8), m = Uint32List(16);
  void finish() {
    // m already holds the inner message; the outer message is the 32-byte inner digest.
    h.setAll(0, inner);
    _block(h, m);
    m.fillRange(8, 16, 0);
    m.setAll(0, h);
    m[8] = 0x80000000;
    m[15] = (64 + 32) * 8;
    h.setAll(0, outer);
    _block(h, m);
  }

  m.setAll(0, words([...salt, 0, 0, 0, 1, 0x80]));
  m[15] = (64 + salt.length + 4) * 8;
  finish();
  final out = Uint32List.fromList(h);
  for (var i = 1; i < 150000; i++) {
    m.setAll(0, h);
    finish();
    for (var j = 0; j < 8; j++) {
      out[j] ^= h[j];
    }
  }
  return out.map((x) => x.toRadixString(16).padLeft(8, '0')).join();
}
