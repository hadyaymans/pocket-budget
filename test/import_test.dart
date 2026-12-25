// Excel export and import: the same file changes nothing, edits land on the right record, a new phone gets
// everything back, and a hand-made sheet is understood.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app/core.dart';
import 'package:app/excel.dart';
import 'package:app/excel_import.dart';
import 'package:flutter_test/flutter_test.dart';

Json tx(String id, String type, num a, String cat, String? note, String date) => {'id': id, 'type': type, 'amount': a, 'catId': cat, 'note': note, 'date': date};
Budget sample() => Budget()
  ..s = clean({
    ...defaults(), 'lang': 'ar', 'currency': 'EGP', 'curAfter': 1, //
    'txns': [
      tx('a3', 'expense', 350, 'rent', 'كهرباء', '2026-12-01'),
      tx('a4', 'expense', 50, 'food', 'قهوة', '2026-12-02'),
      tx('b1', 'income', 9000, 'salary', 'مرتب <ديسمبر> & "علاوة"', '2026-12-03'),
      tx('n1', 'expense', 12.75, 'fun', null, '2026-11-20'),
    ],
    'goals': [
      {'id': 'g1', 'name': 'عربية جديدة', 'icon': '🚗', 'color': '#7c3aed', 'target': 20000, 'initial': 500, 'deadline': '2027-12', 'startMonth': '2026-11', 'alloc': [{'from': '2026-11', 'type': 'percent', 'value': 5}, {'from': '2026-12', 'type': 'percent', 'value': 10}], 'adjust': [{'id': 'm1', 'date': '2026-12-04', 'amount': 200, 'note': 'هدية'}, {'id': 'm2', 'date': '2026-12-05', 'amount': -100, 'note': ''}], 'paused': false},
    ],
  }, true);
Budget copy(Budget b) => Budget()..s = jsonDecode(jsonEncode(b.s)) as Json;
Uint8List export(Budget b, [String from = '1990-01-01', String to = '2099-12-31']) {
  b.changed();
  return buildWorkbook(b, statement(b, from, to));
}

void main() {
  setUp(() => clock = () => DateTime(2026, 12, 25, 12));

  test('importing the same file changes nothing, in either language', () {
    final b = sample();
    for (final lang in ['ar', 'en']) {
      final other = copy(b)..s['lang'] = lang;
      final p = planImport(b, export(other));
      expect([p.items.length, p.goals.length, p.problems, p.same, p.shares, p.unknown], [0, 0, <String>[], 6, 1, 0], reason: lang);
    }
  });

  test('edited lines update their own record, whatever changed', () {
    final b = sample(), e = copy(b);
    e.txns[0].addAll({'amount': 400, 'date': '2026-12-09', 'catId': 'bills', 'note': 'نور'});
    e.txns[3].addAll({'type': 'income', 'catId': 'gift'});
    e.goals[0]['adjust'][0]['amount'] = 250;
    e.goals[0].addAll({'target': 25000, 'name': 'عربية'});
    e.txns.add(tx('z9', 'expense', 5, 'food', 'شاي', '2026-12-10'));
    final p = planImport(b, export(e));
    expect([p.of(ImportStep.edit).length, p.of(ImportStep.add).length, p.of(ImportStep.ask).length, p.goals.length, p.problems], [3, 1, 0, 1, <String>[]]);
    final (s, bad) = applyImport(b, p);
    expect(bad, isNull);
    expect(s!['txns'], [for (final t in e.txns) {...t, 'note': t['note'] ?? ''}]);
    expect([s['goals'][0]['name'], s['goals'][0]['target'], s['goals'][0]['adjust'][0]['amount']], ['عربية', 25000, 250]);
    expect(b.txns[0]['amount'], 350, reason: 'nothing changes before the result is used');
    // Lines removed from the file stay in the app, and unticked ones are left alone.
    final fewer = copy(b)..txns.removeAt(1);
    expect(planImport(b, export(fewer)).items, isEmpty);
    for (final x in p.items) {
      x.on = false;
    }
    expect(applyImport(b, p).$1!['txns'], b.txns.map((t) => t).toList());
  });

  test('a new phone gets the same numbers back, and a second import adds nothing', () {
    final cases = jsonDecode(File('test/parity.json').readAsStringSync()) as List;
    for (final c in cases.take(12)) {
      final b = Budget()..s = clean(c['state'], true);
      b.genRecurring();
      // A goal that was overdrawn in the made-up data is refused, as it should be.
      final sound = b.goals.every((g) => b.goalCalc(g, curMonth()).low >= 0);
      final fresh = Budget()..s = (defaults()..addAll({'lang': b.s['lang'], 'currency': b.s['currency']}));
      final file = export(b), p = planImport(fresh, file);
      expect(p.problems, isEmpty);
      expect(p.of(ImportStep.add).length, b.txns.length + b.goals.fold<int>(0, (n, g) => n + (g['adjust'] as List).where((a) => (a['date'] as String).isNotEmpty).length));
      final (s, bad) = applyImport(fresh, p);
      expect(bad == null, sound);
      if (s == null) continue;
      fresh
        ..s = s
        ..changed();
      for (final m in ['2025-03', '2026-01', '2026-11', '2026-12']) {
        expect([fresh.income(m), fresh.expense(m), fresh.goalOut(m), fresh.left(m)], [b.income(m), b.expense(m), b.goalOut(m), b.left(m)]);
      }
      expect([for (final g in fresh.goals) fresh.goalSaved(g)], [for (final g in b.goals) b.goalSaved(g)]);
      final again = planImport(fresh, file);
      expect([again.items.length, again.goals.length], [0, 0]);
    }
  });

  test('a hand-made sheet: same, new, to decide, unknown and broken lines', () {
    final b = sample();
    final p = planImport(b, File('test/own_sheet.xlsx').readAsBytesSync());
    expect(p.problems.length, 4, reason: p.problems.join('\n'));
    expect([p.same, p.unknown], [1, 1]);
    final ask = p.of(ImportStep.ask).single;
    expect([ask.rec.amount, ask.old!.id], [400, 'a3']);
    expect([for (final x in p.of(ImportStep.add)) [x.rec.type, x.rec.group, x.rec.amount, x.rec.date, x.rec.note]], [
      ['expense', 'food', 50, '2026-12-02', 'شاي'],
      ['income', 'salary', 1500.5, '2026-12-03', 'بونص'],
      ['expense', 'other_exp', 300, '2026-12-05', 'جيم'],
      ['goal', 'g1', 250, '2026-12-06', 'عربية'],
    ]);
    expect([for (final g in p.goals) [g.goal['name'], g.isNew, g.goal['target'], Budget.ruleFor(g.goal, '2026-12')!['type'], Budget.ruleFor(g.goal, '2026-12')!['value']]], [
      ['عربية جديدة', false, 30000, 'percent', 15],
      ['سفر', true, 8000, 'fixed', 500],
    ]);
    expect(p.undecided, isTrue);
    ask.choice = Choice.edit;
    final s = applyImport(b, p).$1!;
    expect((s['txns'] as List).firstWhere((t) => t['id'] == 'a3')['amount'], 400);
    expect([(s['txns'] as List).length, (s['goals'] as List).length], [7, 2]);
    ask.choice = Choice.add;
    expect((applyImport(b, p).$1!['txns'] as List).length, 8);
  });

  test('taking out more than a goal holds is refused, and so are other files', () {
    final b = sample(), e = copy(b);
    e.goals[0]['adjust'][1]['amount'] = -5000;
    final (s, bad) = applyImport(b, planImport(b, export(e)));
    expect([s, bad], [null, 'عربية جديدة']);
    for (final x in [Uint8List(0), Uint8List.fromList(utf8.encode('a,b,c')), Uint8List.fromList([0x50, 0x4b, 3, 4, 1, 2, 3])]) {
      expect(() => planImport(b, x), throwsA(isA<ImportError>()));
    }
  });
}
