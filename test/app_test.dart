// Uses the app the way a person would: adding, searching, editing, backing up and locking.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:app/app.dart';
import 'package:app/biometric.dart';
import 'package:app/core.dart';
import 'package:app/excel.dart';
import 'package:app/main.dart';
import 'package:app/sheets.dart';
import 'package:app/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Json tx(String id, String type, num a, String cat, String? note, String date) => {'id': id, 'type': type, 'amount': a, 'catId': cat, 'note': note, 'date': date};
Json sample([String lang = 'ar']) => defaults()
  ..addAll({
    'lang': lang, 'currency': 'EGP', 'curAfter': 1, //
    'txns': <dynamic>[
      tx('a1', 'expense', 300, 'bills', 'كهرباء شهر أكتوبر', '2026-10-05'),
      tx('a2', 'expense', 320, 'bills', 'كهرباء', '2026-11-05'),
      tx('a3', 'expense', 350, 'rent', 'كهرباء', '2026-12-01'),
      tx('a4', 'expense', 50, 'food', 'قهوة', '2026-12-02'),
      tx('a5', 'expense', 900, 'transport', 'قسط العربية', '2025-12-20'),
      tx('a6', 'expense', 220, 'groceries', 'فاتورة السوبر ماركت الكبيرة بتاعة أول الشهر مع العزومة', '2026-12-04'),
      tx('b1', 'income', 9000, 'salary', 'كهرباء مستردة', '2026-12-03'),
      tx('b2', 'income', 500, 'freelance', 'أحمد شغل', '2026-11-03'),
    ],
    'recurring': <dynamic>[
      {'id': 'r1', 'type': 'expense', 'amount': 100, 'catId': 'bills', 'note': 'نت', 'day': 5, 'startMonth': '2026-11', 'skip': <dynamic>[]}
    ],
    'goals': <dynamic>[
      {'id': 'g1', 'name': 'عربية جديدة', 'icon': '🚗', 'color': '#7c3aed', 'target': 20000, 'initial': 500, 'deadline': '2027-12', 'startMonth': '2026-11', 'alloc': [{'from': '2026-11', 'type': 'percent', 'value': 10}], 'adjust': <dynamic>[], 'paused': false}
    ],
  });

class FakeBio extends Biometric {
  bool has = true, yes = true;
  int asked = 0;
  @override
  Future<bool> available() async => has;
  @override
  Future<String?> enroll(String reason, String cancel) async => yes ? 'key' : null;
  @override
  Future<bool> check(String saved, String reason, String cancel) async {
    asked++;
    return yes && saved == 'key';
  }
}

final _shot = GlobalKey();
Future<void> start(WidgetTester t, {Json? data, Map<String, Object> prefs = const {}, Size size = const Size(390, 844)}) async {
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = size * 2;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({if (data != null) 'pocket_budget_v1': jsonEncode(data), ...prefs});
  app
    ..b.s = defaults()
    ..tab = 0
    ..month = curMonth()
    ..search = ''
    ..filter = 'all'
    ..allMonths = true
    ..descOnly = false;
  await app.load();
  await t.pumpWidget(RepaintBoundary(key: _shot, child: PocketBudget(key: UniqueKey())));
  await t.pumpAndSettle();
}

Future<void> shot(WidgetTester t, String name) => t.runAsync(() async {
      final img = await (_shot.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      File('test/shots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(d!.buffer.asUint8List());
    });
Finder k(String s) => find.byKey(ValueKey(s));
Finder desc() => k('desc');
Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f.first);
  await t.pumpAndSettle();
  await t.tap(f.first);
  await t.pumpAndSettle();
}

Future<void> type(WidgetTester t, Finder f, String s) async {
  await t.ensureVisible(f.first);
  await t.enterText(f.first, s);
  await t.pumpAndSettle();
}

Future<void> settleToast(WidgetTester t) async {
  await t.pump(const Duration(seconds: 8));
  await t.pumpAndSettle();
}

Json last() => app.b.txns.last;

Future<void> choosePinWith(WidgetTester t, Future<void> Function(String) pin) async {
  openLockSettings();
  await t.pumpAndSettle();
  await tap(t, find.text(app.t('Choose a PIN')));
  await pin('1234');
  await pin('1234');
}

void main() {
  setUpAll(() async {
    clock = () => DateTime(2026, 12, 25, 12);
    biometric = FakeBio()..has = false;
    hasher = (a) async => 'hash:${a.join('|')}';
    final f = FontLoader('Cairo');
    for (final x in ['Regular', 'Bold']) {
      f.addFont(File('assets/fonts/Cairo-$x.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await f.load();
    bundledEmoji = true;
    await (FontLoader('AppEmoji')..addFont(File('assets/fonts/Emoji.ttf').readAsBytes().then((b) => ByteData.sublistView(b)))).load();
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(icons.readAsBytes().then((b) => ByteData.sublistView(b)))).load();
  });

  testWidgets('quick entry fills the form and saves', (t) async {
    await start(t, data: sample());
    await tap(t, k('add'));
    await shot(t, '1-add');
    await type(t, k('quick'), 'قبضت 700 جنيه أحمد شغل');
    await shot(t, '2-quick');
    await tap(t, k('save'));
    expect([last()['amount'], last()['type'], last()['catId'], last()['note'], last()['date']], [700, 'income', 'freelance', 'أحمد شغل', '2026-12-25']);
    await settleToast(t);
    final saved = jsonDecode((await SharedPreferences.getInstance()).getString('pocket_budget_v1')!);
    expect(saved['txns'].last['amount'], 700);
  });

  testWidgets('description completes from old records and brings its category', (t) async {
    await start(t, data: sample());
    await tap(t, k('add'));
    await type(t, desc(), 'كه');
    expect(find.textContaining('كهرباء', findRichText: true), findsWidgets);
    expect(k('sugg-1'), findsOneWidget);
    await shot(t, '3-suggest');
    await tap(t, k('sugg-0'));
    expect(t.widget<TextField>(desc()).controller!.text, 'كهرباء');
    await type(t, find.descendant(of: k('amount'), matching: find.byType(TextField)), '1,500');
    await tap(t, k('save'));
    expect([last()['amount'], last()['catId'], last()['note']], [1500, 'rent', 'كهرباء']);
    await settleToast(t);
  });

  testWidgets('a category the person chose is not replaced by a suggestion; description is optional', (t) async {
    await start(t, data: sample());
    await tap(t, k('add'));
    await tap(t, k('cat-fun'));
    await type(t, desc(), 'كه');
    await tap(t, k('sugg-0'));
    await type(t, desc(), '');
    await type(t, find.descendant(of: k('amount'), matching: find.byType(TextField)), '٥٠');
    await tap(t, k('save'));
    expect([last()['amount'], last()['catId'], last()['note']], [50, 'fun', '']);
    await settleToast(t);
  });

  testWidgets('history searches every month with totals', (t) async {
    await start(t, data: sample());
    await tap(t, k('tab-1'));
    await shot(t, '4-history');
    await type(t, k('search'), 'كهرباء');
    expect(find.textContaining('970'), findsWidgets);
    expect(find.textContaining('9,000'), findsWidgets);
    await shot(t, '5-search');
    await type(t, k('search'), 'فواتير');
    expect(find.text(app.t('Matching records in all months: {0}', [4])), findsOneWidget);
    await tap(t, find.text(app.t('Description only')));
    expect(find.text(app.t('No transactions match your search.')), findsOneWidget);
  });

  testWidgets('edit, rename everywhere, delete and undo', (t) async {
    await start(t, data: sample());
    openTxn(app.b.txns.firstWhere((x) => x['id'] == 'a3'));
    await t.pumpAndSettle();
    await type(t, desc(), 'النور');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await tap(t, find.text(app.t('Also change it in {0} other records', [1])));
    await tap(t, k('save'));
    Map<String, dynamic> notes() => {for (final x in app.b.txns) x['id']: x['note']};
    expect([notes()['a2'], notes()['a3'], notes()['a1'], notes()['b1']], ['النور', 'النور', 'كهرباء شهر أكتوبر', 'كهرباء مستردة']);
    await settleToast(t);
    final n = app.b.txns.length;
    openTxn(app.b.txns.firstWhere((x) => x['id'] == 'a4'));
    await t.pumpAndSettle();
    await tap(t, find.text(app.t('Delete')));
    await tap(t, k('yes'));
    expect(app.b.txns.length, n - 1);
    await t.tap(find.text(app.t('Undo')));
    await t.pumpAndSettle();
    expect(app.b.txns.length, n);
    await settleToast(t);
  });

  testWidgets('repeating item: add, edit, stop', (t) async {
    await start(t, data: sample());
    expect(app.b.txns.where((x) => x['recId'] == 'r1').length, 2);
    openRecurring();
    await t.pumpAndSettle();
    await tap(t, find.text(app.t('Edit')));
    await type(t, k('rec-day'), '٧');
    await tap(t, find.text(app.t('Also change this month’s entry')));
    await tap(t, k('save-rec'));
    expect(app.b.recurring.first['day'], 7);
    expect({for (final x in app.b.txns.where((x) => x['recId'] == 'r1')) x['date']}, {'2026-11-05', '2026-12-07'});
    await settleToast(t);
    await tap(t, find.text(app.t('Stop')));
    await tap(t, k('yes'));
    expect(app.b.recurring.first['endMonth'], '2026-12');
    await settleToast(t);
  });

  testWidgets('goals and budgets', (t) async {
    await start(t, data: sample());
    await tap(t, k('tab-2'));
    await shot(t, '6-goals');
    await tap(t, find.text(app.t('+ Add money')));
    await type(t, find.byType(TextField).first, '250');
    await tap(t, k('save-money'));
    expect(app.b.goals.first['adjust'].length, 1);
    await settleToast(t);
    await tap(t, find.text(app.t('+ New goal')));
    await type(t, k('goal-name'), 'طوارئ');
    await tap(t, k('seg-1'));
    await tap(t, k('save-goal'));
    expect([app.b.goals.length, app.b.goals.last['target']], [2, 0]);
    await settleToast(t);
    await tap(t, k('tab-3'));
    await tap(t, k('budget-rent'));
    await type(t, find.byType(TextField).first, '300');
    await tap(t, k('save-budget'));
    expect(app.b.cat('rent')['budget'], 300);
    await settleToast(t);
    await shot(t, '7-budget');
  });

  testWidgets('backup text restores, and a broken one is refused', (t) async {
    await start(t, data: sample());
    final backup = app.snapshot();
    app.eraseAll();
    await t.pumpAndSettle();
    openRestore();
    await t.pumpAndSettle();
    await type(t, k('paste'), '{nope');
    await tap(t, k('restore'));
    expect(app.b.txns, isEmpty);
    await settleToast(t);
    await type(t, k('paste'), backup);
    await tap(t, k('restore'));
    await tap(t, k('yes'));
    expect(jsonEncode(app.b.txns), jsonEncode(jsonDecode(backup)['txns']));
    await settleToast(t);
  });

  testWidgets('Excel export: chosen month, chosen dates, totals and balance', (t) async {
    final d = sample();
    (d['txns'] as List).addAll([tx('e1', 'expense', 12.5, 'food', '=1+1 <شاي> & "كيك"', '2026-12-31'), tx('n1', 'income', 40, 'gift', null, '2027-01-01')]);
    await start(t, data: d);
    final sent = <(String, Uint8List)>[];
    final real = shareFile;
    shareFile = (_, name, bytes, _) async {
      sent.add((name, bytes));
      return true;
    };
    addTearDown(() => shareFile = real);
    await tap(t, k('tab-4'));
    await tap(t, find.text('📄 ${app.t('Export to Excel')}'));
    // December: 9,000 in; 350 + 50 + 220 + 100 (repeating) + 12.5 out.
    expect(find.text(app.fmt(8267.5)), findsOneWidget);
    await shot(t, '11-excel');
    await tap(t, k('export'));
    await tap(t, k('month-back'));
    expect(find.text(app.fmt(80)), findsOneWidget);
    await tap(t, k('export'));
    expect([for (final x in sent) x.$1], ['pocket-budget-2026-12.xlsx', 'pocket-budget-2026-11.xlsx']);
    await tap(t, k('seg-period'));
    await shot(t, '12-excel-dates');
    File('test/shots/december.xlsx').writeAsBytesSync(sent.first.$2);
    final s = statement(app.b, '2026-12-02', '2026-12-04');
    expect([s.rows.map((x) => x['id']).toList(), s.income, s.expense, s.balance], [['a4', 'b1', 'a6'], 9000, 270, 8730]);
    final all = statement(app.b, '2000-01-01', '2099-12-31');
    expect([all.rows.length, all.balance], [app.b.txns.length, r2(app.b.txns.fold<num>(0, (a, x) => a + (x['type'] == 'income' ? x['amount'] : -x['amount'])))]);
    expect(statement(app.b, '2026-12-01', '2026-12-31').goals, app.b.goalOut('2026-12'));
    expect([all.goals, all.moves.length], [r2(app.b.goalSaved(app.b.goals.first) - 500), 2]);
    app.s['lang'] = 'en';
    File('test/shots/all-en.xlsx').writeAsBytesSync(buildWorkbook(app.b, all));
    // A month with nothing in it is not exported.
    closeAll();
    await t.pumpAndSettle();
    app.month = '2024-01';
    openExcel();
    await t.pumpAndSettle();
    await tap(t, k('export'));
    expect(sent.length, 2);
    await settleToast(t);
  });

  testWidgets('Excel import: preview, decide, save and undo', (t) async {
    await start(t, data: sample());
    final real = pickWorkbook, before = jsonEncode(app.b.s);
    addTearDown(() => pickWorkbook = real);
    await tap(t, k('tab-4'));
    await tap(t, find.text('📊 ${app.t('Import from Excel')}'));
    pickWorkbook = () async => Uint8List.fromList(utf8.encode('not a workbook'));
    await tap(t, k('pick'));
    expect(k('pick'), findsOneWidget);
    await settleToast(t);
    pickWorkbook = () async => File('test/own_sheet.xlsx').readAsBytesSync();
    await tap(t, k('pick'));
    await shot(t, '13-import');
    await tap(t, k('import'));
    expect(jsonEncode(app.b.s), before, reason: 'waits for the decision');
    await settleToast(t);
    await tap(t, find.descendant(of: find.byWidgetPredicate((w) => w is Seg), matching: k('seg-edit')));
    await shot(t, '14-import-decided');
    await tap(t, k('import'));
    expect(app.b.txns.firstWhere((x) => x['id'] == 'a3')['amount'], 400);
    expect(app.b.goals.length, 2);
    await t.tap(find.text(app.t('Undo')));
    await t.pumpAndSettle();
    expect(jsonEncode(app.b.s), before);
    await settleToast(t);
  });

  testWidgets('the add button floats above the bar and steps aside while scrolling down', (t) async {
    await start(t, data: sample());
    double opacity() => t.widget<AnimatedOpacity>(find.ancestor(of: k('add'), matching: find.byType(AnimatedOpacity))).opacity;
    expect(t.getBottomLeft(k('add')).dy, lessThan(t.getTopLeft(k('tab-0')).dy));
    expect((t.getCenter(k('add')).dx - 195).abs(), lessThan(1));
    final page = find.byType(SingleChildScrollView).first;
    await t.drag(page, const Offset(0, -150));
    await t.pumpAndSettle();
    expect(opacity(), 0);
    await shot(t, '15-scrolling');
    await t.drag(page, const Offset(0, 60));
    await t.pumpAndSettle();
    expect(opacity(), 1);
    await t.drag(page, const Offset(0, -3000));
    await t.pumpAndSettle();
    expect(opacity(), 1);
    await shot(t, '16-page-end');
    for (final (i, o) in [(1, 1), (2, 0), (3, 1), (4, 0), (0, 1)]) {
      await tap(t, k('tab-$i'));
      expect(opacity(), o, reason: 'tab $i');
    }
  });

  testWidgets('fingerprint or face: turn on, open, refuse, PIN still works, turn off', (t) async {
    final bio = FakeBio(), none = biometric;
    biometric = bio;
    addTearDown(() => biometric = none);
    await start(t, data: sample());
    Future<void> pin(String p) async {
      for (final d in p.split('')) {
        await t.tap(k('pin-$d'));
        await t.pump();
      }
      await t.pumpAndSettle();
    }

    Future<void> reopen() async {
      await t.pumpWidget(RepaintBoundary(key: _shot, child: PocketBudget(key: UniqueKey())));
      await t.pumpAndSettle();
    }

    await choosePinWith(t, pin);
    await tap(t, k('bio-on'));
    expect(app.biometricKey, 'key');
    await settleToast(t);
    await reopen();
    expect([bio.asked, k('pin-1').evaluate().length], [1, 0], reason: 'opens by itself');
    bio.yes = false;
    await reopen();
    expect([bio.asked, k('pin-1').evaluate().length], [2, 1], reason: 'refused once, does not ask again');
    await shot(t, '17-lock-fingerprint');
    await pin('0000');
    expect(k('pin-1'), findsOneWidget);
    await pin('1234');
    expect([k('pin-1').evaluate().length, app.biometricKey], [0, 'key']);
    await reopen();
    bio.yes = true;
    await t.tap(k('biometric'));
    await t.pumpAndSettle();
    expect(k('pin-1'), findsNothing);
    openLockSettings();
    await t.pumpAndSettle();
    await pin('1234');
    await shot(t, '18-lock-settings');
    await t.tap(k('bio-switch'));
    await t.pumpAndSettle();
    expect([app.biometricKey, app.lockOn], [null, true]);
    await reopen();
    expect([k('biometric').evaluate().length, k('pin-1').evaluate().length], [0, 1]);
    app.removePin();
    await reopen();
  });

  testWidgets('backup reminder', (t) async {
    final d = sample();
    (d['txns'] as List).addAll([for (var i = 0; i < 5; i++) tx('z$i', 'expense', 5, 'food', 'شاي', '2026-12-1$i')]);
    await start(t, data: d);
    expect(find.text(app.t('Later')), findsOneWidget);
    await shot(t, '8-home');
    await tap(t, find.text(app.t('Later')));
    expect(find.text(app.t('Later')), findsNothing);
  });

  testWidgets('PIN lock: set, wrong, right, away, waiting, forgotten', (t) async {
    await start(t, data: sample());
    Future<void> pin(String p) async {
      for (final d in p.split('')) {
        await t.tap(k('pin-$d'));
        await t.pump();
      }
      await t.pumpAndSettle();
    }

    openLockSettings();
    await t.pumpAndSettle();
    await tap(t, find.text(app.t('Choose a PIN')));
    await pin('1234');
    await pin('1111');
    expect(find.text(app.t('The two PINs don’t match')), findsOneWidget);
    await pin('1234');
    expect(app.lockOn, isTrue);
    expect(app.lock.containsKey('pin'), isFalse);
    await settleToast(t);

    await t.pumpWidget(RepaintBoundary(key: _shot, child: PocketBudget(key: UniqueKey())));
    await t.pumpAndSettle();
    await shot(t, '9-lock');
    await pin('0000');
    expect(find.text(app.t('Wrong PIN')), findsOneWidget);
    await pin('1234');
    expect(k('pin-1'), findsNothing);

    final real = clock;
    void state(AppLifecycleState s) => t.binding.handleAppLifecycleStateChanged(s);
    state(AppLifecycleState.inactive);
    await t.pump();
    clock = () => real().add(const Duration(seconds: 20));
    state(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(k('pin-1'), findsNothing);
    state(AppLifecycleState.inactive);
    clock = () => real().add(const Duration(minutes: 3));
    state(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(k('pin-1'), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      await pin('9999');
    }
    await pin('1234');
    expect(k('pin-1'), findsOneWidget, reason: 'the right PIN must still wait');
    await t.tap(k('pin-side'));
    await t.pumpAndSettle();
    await t.tap(find.text(app.t('Erase')));
    await t.pumpAndSettle();
    await t.tap(find.text(app.t('Erase')));
    await t.pumpAndSettle();
    expect([k('pin-1').evaluate().length, app.b.txns.length, app.lockOn], [0, 0, false]);
    clock = real;
  });

  testWidgets('every screen and form fits a small phone, in both languages and themes', (t) async {
    for (final lang in ['ar', 'en']) {
      final d = sample(lang)..['theme'] = lang == 'en' ? 'dark' : 'light';
      (d['txns'] as List).add(tx('big', 'income', 98765432.25, 'salary', 'Big', '2026-12-05'));
      await start(t, data: d, size: const Size(320, 568));
      for (var i = 0; i < 5; i++) {
        await tap(t, k('tab-$i'));
        if (lang == 'en' && i == 0) await shot(t, '10-small-dark');
      }
      for (final open in <Future<void> Function()>[
        () => openTxn(null), () => openTxn(app.b.txns.first), () => openGoal(null), () => openGoal(app.b.goals.first), () => openGoalMoney(app.b.goals.first, 1), //
        () => openBudget(app.b.cat('food')), () => openCategory(null), openCategories, openRecurring, openDescriptions, openCurrency, openBackup, openExcel, openImport, openRestore,
      ]) {
        open();
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        closeAll();
        await t.pumpAndSettle();
      }
    }
  });

  test('PIN hash matches the earlier app', () {
    expect(pinHash(['1234', 'abc123def456ghi']), '74329745c85bbf338f901c7b4a738963234293ff8ca6b4f01dc37f52e88748eb');
    expect(pinHash(['0000', 'lx9k2m3n4p5q6r7s8t9u0v1w2']), '147ffe07b5bb8f6a30acdc97a8c6915dd8422f83ace7a4e35aa404ee4d278817');
  });

  testWidgets('damaged data is repaired and the original kept', (t) async {
    final d = sample();
    (d['txns'] as List).add({'id': 'bad', 'amount': 'x'});
    await start(t, data: d);
    expect(app.b.txns.any((x) => x['id'] == 'bad'), isFalse);
    expect((await SharedPreferences.getInstance()).getString('pocket_budget_v1_damaged'), contains('"bad"'));
    await settleToast(t);
    app.damaged = false;
  });
}
