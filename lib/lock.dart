/// The PIN keypad: the lock screen, and choosing or confirming a PIN.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core.dart';
import 'ui.dart';

class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.title, required this.check, required this.onDone, required this.sideText, required this.onSide});
  final String title, sideText;

  /// Returns null when the PIN is accepted, otherwise the message to show.
  final Future<String?> Function(String pin) check;
  final VoidCallback onDone, onSide;
  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '', _msg = '';
  bool _busy = false;
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _add(String d) async {
    if (_busy || _pin.length > 3) return;
    setState(() {
      _pin += d;
      _msg = '';
    });
    if (_pin.length < 4) return;
    _busy = true;
    final msg = await widget.check(_pin);
    _busy = false;
    if (!mounted) return;
    if (msg == null) return widget.onDone();
    setState(() {
      _pin = '';
      _msg = msg;
    });
  }

  void _back() {
    if (!_busy && _pin.isNotEmpty) setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  KeyEventResult _key(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
      return KeyEventResult.handled;
    }
    final d = latin(e.character);
    if (!RegExp(r'^\d$').hasMatch(d)) return KeyEventResult.ignored;
    _add(d);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    Widget key(String k, Widget child, VoidCallback f, {bool plain = false}) => SizedBox(
          width: 76,
          height: 64,
          child: Material(
            color: plain ? Colors.transparent : pal.card,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(key: ValueKey('pin-$k'), borderRadius: BorderRadius.circular(18), onTap: f, child: Center(child: child)),
          ),
        );
    Widget digit(int n) => key('$n', Text('$n', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)), () => _add('$n'));
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _key,
      child: Material(
        color: pal.bg,
        child: SafeArea(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 300,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('🔒', style: TextStyle(fontSize: 38)),
                  const SizedBox(height: 12),
                  Text(widget.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 16),
                  Semantics(
                    label: '${_pin.length}/4',
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, textDirection: TextDirection.ltr, children: [
                      for (var i = 0; i < 4; i++) Container(width: 14, height: 14, margin: const EdgeInsets.symmetric(horizontal: 7), decoration: BoxDecoration(shape: BoxShape.circle, color: i < _pin.length ? pal.brand : null, border: Border.all(width: 2, color: pal.brand))),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(height: 44, child: Center(child: Semantics(liveRegion: true, child: Text(_msg, textAlign: TextAlign.center, style: TextStyle(color: pal.exp, fontSize: 14))))),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Wrap(spacing: 12, runSpacing: 12, children: [
                      for (var n = 1; n <= 9; n++) digit(n),
                      key('side', Text(widget.sideText, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)), widget.onSide, plain: true),
                      digit(0),
                      key('back', const Icon(Icons.backspace_outlined, semanticLabel: 'Backspace'), _back, plain: true),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Covers the whole app until the PIN is right. "Forgot" asks twice here, since dialogs would open behind it.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.onOpen});
  final VoidCallback onOpen;
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  int _step = 0;
  @override
  Widget build(BuildContext context) {
    if (_step == 0) return PinPad(title: app.t('Enter your PIN'), check: app.checkPin, onDone: widget.onOpen, sideText: app.t('Forgot PIN?'), onSide: () => setState(() => _step = 1));
    return Material(
      color: pal.bg,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(app.t(_step == 1 ? 'Erase all data on this phone and remove the lock? You can then restore a backup.' : 'Are you really sure?'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              Btns([
                Btn(app.t('Cancel'), () => setState(() => _step = 0)),
                Btn(app.t('Erase'), () {
                  if (_step == 1) return setState(() => _step = 2);
                  closeAll();
                  hideToast();
                  app.eraseAll(andLock: true);
                  widget.onOpen();
                }, kind: BtnKind.danger),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Full-screen keypad; true when the PIN was accepted, false when cancelled.
Future<bool> askPin(String title, Future<String?> Function(String pin) check) async =>
    await navKey.currentState!.push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (context) => PinPad(title: title, check: check, onDone: () => Navigator.pop(context, true), sideText: app.t('Cancel'), onSide: () => Navigator.pop(context, false)))) ??
    false;

Future<void> choosePin() async {
  var first = '';
  final ok = await askPin(app.t('Choose a 4-digit PIN'), (p) async {
    first = p;
    return null;
  });
  if (!ok || !await askPin(app.t('Enter it again'), (p) async => p == first ? null : app.t('The two PINs don’t match'))) return;
  await app.setPin(first);
  closeAll();
  toast(app.t('App lock is on'));
}
