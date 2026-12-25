// Compares every calculation with results recorded from the earlier Pocket Budget app (v6).
import 'dart:convert';
import 'dart:io';

import 'package:app/core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  clock = () => DateTime(2026, 12, 25, 12);
  final cases = jsonDecode(File('test/parity.json').readAsStringSync()) as List;
  for (final (i, c) in cases.indexed) {
    test('same results as v6, data set $i', () {
      final b = Budget()..s = clean(c['state'], true);
      final n = b.txns.length;
      b.genRecurring();
      expect([for (final t in b.txns.skip(n)) [t['recId'], t['recMonth'], t['date'], t['amount']]], c['generated']);
      for (final m in c['months']) {
        final String k = m[0];
        expect([b.income(k), b.expense(k), b.goalOut(k), b.left(k), b.spentIn(k, 'food'), b.monthLabel(k)], m.sublist(1), reason: k);
      }
      expect([for (final g in b.goals) [b.goalSaved(g), b.goalCalc(g, '2027-03').low, b.goalCalc(g, '2027-03').saved]], c['goals']);
      for (final q in c['suggest']) {
        for (final (j, type) in ['expense', 'income'].indexed) {
          // Order between two equally used descriptions of the same day is not important.
          key(List x) => jsonEncode(x);
          expect({for (final x in b.suggest(q[0], type)) key([x.text, x.catId, x.count, x.rank])}, {for (final x in q[1][j]) key(x)}, reason: '${q[0]} $type');
        }
      }
      for (final q in c['quick']) {
        final r = b.parseQuick(q[0]);
        expect([r.amount, r.type, r.catId, r.note, r.date], q.sublist(1), reason: q[0]);
      }
      for (final f in c['fmt']) {
        expect([b.fmt(f[0]), b.fmt(f[0], '+')], f.sublist(1));
      }
      for (final d in c['days']) {
        expect(b.dayLabel(d[0]), d[1]);
      }
      for (final a in c['amts']) {
        expect(parseAmt(a[0]), a[1], reason: a[0]);
      }
      for (final a in c['norm']) {
        expect(norm(a[0]), a[1]);
      }
    });
  }
  test('broken data is refused when strict and repaired when not', () {
    final d = defaults()..['txns'] = [{'id': 'a', 'type': 'expense', 'amount': -1, 'catId': 'food', 'date': '2026-01-01'}, {'id': 'b', 'type': 'expense', 'amount': 2, 'catId': 'food', 'date': '2026-01-01'}];
    expect(() => clean(d, true), throwsFormatException);
    expect((clean(d, false)['txns'] as List).length, 1);
    expect(() => clean({'x': 1}, false), throwsFormatException);
  });
  test('grey completion', () {
    final b = Budget()..txns.add({'id': 'a', 'type': 'expense', 'amount': 1, 'catId': 'food', 'note': 'كهرباء', 'date': '2026-01-01'});
    expect(Budget.completion('كه', b.suggest('كه', 'expense').first), 'رباء');
  });
}
