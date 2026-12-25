/// Reads income, expenses and goals from an Excel workbook and works out what would change.
///
/// Lines with a code belong to a known record: they update it. Lines without one are compared with what is
/// already there: the same is skipped, nearly the same is left for the person to decide, the rest is new.
/// Nothing is ever deleted, and nothing changes until [ImportPlan.apply].
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'core.dart';
import 'strings.dart';

class ImportError implements Exception {
  const ImportError(this.message);
  final String message;
}

/* ---------- reading the file ---------- */
class _Tag {
  _Tag(this.name, this.attrs, this.start, this.end, this.closing, this.single);
  final String name, attrs;
  final int start, end;
  final bool closing, single;
  String? attr(String k) {
    final m = RegExp('(?:^|[\\s:])$k\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')').firstMatch(attrs);
    return m == null ? null : _plain(m[1] ?? m[2]!);
  }
}

String _plain(String s) => !s.contains('&')
    ? s
    : s.replaceAllMapped(RegExp('&(#x?[0-9a-fA-F]+|[a-z]+);'), (m) {
        final e = m[1]!;
        if (!e.startsWith('#')) return const {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'"}[e] ?? m[0]!;
        final n = e.startsWith('#x') ? int.tryParse(e.substring(2), radix: 16) : int.tryParse(e.substring(1));
        return n == null || n > 0x10ffff ? '' : String.fromCharCode(n);
      });

final _tagRe = RegExp('<(/?)(?:[\\w.-]+:)?([\\w.-]+)((?:\\s+[\\w:.-]+\\s*=\\s*(?:"[^"]*"|\'[^\']*\'))*)\\s*(/?)>');
Iterable<_Tag> _tags(String xml) => _tagRe.allMatches(xml).map((m) => _Tag(m[2]!, m[3]!, m.start, m.end, m[1] == '/', m[4] == '/'));

typedef Sheet = List<(int, Map<int, Object>)>;

/// Every sheet as rows of cells: numbers stay numbers, everything else is text.
(List<Sheet>, bool) readWorkbook(Uint8List bytes) {
  const wrong = ImportError('This is not an Excel file (.xlsx). In Excel, use Save As and choose .xlsx.');
  if (bytes.length > 20 * 1024 * 1024) throw const ImportError('The file is too big.');
  if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4b) throw wrong;
  final files = <String, String>{};
  try {
    for (final f in ZipDecoder().decodeBytes(bytes)) {
      final n = f.name.replaceAll('\\', '/').replaceFirst(RegExp('^/'), '');
      if (!f.isFile || !n.startsWith('xl/') || !(n.endsWith('.xml') || n.endsWith('.rels'))) continue;
      if (f.size > 150 * 1024 * 1024) throw const ImportError('The file is too big.');
      files[n] = utf8.decode(f.content as List<int>, allowMalformed: true);
    }
  } on ImportError {
    rethrow;
  } catch (_) {
    throw wrong;
  }
  final book = files['xl/workbook.xml'];
  if (book == null) throw wrong;

  final shared = <String>[];
  final ss = files['xl/sharedStrings.xml'];
  if (ss != null) {
    var buf = StringBuffer(), at = -1, phonetic = false;
    for (final g in _tags(ss)) {
      if (g.name == 'si') {
        if (g.single) shared.add('');
        if (!g.closing) buf = StringBuffer();
        if (g.closing) shared.add('$buf');
      } else if (g.name == 'rPh') {
        phonetic = !g.closing && !g.single;
      } else if (g.name == 't' && !g.single && !phonetic) {
        if (g.closing) {
          if (at >= 0) buf.write(_plain(ss.substring(at, g.start)));
          at = -1;
        } else {
          at = g.end;
        }
      }
    }
  }
  final links = {
    for (final g in _tags(files['xl/_rels/workbook.xml.rels'] ?? ''))
      if (g.name == 'Relationship') g.attr('Id'): g.attr('Target') ?? ''
  };
  final sheets = <Sheet>[];
  var old1904 = false;
  for (final g in _tags(book)) {
    if (g.name == 'workbookPr') old1904 = ['1', 'true'].contains(g.attr('date1904'));
    if (g.name != 'sheet' || g.closing) continue;
    final target = links[RegExp(':id\\s*=\\s*["\']([^"\']*)').firstMatch(g.attrs)?[1]] ?? '';
    final xml = files[target.startsWith('/') ? target.substring(1) : 'xl/$target'];
    if (xml != null) sheets.add(_sheet(xml, shared));
  }
  return (sheets, old1904);
}

Sheet _sheet(String xml, List<String> shared) {
  final Sheet out = [];
  var cells = <int, Object>{}, row = 0, col = -1, type = '', at = -1;
  final buf = StringBuffer();
  void cell() {
    final v = '$buf';
    if (v.trim().isEmpty) return;
    if (type == 's') {
      final i = int.tryParse(v.trim()) ?? -1;
      if (i >= 0 && i < shared.length && shared[i].trim().isNotEmpty) cells[col] = shared[i];
    } else if (type == '' || type == 'n') {
      cells[col] = num.tryParse(v.trim()) ?? v;
    } else if (type != 'e') {
      cells[col] = v;
    }
  }

  for (final g in _tags(xml)) {
    switch (g.name) {
      case 'row':
        if (!g.closing) {
          row = int.tryParse(g.attr('r') ?? '') ?? row + 1;
          cells = {};
          col = -1;
        }
        if (g.closing && cells.isNotEmpty) out.add((row, cells));
      case 'c':
        if (!g.closing) {
          final ref = RegExp('^[A-Z]+').firstMatch(g.attr('r') ?? '')?[0];
          col = ref == null ? col + 1 : ref.codeUnits.fold(0, (a, c) => a * 26 + c - 64) - 1;
          type = g.attr('t') ?? '';
          buf.clear();
        } else {
          cell();
        }
      case 'v' || 't':
        if (g.single) break;
        if (g.closing) {
          if (at >= 0) buf.write(_plain(xml.substring(at, g.start)));
          at = -1;
        } else {
          at = g.end;
        }
    }
  }
  return out;
}

/* ---------- understanding the cells ---------- */
String _text(Object? v) => v == null ? '' : (v is num ? numText(v) : '$v').replaceAll(RegExp(r'\s+'), ' ').trim();
String _key(Object? v) => norm(_text(v)).trim();

/// An amount with its sign; null when the cell is not a number.
num? _amount(Object? v) {
  if (v is num) return v.isFinite && v.abs() < 1e13 ? r2(v) : null;
  final s = latin(_text(v)).replaceAll(RegExp('[\u200e\u200f]'), '');
  if (!RegExp(r'\d').hasMatch(s) || RegExp(r'\d\s*[/:]\s*\d').hasMatch(s)) return null;
  final n = parseAmt(s);
  return RegExp(r'^\s*[-−(]').hasMatch(s) ? -n : n;
}

const _months = {
  'يناير': 1, 'فبراير': 2, 'مارس': 3, 'ابريل': 4, 'مايو': 5, 'يونيو': 6, 'يوليو': 7, 'اغسطس': 8, 'سبتمبر': 9, 'اكتوبر': 10, 'نوفمبر': 11, 'ديسمبر': 12, //
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

String? _day(int y, int m, int d) {
  if (y < 100) y += 2000;
  if (y < 1970 || y > 2199 || m < 1 || m > 12 || d < 1) return null;
  final month = '$y-${pad(m)}';
  return d > daysIn(month) ? null : '$month-${pad(d)}';
}

/// Excel's own dates, "2026-12-25", "25/12/2026" (day first) and "25 ديسمبر 2026".
String? _date(Object? v, bool old1904) {
  if (v is num) {
    if (v < 20000 || v > 110000) return null;
    final d = DateTime.utc(1899, 12, 30).add(Duration(days: v.floor() + (old1904 ? 1462 : 0)));
    return _day(d.year, d.month, d.day);
  }
  final s = _key(v).replaceAll(RegExp('[\u200e\u200f]'), '');
  var m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:[t ].*)?$').firstMatch(s);
  if (m != null) return _day(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})(?: .*)?$').firstMatch(s);
  if (m != null) return _day(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  m = RegExp(r'(\d{1,2})[ -]([^\d\s-]+)[ -](\d{4})').firstMatch(s);
  if (m == null) return null;
  final name = m[2]!, month = _months[name] ?? (name.length > 3 ? _months[name.substring(0, 3)] : null);
  return month == null ? null : _day(int.parse(m[3]!), month, int.parse(m[1]!));
}

/// A month: "2027-12", "12/2027" or any date in it.
String? _month(Object? v, bool old1904) {
  final s = _key(v);
  var m = RegExp(r'^(\d{4})[-/](\d{1,2})$').firstMatch(s);
  String? d;
  if (m != null) {
    d = _day(int.parse(m[1]!), int.parse(m[2]!), 1);
  } else if ((m = RegExp(r'^(\d{1,2})[-/](\d{4})$').firstMatch(s)) != null) {
    d = _day(int.parse(m![2]!), int.parse(m[1]!), 1);
  } else {
    d = _date(v, old1904);
  }
  return d == null ? null : monthOf(d);
}

const _heads = {
  'date': ['Date', 'تاريخ', 'اليوم', 'day'],
  'note': ['Description', 'Note', 'وصف', 'البيان', 'بيان', 'ملاحظات', 'التفاصيل', 'details', 'notes'],
  'cat': ['Category', 'التصنيف', 'تصنيف', 'فئه', 'القسم'],
  'income': ['Income', 'انكم', 'دخل', 'ايراد', 'ايرادات', 'الايرادات', 'incomes'],
  'expense': ['Expenses', 'Expense', 'مصاريف', 'مصروف', 'المصروفات', 'مصروفات', 'اكسبنسز'],
  'goal': ['Goals', 'اهداف', 'جولز'],
  'type': ['Type', 'نوع'],
  'amount': ['Amount', 'مبلغ', 'السعر', 'سعر', 'القيمه', 'price', 'value'],
  'code': ['Code (do not change)', 'code', 'كود', 'الكود'],
};
const _goalHeads = {
  'name': ['Goal name', 'Goal', 'هدف', 'اسم الهدف', 'Name'],
  'target': ['Target amount', 'target', 'المطلوب', 'المستهدف'],
  'share': ['Monthly share', 'النصيب', 'شهريا', 'monthly'],
  'shareType': ['Share type', 'النوع', 'type'],
  'initial': ['Saved before the app', 'Already saved', 'رصيد البدايه'],
  'start': ['Start month', 'البدايه', 'start'],
  'deadline': ['Deadline', 'الموعد', 'الموعد النهائي'],
  'code': ['Code (do not change)', 'code', 'الكود'],
};

String _bare(Object? v) => _key(v).replaceFirst(RegExp('^ال'), '');

/// Which column holds what, by its heading in either language, with or without "ال".
Map<String, int> _columns(Map<int, Object> row, Map<String, List<String>> names) {
  final out = <String, int>{};
  for (final e in row.entries) {
    if (e.value is num) continue;
    final h = _bare(_text(e.value).replaceAll(RegExp(r'\([^)]*\)'), '')), full = _bare(e.value);
    for (final n in names.entries) {
      if (out.containsKey(n.key)) continue;
      if (n.value.expand((x) => [x, if (arStrings[x] != null) arStrings[x]!]).any((x) => _bare(x) == h || _bare(x) == full)) {
        out[n.key] = e.key;
        break;
      }
    }
  }
  return out;
}

/* ---------- the plan ---------- */
enum ImportStep { add, edit, ask }

enum Choice { edit, add, skip }

/// One income, expense or goal movement, from the file or from the app.
class Rec {
  Rec({required this.type, required this.group, required this.amount, required this.date, required this.note, this.id = '', this.row = 0});
  final String type, date, note;

  /// The category's id, or the goal's.
  final String group;
  final num amount;
  final int row;
  String id;
  bool same(Rec o) => sameDay(o) && amount == o.amount && norm(note).trim() == norm(o.note).trim();
  bool sameDay(Rec o) => type == o.type && group == o.group && date == o.date;
  bool exactly(Rec o) => sameDay(o) && amount == o.amount && note == o.note;
}

class ImportItem {
  ImportItem(this.step, this.rec, [this.old]);
  final ImportStep step;
  final Rec rec;
  final Rec? old;
  bool on = true;
  Choice? choice;
}

class GoalChange {
  GoalChange(this.goal, this.isNew, this.what);

  /// The goal as it would be after the import.
  final Json goal;
  final bool isNew;
  final List<String> what;
  bool on = true;
}

class ImportPlan {
  final items = <ImportItem>[];
  final goals = <GoalChange>[];
  final problems = <String>[];

  /// Lines already in the app, monthly shares (worked out by the app), and lines whose category is unknown.
  int same = 0, shares = 0, unknown = 0;
  Iterable<ImportItem> of(ImportStep s) => items.where((x) => x.step == s);
  bool get undecided => of(ImportStep.ask).any((x) => x.choice == null);
  int get count => goals.where((g) => g.on).length + items.where((x) => x.step == ImportStep.ask ? x.choice == Choice.edit || x.choice == Choice.add : x.on).length;
}

bool _isId(String v) => v.isNotEmpty && v.length <= 60 && RegExp(r'^[\w-]+$').hasMatch(v);

ImportPlan planImport(Budget b, Uint8List bytes) {
  final (sheets, old1904) = readWorkbook(bytes);
  final plan = ImportPlan(), t = b.t, cm = curMonth();
  void problem(int row, String text) => plan.problems.add('${t('Line {0}', [row])}: $text');

  final main = <(Sheet, int, Map<String, int>)>[], goalSheets = <(Sheet, int, Map<String, int>)>[];
  for (final s in sheets) {
    for (final (i, r) in s.indexed.take(30)) {
      final c = _columns(r.$2, _heads);
      if (c.containsKey('date') && (c.containsKey('income') || c.containsKey('expense') || c.containsKey('goal') || c.containsKey('amount'))) {
        main.add((s, i, c));
        break;
      }
      final g = _columns(r.$2, _goalHeads);
      if (g.containsKey('name') && (g.containsKey('target') || g.containsKey('share'))) {
        goalSheets.add((s, i, g));
        break;
      }
    }
  }
  if (main.isEmpty && goalSheets.isEmpty) throw const ImportError('The columns were not found. The sheet needs a heading row with: date, description, category, income, expenses.');

  /* goals first, since movements refer to them */
  final byName = <String, Json>{for (final g in b.goals) _key(g['name']): g}, seenGoals = <String>{};
  final byId = <String, Json>{for (final g in b.goals) g['id']: g};
  for (final (s, h, c) in goalSheets) {
    for (final (row, cells) in s.skip(h + 1)) {
      Object? at(String k) => c[k] == null ? null : cells[c[k]];
      final name = _text(at('name'));
      if (name.isEmpty) continue;
      Json hidden = {};
      try {
        hidden = Map<String, dynamic>.from(jsonDecode('${at('code')}'));
      } catch (_) {}
      final hid = hidden['id'];
      final old = (hid is String && !seenGoals.contains(hid) ? byId[hid] : null) ?? byName[_key(name)];
      final target = c['target'] == null ? null : at('target') == null ? 0 : _amount(at('target'));
      final share = at('share') == null ? null : _amount(at('share'));
      final kind = _key(at('shareType')), percent = kind.isEmpty ? null : kind.contains('%') || kind.contains('نسبه') || kind.contains('percent');
      final initial = at('initial') == null ? null : _amount(at('initial'));
      final deadline = c['deadline'] == null ? null : at('deadline') == null ? '' : _month(at('deadline'), old1904);
      final start = _month(at('start'), old1904);
      if (name.length > 500 || (c['target'] != null && target == null) || (target ?? 0) < 0 || (at('share') != null && share == null) || (share ?? 0) < 0 || (initial ?? 0) < 0) {
        problem(row, t('The goal “{0}” has an amount that can’t be read.', [name]));
        continue;
      }
      if (c['deadline'] != null && deadline == null) {
        problem(row, t('The goal “{0}” has a deadline that can’t be read. Write it like 2027-12.', [name]));
        continue;
      }
      Json g;
      if (old != null) {
        if (!seenGoals.add(old['id'])) continue;
        g = jsonDecode(jsonEncode(old)) as Json;
      } else {
        final from = start != null && start.compareTo(cm) <= 0 ? start : cm;
        final fresh = <String, dynamic>{
          'id': uid(), 'name': name, 'icon': '🎯', 'color': '#7c3aed', 'target': target ?? 0, 'initial': initial ?? 0, 'deadline': (target ?? 0) > 0 ? deadline ?? '' : '', 'startMonth': from, //
          'alloc': <dynamic>[<String, dynamic>{'from': from, 'type': percent == false ? 'fixed' : 'percent', 'value': share ?? 0}], 'adjust': <dynamic>[], 'paused': false,
        };
        // A goal from another phone comes back with its icon and its earlier rules, when they are sound.
        g = {...fresh, for (final k in ['id', 'icon', 'color', 'startMonth', 'alloc', 'targets', 'paused', '_resume']) if (hidden[k] != null) k: hidden[k]};
        try {
          g = (clean(defaults()..['goals'] = [g], true)['goals'] as List).single;
          if (byId.containsKey(g['id'])) g['id'] = uid();
          if (_badStart(g['startMonth'], cm)) g = fresh;
        } catch (_) {
          g = fresh;
        }
      }
      final rule = Budget.ruleFor(g, cm), what = <String>[];
      void note(String label, Object a, Object z) => what.add('${t(label)}: ${b.isAr ? '$z ← $a' : '$z → $a'}');
      if (g['name'] != name) {
        note('Name', name, g['name']);
        g['name'] = name;
      }
      if (target != null && target != g['target']) {
        note('Target amount', b.fmt(target), b.fmt(g['target']));
        g['targets'] = <dynamic>[
          for (final x in (g['targets'] as List?) ?? [<String, dynamic>{'from': g['startMonth'], 'value': g['target']}])
            if (x['from'] != cm) x,
          <String, dynamic>{'from': cm, 'value': target},
        ];
        g['target'] = target;
        if (target == 0) g['deadline'] = '';
      }
      final String oldType = rule?['type'] ?? 'percent';
      final num oldValue = rule?['value'] ?? 0;
      final type = percent == null ? oldType : (percent ? 'percent' : 'fixed'), value = share ?? oldValue;
      if (type == 'percent' && value > 100) {
        problem(row, '$name: ${t('Percent must be 100 or less')}');
        continue;
      }
      if (value != oldValue || (value != 0 && type != oldType)) {
        String show(String ty, num v) => ty == 'percent' ? '${numText(v)}%' : b.fmt(v);
        note('Monthly share', show(type, value), show(oldType, oldValue));
        g['alloc'] = <dynamic>[for (final a in g['alloc']) if (a['from'] != cm) a, <String, dynamic>{'from': cm, 'type': type, 'value': value}];
        if (value > 0) g['paused'] = false;
      }
      if (initial != null && initial != ((g['initial'] as num?) ?? 0)) {
        note('Saved before the app', b.fmt(initial), b.fmt((g['initial'] as num?) ?? 0));
        g['initial'] = initial;
      }
      if (deadline != null && deadline != ((g['deadline'] as String?) ?? '') && !Budget.isOpen(g)) {
        note('Deadline', deadline.isEmpty ? '—' : b.monthLabel(deadline), (g['deadline'] ?? '') == '' ? '—' : b.monthLabel(g['deadline']));
        g['deadline'] = deadline;
      }
      byName[_key(name)] = g;
      if (old == null) {
        seenGoals.add(g['id']);
        byId[g['id']] = g;
        plan.goals.add(GoalChange(g, true, const []));
      } else if (what.isNotEmpty) {
        plan.goals.add(GoalChange(g, false, what));
      }
    }
  }

  /* what is already in the app, by code */
  final known = <String, Rec>{
    for (final x in b.txns) x['id']: Rec(id: x['id'], type: x['type'], group: x['catId'], amount: x['amount'], date: x['date'], note: _text(x['note'])),
    for (final g in b.goals)
      for (final a in g['adjust']) 'goal:${g['id']}:${a['id']}': Rec(id: 'goal:${g['id']}:${a['id']}', type: 'goal', group: g['id'], amount: a['amount'], date: a['date'], note: _text(a['note'])),
  };
  final names = <String, String>{}, builtIn = {for (final c in defaults()['categories']) c['id']: c['name']};
  for (final c in b.categories.reversed) {
    final String n = c['name'];
    for (final x in [n, if (builtIn[c['id']] == n) arStrings[n] ?? n]) {
      names['${c['type']}|${_key(x)}'] = c['id'];
    }
  }

  final pending = <Rec>[], used = <String>{};
  for (final (s, h, c) in main) {
    for (final (row, cells) in s.skip(h + 1)) {
      Object? at(String k) => c[k] == null ? null : cells[c[k]];
      var code = _text(at('code'));
      final date = _date(at('date'), old1904), money = {for (final k in ['income', 'expense', 'goal', 'amount']) if (RegExp(r'\d').hasMatch(latin(_text(at(k)))) && _amount(at(k)) != 0) k: _amount(at(k))};
      if (code.startsWith('share:')) {
        plan.shares++;
        continue;
      }
      if (money.isEmpty) continue;
      if (date == null) {
        // Totals and notes under the table have no date.
        final first = _key(cells[c['date']]);
        if (first.isEmpty && at('note') == null && at('cat') == null) continue;
        if (cells[c['date']] != null && code.isEmpty && RegExp('^(ال)?(اجمالي|مجموع|رصيد|باقي|total|balance|left|sum)').hasMatch(first)) continue;
        problem(row, t('The date can’t be read. Write it like 2026-12-25.'));
        continue;
      }
      if (money.length > 1) {
        problem(row, t('It has more than one amount. Put each on its own line.'));
        continue;
      }
      var kind = money.keys.first;
      final num? amount = money.values.first;
      if (kind == 'amount') {
        final ty = _key(at('type'));
        kind = RegExp('(دخل|ايراد|انكم|income)').hasMatch(ty) ? 'income' : RegExp('(هدف|goal)').hasMatch(ty) ? 'goal' : 'expense';
      }
      if (amount == null || (kind != 'goal' && amount < 0)) {
        problem(row, t('The amount can’t be read.'));
        continue;
      }
      final note = _text(at('note')), label = _text(at('cat'));
      String group;
      if (kind == 'goal') {
        final n = _key(label.replaceFirst(RegExp(r'^[^:]{1,12}:\s*'), ''));
        final codeGoal = code.startsWith('goal:') ? code.split(':')[1] : '';
        final g = byName[n] ?? byName[_key(label)] ?? byId[codeGoal];
        if (g == null) {
          problem(row, t('There is no goal called “{0}”. Add it to the Goals sheet first.', [label]));
          continue;
        }
        if (_key(note) == _key('Monthly share') || _key(note) == _key(arStrings['Monthly share'])) {
          plan.shares++;
          continue;
        }
        group = g['id'];
      } else {
        final old = known[code], k = _key(label.replaceAll(RegExp(r'^[^\p{L}\d]+', unicode: true), ''));
        final keep = old != null && old.type == kind && [b.cname(b.cat(old.group)), b.cat(old.group)['name']].any((x) => _key(x) == _key(label));
        final id = keep ? old.group : names['$kind|${_key(label)}'] ?? names['$kind|$k'];
        if (id == null && k.isNotEmpty) plan.unknown++;
        group = id ?? (kind == 'income' ? 'other_inc' : 'other_exp');
      }
      if ((kind == 'goal') != code.startsWith('goal:')) code = '';
      final rec = Rec(type: kind, group: group, amount: amount, date: date, note: note, row: row);
      final old = code.isEmpty || used.contains(code) ? null : known[code];
      if (old == null) {
        // A code from another phone is kept, so importing the same file again finds the line.
        if (kind != 'goal' && _isId(code) && !known.containsKey(code) && used.add(code)) rec.id = code;
        if (kind == 'goal' && code.isNotEmpty && !known.containsKey(code) && used.add(code)) rec.id = code;
        pending.add(rec);
        continue;
      }
      used.add(code);
      rec.id = code;
      if (rec.exactly(old)) {
        plan.same++;
      } else {
        plan.items.add(ImportItem(ImportStep.edit, rec, old));
      }
    }
  }

  /* lines without a known code: exact matches first, so a near match never takes their place */
  final free = <String, List<Rec>>{};
  for (final e in known.entries) {
    if (!used.contains(e.key)) free.putIfAbsent('${e.value.type}|${e.value.group}|${e.value.date}', () => []).add(e.value);
  }
  final rest = <Rec>[];
  for (final r in pending) {
    final l = free['${r.type}|${r.group}|${r.date}'] ?? const [], i = l.indexWhere(r.same);
    if (i < 0) {
      rest.add(r);
    } else {
      l.removeAt(i);
      plan.same++;
    }
  }
  for (final r in rest) {
    final l = free['${r.type}|${r.group}|${r.date}'] ?? const [];
    final i = l.indexWhere((o) => (r.amount == o.amount) != (norm(r.note).trim() == norm(o.note).trim()));
    plan.items.add(i < 0 ? ImportItem(ImportStep.add, r) : ImportItem(ImportStep.ask, r, l.removeAt(i)));
  }
  return plan;
}

/// True when a start month is later than now, or too long ago to be real.
bool _badStart(String start, String cm) => start.compareTo(cm) > 0 || monthsBetween(start, cm) > 1200;

/// The data after the import, or the name of a goal that would have had more taken out than was in it.
(Json?, String?) applyImport(Budget b, ImportPlan plan) {
  final n = Budget()
    ..deviceLang = b.deviceLang
    ..s = jsonDecode(jsonEncode(b.s)) as Json;
  final cm = curMonth();
  final low = {for (final g in b.goals) g['id']: b.goalCalc(g, cm).low};
  for (final c in plan.goals.where((c) => c.on)) {
    final g = jsonDecode(jsonEncode(c.goal)) as Json;
    if (c.isNew) {
      n.goals.add(g);
    } else {
      n.goals[n.goals.indexWhere((x) => x['id'] == g['id'])] = g;
    }
  }
  Json? goal(String id) => n.goals.cast<Json>().where((g) => g['id'] == id).firstOrNull;
  final touched = <String>{for (final c in plan.goals) if (c.on) c.goal['id']};
  for (final x in plan.items) {
    final edit = x.step == ImportStep.edit ? x.on : x.choice == Choice.edit, add = x.step == ImportStep.add ? x.on : x.choice == Choice.add;
    if (!edit && !add) continue;
    final r = x.rec, old = edit ? x.old : null;
    if (r.type == 'goal') {
      final to = goal(r.group);
      if (to == null) return (null, b.t('Goal'));
      final parts = (old?.id ?? r.id).split(':'), aid = parts.length == 3 && _isId(parts[2]) ? parts[2] : uid();
      final v = <String, dynamic>{'id': aid, 'date': r.date, 'amount': r.amount, 'note': r.note};
      if (old != null) {
        final from = goal(old.group)!, list = from['adjust'] as List, i = list.indexWhere((a) => a['id'] == aid);
        touched.add(old.group);
        if (old.group == r.group) {
          list[i] = v;
        } else {
          list.removeAt(i);
          (to['adjust'] as List).add(v);
        }
      } else {
        if ((to['adjust'] as List).any((a) => a['id'] == aid)) v['id'] = uid();
        (to['adjust'] as List).add(v);
      }
      touched.add(r.group);
    } else if (old != null) {
      final Json t = n.txns.cast<Json>().firstWhere((t) => t['id'] == old.id);
      // A repeating entry stays tied to its month even when its date moves.
      if (t['recId'] != null) t['recMonth'] = Budget.recMonth(t);
      t.addAll({'type': r.type, 'amount': r.amount, 'catId': r.group, 'note': r.note, 'date': r.date});
    } else {
      n.txns.add(<String, dynamic>{'id': r.id.isEmpty ? uid() : r.id, 'type': r.type, 'amount': r.amount, 'catId': r.group, 'note': r.note, 'date': r.date});
    }
  }
  n.s = clean(n.s, true);
  n.changed();
  for (final g in n.goals) {
    if (touched.contains(g['id']) && n.goalCalc(g, cm).low < math.min<num>(0, low[g['id']] ?? 0)) return (null, g['name']);
  }
  return (n.s, null);
}
