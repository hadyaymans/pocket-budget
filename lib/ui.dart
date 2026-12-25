/// Colours and the small building blocks shared by every screen.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core.dart';

/// Set by the tests, which have no emoji of their own.
bool bundledEmoji = false;

final navKey = GlobalKey<NavigatorState>();

Color hex(String c) => Color(0xff000000 | int.parse(c.substring(1), radix: 16));

class Pal {
  const Pal(this.dark, this.bg, this.card, this.text, this.muted, this.line, this.soft, this.brand, this.onBrand, this.inc, this.exp, this.goal, this.warn, this.warnBg, this.warnText);
  final bool dark;
  final Color bg, card, text, muted, line, soft, brand, onBrand, inc, exp, goal, warn, warnBg, warnText;
  static const light = Pal(false, Color(0xfff4f6f8), Colors.white, Color(0xff0f172a), Color(0xff64748b), Color(0xffe2e8f0), Color(0xfff1f5f9), Color(0xff0f766e), Colors.white, Color(0xff16a34a), Color(0xffe11d48), Color(0xff7c3aed), Color(0xffd97706), Color(0xfffff7ed), Color(0xff9a3412));
  static const night = Pal(true, Color(0xff0b1120), Color(0xff131c2e), Color(0xffe5e7eb), Color(0xff94a3b8), Color(0xff1f2a40), Color(0xff1a2438), Color(0xff2dd4bf), Color(0xff042f2e), Color(0xff4ade80), Color(0xfffb7185), Color(0xffa78bfa), Color(0xfffbbf24), Color(0xff431407), Color(0xfffdba74));
}

Pal get pal {
  final th = app.s['theme'];
  final dark = th == 'dark' || (th == 'auto' && WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark);
  return dark ? Pal.night : Pal.light;
}

ThemeData theme() {
  final p = pal;
  OutlineInputBorder border(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c));
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Cairo',
    fontFamilyFallback: kIsWeb || bundledEmoji ? const ['AppEmoji'] : null,
    brightness: p.dark ? Brightness.dark : Brightness.light,
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff0f766e), brightness: p.dark ? Brightness.dark : Brightness.light).copyWith(primary: p.brand, onPrimary: p.onBrand, surface: p.card, onSurface: p.text, error: p.exp),
    scaffoldBackgroundColor: p.bg,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.soft,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      hintStyle: TextStyle(color: p.muted),
      border: border(p.line),
      enabledBorder: border(p.line),
      focusedBorder: border(p.brand),
    ),
  );
}

TextStyle get mutedStyle => TextStyle(color: pal.muted, fontSize: 13);
const bold = TextStyle(fontWeight: FontWeight.w700);

class Muted extends StatelessWidget {
  const Muted(this.text, {super.key, this.align});
  final String text;
  final TextAlign? align;
  @override
  Widget build(BuildContext context) => Text(text, style: mutedStyle, textAlign: align);
}

/// One line that shrinks instead of overflowing, for amounts of any size.
class Fit extends StatelessWidget {
  const Fit(this.text, {super.key, this.size = 16, this.color, this.align = AlignmentDirectional.centerStart, this.weight = FontWeight.w700});
  final String text;
  final double size;
  final Color? color;
  final AlignmentGeometry align;
  final FontWeight weight;
  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, alignment: align, child: Text(text, maxLines: 1, style: TextStyle(fontSize: size, color: color, fontWeight: weight)));
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.title, this.action, this.onAction});
  final Widget child;
  final EdgeInsets padding;
  final String? title, action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: padding,
        decoration: BoxDecoration(color: pal.card, borderRadius: BorderRadius.circular(18), boxShadow: pal.dark ? null : const [BoxShadow(color: Color(0x100f172a), blurRadius: 14, offset: Offset(0, 4))]),
        child: title == null
            ? child
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Expanded(child: Text(title!, style: bold)), if (action != null) Link(action!, onAction!)]),
                const SizedBox(height: 8),
                child,
              ]),
      );
}

class Link extends StatelessWidget {
  const Link(this.text, this.onTap, {super.key, this.color});
  final String text;
  final VoidCallback onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8), child: Text(text, style: TextStyle(color: color ?? pal.brand, fontWeight: FontWeight.w700, fontSize: 13))),
      );
}

enum BtnKind { normal, primary, danger }

class Btn extends StatelessWidget {
  const Btn(this.text, this.onTap, {super.key, this.kind = BtnKind.normal});
  final String text;
  final VoidCallback? onTap;
  final BtnKind kind;
  @override
  Widget build(BuildContext context) {
    final p = pal, pri = kind == BtnKind.primary;
    return Material(
      color: pri ? p.brand : p.soft,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Text(text, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: pri ? p.onBrand : kind == BtnKind.danger ? p.exp : p.text)),
        ),
      ),
    );
  }
}

class Btns extends StatelessWidget {
  const Btns(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Row(children: [
          for (final (i, c) in children.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: c)]
        ]),
      );
}

class Label extends StatelessWidget {
  const Label(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.muted)));
}

class Badge2 extends StatelessWidget {
  const Badge2(this.icon, this.color, {super.key});
  final String icon, color;
  @override
  Widget build(BuildContext context) => Container(width: 40, height: 40, alignment: Alignment.center, decoration: BoxDecoration(color: hex(color).withAlpha(0x22), borderRadius: BorderRadius.circular(12)), child: Text(icon, style: const TextStyle(fontSize: 20)));
}

class Bar extends StatelessWidget {
  const Bar(this.percent, {super.key, this.color, this.track});
  final num percent;
  final Color? color, track;
  @override
  Widget build(BuildContext context) => ClipRRect(borderRadius: BorderRadius.circular(9), child: LinearProgressIndicator(value: (percent / 100).clamp(0, 1).toDouble(), minHeight: 8, backgroundColor: track ?? pal.soft, color: color ?? pal.brand));
}

class Warn extends StatelessWidget {
  const Warn(this.text, {super.key, this.buttons = const []});
  final String text;
  final List<Widget> buttons;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: pal.warnBg, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(text, style: TextStyle(color: pal.warnText, fontSize: 13)), if (buttons.isNotEmpty) Btns(buttons)]),
      );
}

class Empty extends StatelessWidget {
  const Empty(this.icon, this.title, {super.key, this.text});
  final String icon, title;
  final String? text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: Column(children: [
            if (icon.isNotEmpty) Text(icon, style: const TextStyle(fontSize: 38)),
            Text(title, textAlign: TextAlign.center, style: text == null ? mutedStyle : bold),
            if (text != null) Padding(padding: const EdgeInsets.only(top: 8), child: Muted(text!, align: TextAlign.center)),
          ]),
        ),
      );
}

/// A row with a dividing line under it, except after the last one.
class Rows extends StatelessWidget {
  const Rows(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (i, c) in children.indexed) ...[if (i > 0) Divider(height: 1, color: pal.line), c]
      ]);
}

class Seg extends StatelessWidget {
  const Seg(this.items, this.value, this.onPick, {super.key, this.colors = const {}});
  final Map<String, String> items;
  final String value;
  final ValueChanged<String> onPick;
  final Map<String, Color> colors;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          for (final e in items.entries)
            Expanded(
              child: Semantics(
                button: true,
                selected: e.key == value,
                child: InkWell(
                  key: ValueKey('seg-${e.key}'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onPick(e.key),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    decoration: BoxDecoration(color: e.key == value ? pal.card : null, borderRadius: BorderRadius.circular(10)),
                    child: Text(e.value, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: e.key == value ? (colors[e.key] ?? pal.text) : pal.muted)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

class CategoryGrid extends StatelessWidget {
  const CategoryGrid(this.type, this.selected, this.onPick, {super.key});
  final String type, selected;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final w = (box.maxWidth - 24) / 4;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in app.b.cats(type))
            Semantics(
              button: true,
              selected: c['id'] == selected,
              child: InkWell(
                key: ValueKey('cat-${c['id']}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => onPick(c['id']),
                child: Container(
                  width: w,
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                  decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(12), border: Border.all(width: 2, color: c['id'] == selected ? pal.brand : Colors.transparent)),
                  child: Column(children: [Text(c['icon'], style: const TextStyle(fontSize: 20)), Text(app.b.cname(c), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11))]),
                ),
              ),
            ),
        ]);
      });
}

class IconColorPicker extends StatelessWidget {
  const IconColorPicker({super.key, required this.icon, required this.color, required this.onIcon, required this.onColor});
  final String icon, color;
  final ValueChanged<String> onIcon, onColor;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Label(app.t('Icon')),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final e in emojiChoices)
            InkWell(
              onTap: () => onIcon(e),
              borderRadius: BorderRadius.circular(10),
              child: Container(width: 40, height: 40, alignment: Alignment.center, decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(10), border: Border.all(width: 2, color: e == icon ? pal.brand : Colors.transparent)), child: Text(e, style: const TextStyle(fontSize: 19))),
            ),
        ]),
        Label(app.t('Color')),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in {...colorChoices, color})
            InkWell(
              onTap: () => onColor(c),
              customBorder: const CircleBorder(),
              child: Container(width: 34, height: 34, decoration: BoxDecoration(color: hex(c), shape: BoxShape.circle, border: Border.all(width: 3, color: c == color ? pal.text : Colors.transparent))),
            ),
        ]),
      ]);
}

/* ---------- typing helpers ---------- */
/// Amount box that shows how the number will be read, and offers the other reading of "1.500".
class AmountField extends StatefulWidget {
  const AmountField(this.c, {super.key, this.big = false, this.focus, this.hint = true});
  final TextEditingController c;
  final bool big, hint;
  final FocusNode? focus;
  @override
  State<AmountField> createState() => _AmountFieldState();
}

class _AmountFieldState extends State<AmountField> {
  void _upd() => setState(() {});
  @override
  void initState() {
    super.initState();
    widget.c.addListener(_upd);
  }

  @override
  void dispose() {
    widget.c.removeListener(_upd);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = latin(widget.c.text).trim(), n = parseAmt(v);
    final other = RegExp(r'^[1-9]\d{0,2}\.\d{3}$').hasMatch(v) ? int.parse(v.replaceFirst('.', '')) : null;
    return Column(crossAxisAlignment: widget.big ? CrossAxisAlignment.stretch : CrossAxisAlignment.start, children: [
      TextField(
        controller: widget.c,
        focusNode: widget.focus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: widget.big ? TextAlign.center : TextAlign.start,
        style: widget.big ? const TextStyle(fontSize: 30, fontWeight: FontWeight.w700) : null,
        decoration: InputDecoration(hintText: '0', hintStyle: widget.big ? TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: pal.muted) : null),
      ),
      if (widget.hint && v.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Muted(n > 0 ? '= ${app.fmt(n)}' : app.t('Enter an amount')),
            if (other != null) Link(app.t('Did you mean {0}?', [app.fmt(other)]), () => widget.c.text = '$other'),
          ]),
        ),
    ]);
  }
}

/// Description box: completes from earlier records in grey, with a list of matches to tap.
class DescField extends StatefulWidget {
  const DescField(this.c, {super.key, required this.type, required this.catId, required this.onPick});
  final TextEditingController c;
  final String type, catId;
  final ValueChanged<Suggestion> onPick;
  @override
  State<DescField> createState() => _DescFieldState();
}

class _DescFieldState extends State<DescField> {
  final _focus = FocusNode();
  List<Suggestion> _list = [];
  String _ghost = '', _last = '';

  @override
  void initState() {
    super.initState();
    _last = widget.c.text;
    _focus.addListener(() {
      if (!_focus.hasFocus) _hide();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _hide() {
    if (mounted && (_list.isNotEmpty || _ghost.isNotEmpty)) {
      setState(() {
        _list = [];
        _ghost = '';
      });
    }
  }

  void _typed(String v) {
    final deleting = v.length < _last.length;
    _last = v;
    final l = app.b.suggest(v, widget.type)..removeWhere((x) => x.text == v.trim() && x.catId == widget.catId);
    setState(() {
      _list = l;
      _ghost = deleting || widget.c.selection.end != v.length ? '' : Budget.completion(v, l.firstOrNull);
    });
  }

  void _pick(Suggestion x) {
    widget.c.value = TextEditingValue(text: x.text, selection: TextSelection.collapsed(offset: x.text.length));
    _last = x.text;
    widget.onPick(x);
    _hide();
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 16, height: 1.5);
    return LayoutBuilder(builder: (context, box) {
      var ghost = _ghost;
      if (ghost.isNotEmpty) {
        // Hidden when the whole text would not fit on the line, since the box then scrolls sideways.
        final tp = TextPainter(text: TextSpan(text: widget.c.text + ghost, style: DefaultTextStyle.of(context).style.merge(style)), textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context), maxLines: 1)..layout();
        if (tp.width > box.maxWidth - 34) ghost = '';
        tp.dispose();
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Stack(alignment: AlignmentDirectional.centerStart, children: [
          TextField(
            key: const ValueKey('desc'),
            controller: widget.c,
            focusNode: _focus,
            onChanged: _typed,
            textInputAction: TextInputAction.done,
            scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 260),
            style: ghost.isEmpty ? style : style.copyWith(color: Colors.transparent),
            cursorColor: pal.brand,
            decoration: InputDecoration(hintText: app.t('Optional')),
          ),
          if (ghost.isNotEmpty)
            IgnorePointer(
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Text.rich(TextSpan(text: widget.c.text, style: style, children: [TextSpan(text: ghost, style: TextStyle(color: pal.muted))]), maxLines: 1, softWrap: false),
                ),
              ),
            ),
        ]),
        if (_list.isNotEmpty)
          TextFieldTapRegion(
            child: Container(
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(color: pal.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.line)),
              clipBehavior: Clip.antiAlias,
              child: Rows([
                for (final (i, x) in _list.indexed)
                  Material(
                    color: i == 0 ? pal.soft : pal.card,
                    child: InkWell(
                      key: ValueKey('sugg-$i'),
                      onTap: () => _pick(x),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        child: Row(children: [
                          Expanded(child: Text(x.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: bold)),
                          const SizedBox(width: 8),
                          Flexible(flex: 0, child: Text('${app.b.cat(x.catId)['icon']} ${app.b.cname(app.b.cat(x.catId))}', style: TextStyle(fontSize: 12, color: pal.muted))),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
      ]);
    });
  }
}

class Check extends StatelessWidget {
  const Check(this.text, this.value, this.onChanged, {super.key});
  final String text;
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => onChanged(!value),
        child: Row(children: [
          Checkbox(value: value, onChanged: (v) => onChanged(v ?? false)),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
        ]),
      );
}

/* ---------- messages, questions and sheets ---------- */
OverlayEntry? _toast;
Timer? _toastTimer;
String? _undoFor;

void hideToast() {
  _toastTimer?.cancel();
  _toast?.remove();
  _toast = null;
  _undoFor = null;
}

/// Short message above everything. With [undo], offers to go back to that saved state.
void toast(String text, {String? undo}) {
  hideToast();
  final overlay = navKey.currentState?.overlay;
  if (overlay == null) return;
  _undoFor = undo;
  final entry = OverlayEntry(builder: (context) {
    final m = MediaQuery.of(context);
    return Positioned(
      left: 20,
      right: 20,
      bottom: math.max(m.viewInsets.bottom + 20, m.padding.bottom + 156),
      child: IgnorePointer(
        ignoring: undo == null,
        child: Center(
          child: Material(
            color: const Color(0xff0f172a),
            borderRadius: BorderRadius.circular(12),
            elevation: 4,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Semantics(liveRegion: true, child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)))),
                if (undo != null)
                  TextButton(
                    onPressed: () {
                      final snap = _undoFor;
                      hideToast();
                      if (snap == null) return;
                      app.restore(snap);
                      toast(app.t('Restored'));
                    },
                    child: Text(app.t('Undo'), style: const TextStyle(color: Color(0xff5eead4), fontWeight: FontWeight.w700)),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  });
  _toast = entry;
  overlay.insert(entry);
  _toastTimer = Timer(Duration(seconds: undo == null ? 2 : 7), hideToast);
}

/// Saves, and withdraws an older undo offer so it can not wipe out this change.
void commit() {
  if (_undoFor != null) hideToast();
  app.save();
}

Future<bool> ask(String text, [String yes = 'Yes']) async =>
    await showDialog<bool>(
      context: navKey.currentContext!,
      builder: (context) => AlertDialog(
        backgroundColor: pal.card,
        content: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        actions: [
          Row(children: [
            Expanded(child: Btn(app.t('Cancel'), () => Navigator.pop(context, false))),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                key: const ValueKey('yes'),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xffe11d48), foregroundColor: Colors.white, minimumSize: const Size(0, 46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: () => Navigator.pop(context, true),
                child: Text(app.t(yes), style: bold),
              ),
            ),
          ]),
        ],
      ),
    ) ??
    false;

/// Opens a bottom sheet that scrolls and stays above the keyboard.
Future<void> openSheet(String title, Widget child) => showModalBottomSheet<void>(
      context: navKey.currentContext!,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: pal.card,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.paddingOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            child,
          ]),
        ),
      ),
    );

void closeSheet(BuildContext context) => Navigator.of(context).pop();

/// Closes every open sheet, back to the main screen.
void closeAll() => navKey.currentState!.popUntil((r) => r.isFirst);

Future<void> copyText(String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  toast(app.t('Copied'));
}
