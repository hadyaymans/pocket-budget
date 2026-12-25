/// Everything that is not UI: dates, amounts, language, budget and goal maths,
/// repeating items, description suggestions and the quick-entry parser.
/// The data keeps the same JSON shape as the earlier Pocket Budget app, so its
/// backups can be restored here.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'strings.dart';

typedef Json = Map<String, dynamic>;

/* ---------- helpers ---------- */
DateTime Function() clock = DateTime.now;
String pad(int n) => n.toString().padLeft(2, '0');
String isoDay(DateTime d) => '${d.year}-${pad(d.month)}-${pad(d.day)}';
String today() => isoDay(clock());
String curMonth() => today().substring(0, 7);
String monthOf(String day) => day.substring(0, 7);
int _y(String m) => int.parse(m.substring(0, 4));
int _m(String m) => int.parse(m.substring(5, 7));
String addMonths(String m, int n) {
  final t = _y(m) * 12 + _m(m) - 1 + n;
  return '${(t ~/ 12).toString().padLeft(4, '0')}-${pad(t % 12 + 1)}';
}

int monthsBetween(String a, String b) => (_y(b) - _y(a)) * 12 + _m(b) - _m(a);
int daysIn(String m) => DateTime.utc(_y(m), _m(m) + 1, 0).day;
String dayInMonth(String m, int day) => '$m-${pad(math.min(day, daysIn(m)))}';
int daysSince(String d) {
  final a = DateTime.parse(today()), b = DateTime.parse(d);
  return DateTime.utc(a.year, a.month, a.day).difference(DateTime.utc(b.year, b.month, b.day)).inDays;
}

final _rnd = math.Random.secure();
String uid() =>
    clock().millisecondsSinceEpoch.toRadixString(36) + List.generate(6, (_) => _rnd.nextInt(36).toRadixString(36)).join();

/// Rounds to cents, and keeps whole amounts as integers.
num r2(num n) {
  final v = (n * 100 + .5).floorToDouble() / 100;
  return v == v.truncateToDouble() ? v.toInt() : v;
}

num sum(Iterable<num> a) => a.fold<num>(0, (x, y) => x + y);
String numText(num n) => n == n.truncateToDouble() ? n.toInt().toString() : n.toString();

/// Arabic/Persian digits and separators to ASCII.
String latin(String? v) => (v ?? '')
    .replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x660}')
    .replaceAllMapped(RegExp('[۰-۹]'), (m) => '${m[0]!.codeUnitAt(0) - 0x6f0}')
    .replaceAll('٫', '.')
    .replaceAll(RegExp('[٬،]'), ',');

/// "1,500" = 1500, "1,500.50" and "1.500,50" = 1500.5, "12,5" = 12.5
num parseAmt(String? v) {
  var x = latin(v).replaceAll(RegExp(r'[^\d.,]'), '');
  final c = ','.allMatches(x).length, p = '.'.allMatches(x).length;
  if (c > 0 && p > 0) {
    final dec = x.lastIndexOf(',') > x.lastIndexOf('.') ? ',' : '.', th = dec == ',' ? '.' : ',';
    x = x.split(th).join().replaceFirst(dec, '.');
  } else if (c > 1 || RegExp(r'^[1-9]\d{0,2},\d{3}$').hasMatch(x)) {
    x = x.replaceAll(',', '');
  } else if (c > 0) {
    x = x.replaceFirst(',', '.');
  } else if (p > 1) {
    x = x.replaceAll('.', '');
  }
  final m = RegExp(r'^(\d+\.?\d*|\.\d+)').firstMatch(x);
  if (m == null) return 0;
  final n = double.tryParse(m[0]!.endsWith('.') ? '${m[0]}0' : m[0]!) ?? 0;
  return n.isFinite && n < 1e13 ? r2(n) : 0;
}

/// Spelling-tolerant form: أ/إ/آ = ا, ة = ه, ى = ي, no diacritics, any digits, any case.
String norm(String? v) => latin(v)
    .toLowerCase()
    .replaceAll(RegExp('[\u064b-\u065f\u0670\u0640]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp('[ىی]'), 'ي')
    .replaceAll('ک', 'ك')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trimLeft();

/* ---------- constants ---------- */
const colorChoices = [
  '#ef4444', '#f97316', '#f59e0b', '#84cc16', '#10b981', '#14b8a6', //
  '#06b6d4', '#3b82f6', '#6366f1', '#a855f7', '#ec4899', '#64748b',
];
const emojiChoices = [
  '🎯', '🏠', '🚗', '✈️', '💍', '🎓', '💻', '📱', '🏖️', '🛡️', '👶', '🎁', '🏥', '💰', '🧾', '🍔', '🛒', '🛍️', //
  '🎬', '💊', '📚', '📦', '☕', '🐶', '⚡', '💧', '📶', '🎮', '👕', '🏋️', '🍼', '🚌', '⛽', '🍕', '💼', '📈',
];
const currencies = [
  ('\$', 0), ('€', 0), ('£', 0), ('EGP', 1), ('SAR', 1), ('AED', 1), ('KWD', 1), ('QAR', 1), ('MAD', 1), //
  ('₹', 0), ('¥', 0), ('₺', 0), ('₦', 0), ('R', 0),
];
const _arCur = {'EGP': 'ج.م', 'SAR': 'ر.س', 'AED': 'د.إ', 'KWD': 'د.ك', 'QAR': 'ر.ق', 'MAD': 'د.م'};

Json defaults() {
  Json c(String id, String name, String icon, String type, String color) =>
      {'id': id, 'name': name, 'icon': icon, 'type': type, 'color': color, if (type == 'expense') 'budget': 0};
  return {
    'v': 1, 'currency': '\$', 'curAfter': 0, 'theme': 'auto', 'lang': 'auto', //
    'categories': <dynamic>[
      c('bills', 'Bills', '🧾', 'expense', '#ef4444'),
      c('food', 'Food', '🍔', 'expense', '#f97316'),
      c('groceries', 'Groceries', '🛒', 'expense', '#84cc16'),
      c('shopping', 'Shopping', '🛍️', 'expense', '#ec4899'),
      c('rent', 'Rent', '🏠', 'expense', '#6366f1'),
      c('transport', 'Transport', '🚗', 'expense', '#3b82f6'),
      c('health', 'Health', '💊', 'expense', '#10b981'),
      c('fun', 'Fun', '🎬', 'expense', '#a855f7'),
      c('education', 'Education', '📚', 'expense', '#06b6d4'),
      c('other_exp', 'Other', '📦', 'expense', '#64748b'),
      c('salary', 'Salary', '💼', 'income', '#10b981'),
      c('freelance', 'Freelance', '💻', 'income', '#14b8a6'),
      c('gift', 'Gift', '🎁', 'income', '#f59e0b'),
      c('other_inc', 'Other', '💰', 'income', '#84cc16'),
    ],
    'txns': <dynamic>[], 'recurring': <dynamic>[], 'goals': <dynamic>[],
  };
}

final Map<String, String> _baseNames = {for (final c in defaults()['categories']) c['id']: c['name']};

/// Checks stored or restored data. Strict: throws on anything broken. Otherwise drops only the broken entries.
Json clean(dynamic d, bool strict) {
  Never bad() => throw const FormatException('bad data');
  if (d is! Map || d['txns'] is! List || d['categories'] is! List || (strict && (d['categories'] as List).isEmpty)) bad();
  bool str(dynamic v, int n) => v is String && v.length <= n;
  bool id(dynamic v) => str(v, 60) && RegExp(r'^[\w-]+$').hasMatch(v);
  bool nm(dynamic v) => v is num && v.isFinite;
  bool mon(dynamic v) => str(v, 7) && RegExp(r'^(19[7-9]|20\d|21\d)\d-(0[1-9]|1[0-2])$').hasMatch(v);
  bool day(dynamic v) {
    if (!str(v, 10) || !RegExp(r'^\d{4}-(0[1-9]|1[0-2])-\d\d$').hasMatch(v)) return false;
    final n = int.parse((v as String).substring(8));
    return n >= 1 && n <= daysIn(monthOf(v));
  }

  bool ty(dynamic v) => v == 'income' || v == 'expense';
  bool note(dynamic v) => v == null || v is String;
  bool look(Map x) => str(x['icon'], 20) && str(x['color'], 7) && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(x['color']);
  bool blank(dynamic v) => v == null || v == '';
  List<dynamic> all(dynamic a, bool Function(Map x) ok) {
    if (a == null) return <dynamic>[];
    if (a is! List) {
      if (strict) bad();
      return <dynamic>[];
    }
    final seen = <dynamic>{};
    final r = <dynamic>[
      for (final x in a)
        if (x is Map && (!x.containsKey('id') || seen.add(x['id'])) && ok(x)) Map<String, dynamic>.from(x)
    ];
    if (strict && r.length != a.length) bad();
    return r;
  }

  final o = defaults()..addAll(Map<String, dynamic>.from(d));
  final cs = all(d['categories'], (c) =>
      id(c['id']) && str(c['name'], 200) && ty(c['type']) && look(c) && (c['budget'] == null || nm(c['budget']) && c['budget'] >= 0));
  for (final c in defaults()['categories']) {
    if ((c['id'] as String).startsWith('other_') && !cs.any((x) => x['id'] == c['id'])) cs.add(c);
  }
  for (final k in ['expense', 'income']) {
    if (!cs.any((c) => c['type'] == k)) bad();
  }
  o['categories'] = cs;
  o['txns'] = all(d['txns'], (t) =>
      id(t['id']) && ty(t['type']) && nm(t['amount']) && t['amount'] > 0 && day(t['date']) && id(t['catId']) && note(t['note']) && (t['recMonth'] == null || mon(t['recMonth'])));
  o['recurring'] = all(d['recurring'], (r) =>
      id(r['id']) && ty(r['type']) && nm(r['amount']) && r['amount'] > 0 && id(r['catId']) && note(r['note']) && nm(r['day']) && r['day'] >= 1 && r['day'] <= 31 && mon(r['startMonth']) && (blank(r['endMonth']) || mon(r['endMonth'])) && (r['skip'] == null || r['skip'] is List));
  o['goals'] = all(d['goals'], (g) =>
      id(g['id']) && str(g['name'], 500) && look(g) && nm(g['target']) && g['target'] >= 0 && (g['initial'] == null || nm(g['initial'])) && mon(g['startMonth']) && (blank(g['deadline']) || mon(g['deadline'])) &&
      g['alloc'] is List && (g['alloc'] as List).every((a) => a is Map && mon(a['from']) && (a['type'] == 'percent' || a['type'] == 'fixed') && nm(a['value']) && a['value'] >= 0) &&
      g['adjust'] is List && (g['adjust'] as List).every((a) => a is Map && id(a['id']) && day(a['date']) && nm(a['amount']) && note(a['note'])) &&
      (g['targets'] == null || g['targets'] is List && (g['targets'] as List).every((t) => t is Map && mon(t['from']) && nm(t['value']))));
  for (final t in o['txns']) {
    t['amount'] = r2(t['amount']);
  }
  if (!str(o['currency'], 5) || o['currency'] == '' || RegExp('[<>&"\']').hasMatch(o['currency'])) {
    if (strict) bad();
    o['currency'] = '\$';
    o['curAfter'] = 0;
  }
  if (!['auto', 'light', 'dark'].contains(o['theme'])) o['theme'] = 'auto';
  if (!['auto', 'ar', 'en'].contains(o['lang'])) o['lang'] = 'auto';
  // A deep copy, so nested lists are always growable and typed the same way.
  return jsonDecode(jsonEncode(o)) as Json;
}

/* ---------- the budget ---------- */
class Suggestion {
  Suggestion(this.text, this.key, this.catId, this.date, this.count, this.rank);
  String text, key, catId, date;
  int count, rank;
}

class Quick {
  num amount = 0;
  String type = 'expense', catId = 'other_exp', note = '', date = '';
}

class GoalMonth {
  const GoalMonth(this.alloc, this.adj);
  final num alloc, adj;
}

class GoalState {
  GoalState(this.saved, this.months, this.low);
  final num saved, low;
  final Map<String, GoalMonth> months;
}

class Budget {
  Json s = defaults();
  String deviceLang = 'en';
  final Map<String, dynamic> _memo = {};
  void changed() => _memo.clear();

  List<dynamic> get txns => s['txns'];
  List<dynamic> get recurring => s['recurring'];
  List<dynamic> get goals => s['goals'];
  List<dynamic> get categories => s['categories'];

  /* language and formatting */
  bool get isAr => s['lang'] == 'ar' || (s['lang'] != 'en' && deviceLang.startsWith('ar'));
  String t(String k, [List<Object?> v = const []]) =>
      ((isAr ? arStrings[k] : null) ?? k).replaceAllMapped(RegExp(r'\{(\d)\}'), (m) => '${v[int.parse(m[1]!)]}');
  static const _arMonths = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
  static const _enMonths = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  static const _arDays = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
  static const _enDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  String monthName(String m, {bool short = false}) =>
      isAr ? _arMonths[_m(m) - 1] : (short ? _enMonths[_m(m) - 1].substring(0, 3) : _enMonths[_m(m) - 1]);
  String monthLabel(String m) => '${monthName(m)} ${_y(m)}';
  String fullDate(String d) => '${int.parse(d.substring(8))} ${monthName(d)} ${_y(d)}';
  String dayLabel(String d) {
    if (d == today()) return t('Today');
    final n = clock();
    if (d == isoDay(DateTime(n.year, n.month, n.day - 1))) return t('Yesterday');
    final w = DateTime.parse(d).weekday - 1, year = _y(d) == clock().year ? '' : ' ${_y(d)}';
    return isAr
        ? '${_arDays[w]}، ${int.parse(d.substring(8))} ${monthName(d)}$year'
        : '${_enDays[w]}${year.isEmpty ? '' : ','} ${int.parse(d.substring(8))} ${monthName(d, short: true)}$year';
  }

  String nDays(int n) => !isAr
      ? (n == 1 ? '1 day' : '$n days')
      : n == 1 ? 'يوم واحد' : n == 2 ? 'يومين' : n <= 10 ? '$n أيام' : '$n يومًا';
  String nMonths(int n) => !isAr ? '$n mo' : n == 1 ? 'شهر' : n == 2 ? 'شهرين' : n <= 10 ? '$n أشهر' : '$n شهرًا';
  String curName([String? c]) {
    final x = c ?? s['currency'] as String;
    return (isAr ? _arCur[x] : null) ?? x;
  }

  String fmt(num n, [String sign = '']) {
    final lead = n < 0 ? '-' : sign, a = r2(n.abs()), whole = a.truncate();
    var x = whole.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
    if (a != whole) x += '.${((a - whole) * 100).round().toString().padLeft(2, '0')}';
    final c = curName(), after = s['curAfter'] == 1 || s['curAfter'] == true;
    // Left-to-right marks keep the sign and the number together inside Arabic text.
    if (isAr) return after ? '\u200e$lead$x\u200e\u00a0$c' : '\u200e$lead$c$x\u200e';
    return lead + (after ? '$x $c' : '$c$x');
  }

  /* categories */
  Json cat(String? id) =>
      categories.cast<Json>().where((c) => c['id'] == id).firstOrNull ??
      categories.cast<Json>().where((c) => c['id'] == 'other_exp').firstOrNull ??
      {'id': '?', 'name': '?', 'icon': '❔', 'color': '#64748b', 'type': 'expense'};
  List<Json> cats(String type) => [for (final c in categories) if (c['type'] == type) c as Json];

  /// Built-in categories are translated unless the user renamed them.
  String cname(Json c) => _baseNames[c['id']] == c['name'] ? t(c['name']) : c['name'];

  /* months */
  static String recMonth(Json t) => (t['recMonth'] as String?) ?? monthOf(t['date']);
  bool _activeIn(Json r, String m) =>
      (r['startMonth'] as String).compareTo(m) <= 0 && ((r['endMonth'] ?? '') == '' || m.compareTo(r['endMonth']) <= 0) && !((r['skip'] as List?) ?? const []).contains(m);
  Set<String> _recorded() => {for (final t in txns) if (t['recId'] != null) '${t['recId']}|${recMonth(t)}'};

  /// Future months also show the repeating items expected then. They are not stored until the month starts.
  List<Json> txIn(String m) => _memo.putIfAbsent('t$m', () {
        final l = [for (final t in txns) if ((t['date'] as String).startsWith(m)) t as Json];
        if (m.compareTo(curMonth()) > 0) {
          final done = _recorded();
          for (final r in recurring) {
            if (_activeIn(r, m) && !done.contains('${r['id']}|$m')) {
              l.add({'id': 'x-${r['id']}', 'type': r['type'], 'amount': r['amount'], 'catId': r['catId'], 'note': r['note'], 'date': dayInMonth(m, (r['day'] as num).toInt()), 'recId': r['id'], 'expected': true});
            }
          }
        }
        return l;
      }) as List<Json>;
  num _total(String m, String type) =>
      _memo.putIfAbsent('$type$m', () => r2(sum(txIn(m).where((t) => t['type'] == type).map((t) => t['amount'] as num)))) as num;
  num income(String m) => _total(m, 'income');
  num expense(String m) => _total(m, 'expense');
  num spentIn(String m, String cid) =>
      r2(sum(txIn(m).where((t) => t['type'] == 'expense' && t['catId'] == cid).map((t) => t['amount'] as num)));

  /// Adds the repeating items that are due, up to this month. Returns true when something was added.
  bool genRecurring() {
    final cm = curMonth(), done = _recorded();
    var added = false;
    for (final r in recurring) {
      for (String m = r['startMonth']; m.compareTo(cm) <= 0; m = addMonths(m, 1)) {
        if (!_activeIn(r, m) || !done.add('${r['id']}|$m')) continue;
        txns.add(<String, dynamic>{'id': uid(), 'type': r['type'], 'amount': r['amount'], 'catId': r['catId'], 'note': r['note'], 'date': dayInMonth(m, (r['day'] as num).toInt()), 'recId': r['id'], 'recMonth': m});
        added = true;
      }
    }
    if (added) changed();
    return added;
  }

  /* goals */
  static bool isOpen(Json g) => !((g['target'] as num) > 0);
  static Json? ruleFor(Json g, String m) {
    Json? r;
    for (final a in g['alloc']) {
      if ((a['from'] as String).compareTo(m) <= 0 && (r == null || (a['from'] as String).compareTo(r['from']) >= 0)) r = a;
    }
    return r;
  }

  /// The target that applied in a given month, so changing it never rewrites earlier months.
  static num _capFor(Json g, String m) {
    Json? r;
    for (final t in (g['targets'] as List?) ?? const []) {
      if ((t['from'] as String).compareTo(m) <= 0 && (r == null || (t['from'] as String).compareTo(r['from']) >= 0)) r = t;
    }
    final num v = r != null ? r['value'] : g['target'];
    return v > 0 ? v : double.infinity;
  }

  num _planned(Json g, String m) {
    final r = ruleFor(g, m);
    if (r == null || (m.compareTo(curMonth()) > 0 && income(m) <= 0)) return 0;
    return r['type'] == 'percent' ? income(m) * (r['value'] as num) / 100 : r['value'];
  }

  /// Walks a goal month by month: deposits, then the automatic share of income (capped at the target), then withdrawals.
  GoalState goalCalc(Json g, String upto) => _memo.putIfAbsent('g${g['id']}$upto', () {
        num saved = (g['initial'] as num?) ?? 0, low = 0;
        final months = <String, GoalMonth>{};
        for (String m = g['startMonth']; m.compareTo(upto) <= 0; m = addMonths(m, 1)) {
          final mv = [for (final a in g['adjust']) if ((a['date'] as String).startsWith(m)) a['amount'] as num];
          final dep = sum(mv.where((x) => x > 0)), adj = r2(sum(mv));
          final a = r2(math.max<num>(0, math.min<num>(_planned(g, m), _capFor(g, m) - saved - dep)));
          months[m] = GoalMonth(a, adj);
          saved += a + adj;
          if (saved < low) low = saved;
        }
        return GoalState(r2(saved), months, r2(low));
      }) as GoalState;
  GoalMonth goalMonth(Json g, String m) =>
      m.compareTo(g['startMonth']) < 0 ? const GoalMonth(0, 0) : goalCalc(g, m).months[m]!;
  num goalOut(String m) => r2(sum(goals.map((g) {
        final x = goalMonth(g, m);
        return x.alloc + x.adj;
      })));
  num goalSaved(Json g) => goalCalc(g, curMonth()).saved;
  num left(String m) => r2(income(m) - expense(m) - goalOut(m));
  int daysLeft() => daysIn(curMonth()) - clock().day + 1;

  /* descriptions */
  List<Json> sameDesc(String text, String type) {
    final k = norm(text).trim();
    return [for (final t in txns) if (t['type'] == type && norm(t['note']).trim() == k) t as Json];
  }

  int renameDesc(String from, String type, String to) {
    final k = norm(from).trim();
    var n = 0;
    for (final x in txns) {
      if (x['type'] == type && norm(x['note']).trim() == k) {
        x['note'] = to;
        n++;
      }
    }
    for (final x in recurring) {
      if (x['type'] == type && norm(x['note']).trim() == k) x['note'] = to;
    }
    changed();
    return n;
  }

  /// All descriptions in use, one per spelling-tolerant form.
  List<Suggestion> descriptions({String? type}) {
    final m = <String, Suggestion>{};
    for (final t in txns) {
      if (type != null && t['type'] != type) continue;
      final text = ((t['note'] as String?) ?? '').trim(), k = norm(text).trim();
      if (k.isEmpty) continue;
      final String date = t['date'];
      final o = m.putIfAbsent('${t['type']}|$k', () => Suggestion(text, k, t['catId'], '', 0, t['type'] == 'income' ? 1 : 0));
      o.count++;
      if (date.compareTo(o.date) >= 0) {
        o
          ..date = date
          ..text = text
          ..catId = t['catId'];
      }
    }
    return m.values.toList();
  }

  /// Earlier descriptions matching what is typed: whole-text matches first, then on any word; most used, then most recent.
  List<Suggestion> suggest(String typed, String type) {
    final q = norm(typed);
    if (q.trim().isEmpty) return [];
    int rank(String k) {
      if (k.startsWith(q)) return 0;
      final w = k.split(' ');
      for (var i = 0; i < w.length; i++) {
        final rest = w.sublist(i).join(' ');
        if (rest.startsWith(q) || rest.replaceFirst(RegExp('^ال'), '').startsWith(q)) return 1;
      }
      return 2;
    }

    final l = descriptions(type: type);
    for (final x in l) {
      x.rank = rank(x.key);
    }
    l.removeWhere((x) => x.rank > 1);
    l.sort((a, b) {
      if (a.rank != b.rank) return a.rank - b.rank;
      if (a.count != b.count) return b.count - a.count;
      final d = b.date.compareTo(a.date);
      return d != 0 ? d : a.key.compareTo(b.key);
    });
    return l.take(5).toList();
  }

  /// The rest of the best suggestion, shown in grey after what is typed (like a spreadsheet cell).
  static String completion(String typed, Suggestion? s) =>
      s != null && s.rank == 0 && s.text.length > typed.length && norm(typed).length == typed.length && s.key.length == s.text.length
          ? s.text.substring(typed.length)
          : '';

  /* quick entry: "خمسين جنيه أكل", "50 taxi yesterday" */
  Quick parseQuick(String text) {
    const dig = r'\d٠-٩۰-۹';
    final tok = RegExp('^([\\\$€£]?)([$dig][$dig.,٫٬]*)([^$dig.,٫٬].*)?\$');
    final raw = <String>[];
    for (final w in text.trim().split(RegExp(r'\s+'))) {
      if (w.isEmpty) continue;
      final m = tok.firstMatch(w);
      m == null ? raw.add(w) : raw.addAll([m[1], m[2], m[3]].whereType<String>().where((x) => x.isNotEmpty));
    }
    const punct = '،,.!?؟:;"\'«»()';
    final k = [
      for (final w in raw)
        norm(w).trim().replaceAll(RegExp('^[${RegExp.escape(punct)}]+|[${RegExp.escape(punct)}]+\$'), '')
    ];
    final n = k.length, used = List.filled(n, false), runs = <_Run>[];
    String at(int i) => i >= 0 && i < n ? k[i] : '';
    for (var i = 0; i < n; i++) {
      var o = _read(k[i]);
      if (o == null || o.frac > 0) continue;
      final from = i, price = o.price;
      num total = 0, cur = 0, last = 0;
      var any = false, j = i;
      for (; j < n; j++) {
        var and = false;
        o = _read(k[j]);
        if (j > from && (k[j] == 'و' || k[j] == 'and') && at(j + 1) != '' && _read(at(j + 1)) != null) {
          and = true;
          j++;
          o = _read(k[j]);
        }
        if (o == null || (j > from && o.price)) {
          if (and) j--;
          break;
        }
        and = and || o.and;
        if (o.kilo) {
          total += (cur == 0 ? 1 : cur) * 1000;
          cur = 0;
          last = 1000;
        } else if (o.hundred) {
          cur = (cur == 0 ? 1 : cur) * 100;
          last = 100;
        } else if (o.frac > 0) {
          if (!any || !and) break;
          cur += o.frac * (last >= 1000 ? 1000 : last >= 100 && cur % 100 == 0 ? 100 : 1);
          j++;
          break;
        } else {
          final en = RegExp('^[a-z]').hasMatch(k[j]);
          if (any && !and && !(cur >= 20 && cur < 100 && cur % 10 == 0 && o.v < 10 && en) && !(cur >= 100 && en) && !(o.v == 100 && cur > 2 && cur < 10)) break;
          if (o.v == 100 && cur > 2 && cur < 10 && !and) {
            cur *= 100;
          } else {
            cur += o.v;
          }
          last = o.v;
        }
        any = true;
      }
      final v = r2(total + cur);
      if (any && v > 0) {
        final cash = _money.hasMatch(at(j)) || RegExp(r'^[$€£]$').hasMatch(at(from - 1));
        runs.add(_Run(from, j, v, cash ? 3 : price || at(from - 1) == 'ب' || at(from - 1) == 'for' ? 2 : 1));
      }
      i = math.max(i, j - 1);
    }
    _Run? best;
    for (final r in runs) {
      if (best == null || r.score > best.score || (r.score == best.score && r.v > best.v)) best = r;
    }
    num amount = 0;
    if (best != null) {
      amount = best.v;
      for (var i = best.from; i < best.to; i++) {
        used[i] = true;
      }
      if (_money.hasMatch(at(best.to))) {
        used[best.to] = true;
        final h = RegExp(r'^ونصف?$').hasMatch(at(best.to + 1)) ? .5 : at(best.to + 1) == 'وربع' ? .25 : 0;
        if (h > 0) {
          amount = r2(amount + h);
          used[best.to + 1] = true;
        }
      }
      if (RegExp(r'^([$€£]|ب|for)$').hasMatch(at(best.from - 1))) used[best.from - 1] = true;
    }
    final q = Quick()..amount = amount;
    String back(int d) {
      final x = clock();
      return isoDay(DateTime(x.year, x.month, x.day - d));
    }

    for (var i = 0; i < n; i++) {
      if (used[i]) continue;
      final w = k[i];
      if (RegExp(r'^(امبارح|مبارح|امس|yesterday)$').hasMatch(w)) {
        final two = RegExp(r'^(اول|اولت)$').hasMatch(at(i - 1));
        q.date = back(two ? 2 : 1);
        used[i] = true;
        if (two) used[i - 1] = true;
      } else if (RegExp(r'^(النهارده|انهارده|النهاردا|اليوم|today)$').hasMatch(w)) {
        q.date = today();
        used[i] = true;
      }
      if (_incomeWord.hasMatch(w)) q.type = 'income';
      if (_fillerWord.hasMatch(w)) used[i] = true;
    }
    final rest = [for (var i = 0; i < n; i++) if (!used[i]) i];
    while (rest.isNotEmpty && _edgeWord.hasMatch(k[rest.first])) {
      rest.removeAt(0);
    }
    while (rest.isNotEmpty && _edgeWord.hasMatch(k[rest.last])) {
      rest.removeLast();
    }
    var note = rest.map((i) => raw[i]).join(' ').replaceFirst(RegExp(r'[،,.!؟?]+$'), '');
    String bare(String w) => w.replaceFirst(RegExp('^(وال|بال|فال|ال)'), '').replaceFirst(RegExp('^لل'), '');
    final ws = {for (final i in rest) ...[k[i], bare(k[i]), k[i].replaceFirst(RegExp('^ل'), '')]};
    bool has(String id) => cats(q.type).any((c) => c['id'] == id);
    var catId = '';
    if (note.isNotEmpty) {
      Json? old;
      for (final t in sameDesc(note, q.type)) {
        if (old == null || (t['date'] as String).compareTo(old['date']) > 0) old = t;
      }
      if (old != null && has(old['catId'])) {
        catId = old['catId'];
        note = (old['note'] as String).trim();
      }
    }
    if (catId == '') {
      for (final c in cats(q.type)) {
        if ((c['id'] as String).startsWith('other_')) continue;
        final hit = [c['name'] as String, cname(c)].any((x) {
          final b = bare(norm(x).trim());
          return b.isNotEmpty && (ws.contains(b) || (b.contains(' ') && norm(note).contains(b)));
        });
        if (hit) {
          catId = c['id'];
          break;
        }
      }
    }
    if (catId == '') {
      for (final e in _words.entries) {
        if (has(e.key) && e.value.split(' ').any(ws.contains)) {
          catId = e.key;
          break;
        }
      }
    }
    if (catId == '' && q.type == 'income' && ws.any((w) => w == 'مرتبي' || w == 'راتبي') && has('salary')) catId = 'salary';
    if (catId == '') catId = q.type == 'income' ? 'other_inc' : 'other_exp';
    final cc = cat(catId);
    if (note.isNotEmpty && [cc['name'] as String, cname(cc)].any((x) => norm(x).trim() == norm(note).trim())) note = '';
    return q
      ..catId = catId
      ..note = note;
  }
}

class _Run {
  _Run(this.from, this.to, this.v, this.score);
  final int from, to, score;
  final num v;
}

class _Tok {
  const _Tok({this.v = 0, this.kilo = false, this.hundred = false, this.frac = 0, this.and = false, this.price = false});
  final num v, frac;
  final bool kilo, hundred, and, price;
  _Tok copy({bool and = false, bool price = false}) => _Tok(v: v, kilo: kilo, hundred: hundred, frac: frac, and: and, price: price);
}

_Tok? _one(String x) {
  if (RegExp(r'^\d[\d.,]*$').hasMatch(x)) return _Tok(v: parseAmt(x));
  final n = _numbers[x];
  if (n != null) return _Tok(v: n);
  if (RegExp(r'^(الف|الاف|تلاف|ءالاف|thousand|k)$').hasMatch(x)) return const _Tok(kilo: true);
  if (x == 'hundred') return const _Tok(hundred: true);
  if (x == 'نص' || x == 'نصف') return const _Tok(frac: .5);
  if (x == 'ربع') return const _Tok(frac: .25);
  return null;
}

/// Reads one word as a number; a leading "و" joins it to the previous one and a leading "ب" marks a price.
_Tok? _read(String w) {
  if (w.isEmpty) return null;
  final o = _one(w);
  if (o != null) return o;
  if (w.startsWith('و')) {
    final x = _one(w.substring(1));
    if (x != null) return x.copy(and: true);
  }
  if (w.startsWith('ب') && w.length > 2) {
    final x = _one(w.substring(1));
    if (x != null) return x.copy(price: true);
  }
  return null;
}

final _money = RegExp(r'^(جنيه|جنيهات|جنيها|ج|جم|ج\.م|egp|le|pounds?|ريال|ريالات|درهم|دراهم|دينار|دنانير|دولار|دولارات|يورو|dollars?|euros?|riyals?|dirhams?|[$€£])$');
final _incomeWord = RegExp(r'^(مرتب|راتب|مرتبي|راتبي|قبضت|قبض|استلمت|وصلني|جالي|جاني|حولولي|دخل|ايراد|عيديه|salary|income|received|earned|wage)$');
final _fillerWord = RegExp(r'^(صرفت|دفعت|اشتريت|سجل|سجلي|ضيف|مصروف|مصاريف|دخل|قبضت|استلمت|وصلني|جالي|جاني|spent|paid|bought|received|earned|income|expense)$');
final _edgeWord = RegExp(r'^(علي|في|من|ل|ب|و|عن|on|for|the|a|an|to|from|and|in)$');

const Map<String, num> _numbers = {
  'صفر': 0, 'zero': 0,
  'واحد': 1, 'واحده': 1, 'one': 1,
  'اتنين': 2, 'اثنين': 2, 'two': 2,
  'تلاته': 3, 'ثلاثه': 3, 'تلات': 3, 'ثلاث': 3, 'تلت': 3, 'three': 3,
  'اربعه': 4, 'اربع': 4, 'four': 4,
  'خمسه': 5, 'خمس': 5, 'five': 5,
  'سته': 6, 'ست': 6, 'six': 6,
  'سبعه': 7, 'سبع': 7, 'seven': 7,
  'تمانيه': 8, 'ثمانيه': 8, 'تمنيه': 8, 'تمن': 8, 'تمان': 8, 'ثماني': 8, 'eight': 8,
  'تسعه': 9, 'تسع': 9, 'nine': 9,
  'عشره': 10, 'عشر': 10, 'ten': 10,
  'حداشر': 11, 'احداشر': 11, 'eleven': 11,
  'اتناشر': 12, 'اطناشر': 12, 'twelve': 12,
  'تلتاشر': 13, 'تلاتاشر': 13, 'تلطاشر': 13, 'thirteen': 13,
  'اربعتاشر': 14, 'اربعطاشر': 14, 'fourteen': 14,
  'خمستاشر': 15, 'خمسطاشر': 15, 'fifteen': 15,
  'ستاشر': 16, 'سطاشر': 16, 'sixteen': 16,
  'سبعتاشر': 17, 'سبعطاشر': 17, 'seventeen': 17,
  'تمنتاشر': 18, 'تمنطاشر': 18, 'eighteen': 18,
  'تسعتاشر': 19, 'تسعطاشر': 19, 'nineteen': 19,
  'عشرين': 20, 'عشرون': 20, 'twenty': 20,
  'تلاتين': 30, 'ثلاثين': 30, 'ثلاثون': 30, 'thirty': 30,
  'اربعين': 40, 'اربعون': 40, 'forty': 40,
  'خمسين': 50, 'خمسون': 50, 'fifty': 50,
  'ستين': 60, 'ستون': 60, 'sixty': 60,
  'سبعين': 70, 'سبعون': 70, 'seventy': 70,
  'تمانين': 80, 'ثمانين': 80, 'ثمانون': 80, 'eighty': 80,
  'تسعين': 90, 'تسعون': 90, 'ninety': 90,
  'ميه': 100, 'مايه': 100, 'مائه': 100, 'مئه': 100, 'ميت': 100,
  'ميتين': 200, 'مئتين': 200, 'مائتين': 200,
  'تلتميه': 300, 'تلاتميه': 300, 'ثلاثميه': 300, 'ثلاثمائه': 300, 'ثلاثمئه': 300, 'تلتمايه': 300,
  'ربعميه': 400, 'اربعميه': 400, 'اربعمائه': 400, 'اربعمئه': 400, 'ربعمايه': 400,
  'خمسميه': 500, 'خمسمائه': 500, 'خمسمئه': 500, 'خمسمايه': 500,
  'ستميه': 600, 'ستمائه': 600, 'ستمئه': 600, 'ستمايه': 600,
  'سبعميه': 700, 'سبعمائه': 700, 'سبعمئه': 700, 'سبعمايه': 700,
  'تمنميه': 800, 'تمانميه': 800, 'ثمانميه': 800, 'ثمانمائه': 800, 'ثمانمئه': 800, 'تمنمايه': 800,
  'تسعميه': 900, 'تسعمائه': 900, 'تسعمئه': 900, 'تسعمايه': 900,
  'الفين': 2000,
};

const Map<String, String> _words = {
  'food':
      'اكل غدا غداء عشا عشاء فطار فطور قهوه شاي عصير مطعم كشري فول طعميه بيتزا برجر شاورما سندوتش ساندوتش كافيه food lunch dinner breakfast coffee tea restaurant pizza burger',
  'groceries':
      'بقاله سوبرماركت ماركت خضار فاكهه لحمه فراخ سمك عيش لبن جبنه بيض رز زيت سكر groceries supermarket market milk bread vegetables',
  'shopping':
      'هدوم لبس ملابس جزمه كوتشي قميص بنطلون فستان شنطه تسوق shopping clothes shoes shirt',
  'rent':
      'ايجار rent',
  'transport':
      'مواصلات تاكسي اوبر كريم مترو اتوبيس ميكروباص بنزين سولار جراج توكتوك قطر taxi uber careem metro bus fuel petrol parking train',
  'health':
      'دكتور دوا دواء ادويه صيدليه علاج كشف تحاليل اشعه مستشفي doctor pharmacy medicine hospital dentist',
  'fun':
      'سينما فسحه خروجه نتفليكس بلايستيشن كوره cinema movie netflix game games',
  'education':
      'مدرسه كورس درس دروس كتاب كتب جامعه course school book books university',
  'bills':
      'فاتوره فواتير كهربا كهرباء مياه ميه غاز نت انترنت تليفون موبايل شحن رصيد قسط bill bills electricity water internet phone gas',
  'salary':
      'مرتب راتب قبض salary wage',
  'freelance':
      'فريلانس freelance',
  'gift':
      'هديه عيديه gift',
};
