/// The forms and lists that open over the tabs.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'app.dart';
import 'biometric.dart';
import 'core.dart';
import 'excel.dart';
import 'excel_import.dart';
import 'lock.dart';
import 'ui.dart';

String _t(String k, [List<Object?> v = const []]) => app.t(k, v);
String _fmt(num n, [String sign = '']) => app.fmt(n, sign);
String get _amountLabel => '${_t('Amount')} (${app.b.curName()})';
String _title(String text, String cat) => text.isEmpty ? app.b.cname(app.b.cat(cat)) : text;

/// Rebuilds a sheet's content when the data changes.
class _Live extends StatelessWidget {
  const _Live(this.builder);
  final WidgetBuilder builder;
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: app, builder: (context, _) => builder(context));
}

/* ---------- add or edit a transaction ---------- */
Future<void> openTxn(Json? x, {String? type}) {
  hideToast();
  return openSheet(_t(x == null ? 'Add transaction' : 'Edit transaction'), TxnForm(x, type: type));
}

class TxnForm extends StatefulWidget {
  const TxnForm(this.x, {super.key, this.type});
  final Json? x;
  final String? type;
  @override
  State<TxnForm> createState() => _TxnFormState();
}

class _TxnFormState extends State<TxnForm> {
  late String type, catId, date;
  late final String oldNote;
  late final int same;
  late final Json? rec;
  bool catSet = false, repeat = false, updateRec = false, renameAll = false;
  String hint = '';
  final quick = TextEditingController(), amount = TextEditingController(), note = TextEditingController();
  final amountFocus = FocusNode();
  bool get isNew => widget.x == null;

  @override
  void initState() {
    super.initState();
    final x = widget.x;
    type = x?['type'] ?? widget.type ?? 'expense';
    catId = x?['catId'] ?? _firstCat(type);
    date = x?['date'] ?? (app.month == curMonth() ? today() : '${app.month}-01');
    if (x != null) amount.text = numText(x['amount']);
    oldNote = ((x?['note'] as String?) ?? '').trim();
    note.text = oldNote;
    note.addListener(() => setState(() {}));
    same = oldNote.isEmpty ? 0 : app.b.sameDesc(oldNote, type).where((t) => t['id'] != x!['id']).length;
    rec = x?['recId'] == null ? null : app.b.recurring.cast<Json>().where((r) => r['id'] == x!['recId']).firstOrNull;
    if (isNew) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) amountFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    for (final c in [quick, amount, note]) {
      c.dispose();
    }
    amountFocus.dispose();
    super.dispose();
  }

  String _firstCat(String ty) {
    final want = ty == 'income' ? 'salary' : 'food', l = app.b.cats(ty);
    return l.any((c) => c['id'] == want) ? want : l.first['id'];
  }

  void _quick(String v) {
    if (v.trim().isEmpty) return setState(() => hint = '');
    final q = app.b.parseQuick(v);
    setState(() {
      type = q.type;
      catId = q.catId;
      catSet = false;
      amount.text = q.amount > 0 ? numText(q.amount) : '';
      note.text = q.note;
      if (q.date.isNotEmpty) date = q.date;
      final c = app.b.cat(catId);
      hint = q.amount > 0 ? '• ${_fmt(q.amount, type == 'income' ? '+' : '−')} · ${c['icon']} ${app.b.cname(c)}${q.note.isEmpty ? '' : ' · ${q.note}'}${q.date.isEmpty || q.date == today() ? '' : ' · ${app.b.dayLabel(q.date)}'}' : _t('Could not find an amount yet');
    });
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: DateTime.parse(date), firstDate: DateTime(2000), lastDate: DateTime(2099, 12, 31));
    if (d != null) setState(() => date = isoDay(d));
  }

  void _save() {
    final n = parseAmt(amount.text), text = note.text.trim(), b = app.b;
    if (n <= 0) {
      toast(_t('Enter an amount'));
      amountFocus.requestFocus();
      return;
    }
    final old = widget.x;
    final o = <String, dynamic>{'id': old?['id'] ?? uid(), 'type': type, 'amount': n, 'catId': catId, 'note': text, 'date': date};
    if (old == null) {
      if (repeat) {
        final r = <String, dynamic>{'id': uid(), 'type': type, 'amount': n, 'catId': catId, 'note': text, 'day': int.parse(date.substring(8)), 'startMonth': monthOf(date), 'skip': <dynamic>[]};
        b.recurring.add(r);
        o['recId'] = r['id'];
        o['recMonth'] = r['startMonth'];
      }
      b.txns.add(o);
    } else {
      if (renameAll && same > 0 && text.isNotEmpty && text != oldNote) b.renameDesc(oldNote, old['type'], text);
      if (old['recId'] != null) {
        o['recId'] = old['recId'];
        o['recMonth'] = Budget.recMonth(old);
      }
      b.txns[b.txns.indexWhere((t) => t['id'] == old['id'])] = o;
      final r = rec;
      if (r != null && updateRec) {
        final v = {'type': type, 'amount': n, 'catId': catId, 'note': text};
        r.addAll({...v, 'day': int.parse(date.substring(8))});
        for (final t in b.txns) {
          if (t['recId'] == r['id'] && (t['date'] as String).compareTo(date) > 0) t.addAll(v);
        }
      }
    }
    app.month = monthOf(date);
    b.changed();
    b.genRecurring();
    closeSheet(context);
    commit();
    toast(_t(isNew ? 'Saved' : 'Updated'));
  }

  Future<void> _delete() async {
    if (!await ask(_t('Delete this transaction?'), 'Delete') || !mounted) return;
    final snap = app.snapshot(), x = widget.x!;
    app.b.txns.removeWhere((t) => t['id'] == x['id']);
    final r = rec;
    if (r != null) r['skip'] = [...(r['skip'] as List?) ?? const [], Budget.recMonth(x)];
    closeSheet(context);
    commit();
    toast(_t('Deleted'), undo: snap);
  }

  @override
  Widget build(BuildContext context) {
    final changed = note.text.trim().isNotEmpty && note.text.trim() != oldNote;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (isNew)
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.brand)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('⚡ ${_t('Quick entry')}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.muted)),
            const SizedBox(height: 6),
            TextField(key: const ValueKey('quick'), controller: quick, onChanged: _quick, textInputAction: TextInputAction.done, decoration: InputDecoration(hintText: _t('e.g. fifty pounds lunch'))),
            const SizedBox(height: 6),
            Muted(hint.isEmpty ? _t('Type it, or tap the mic on your keyboard and say it. Check it, then save.') : hint),
          ]),
        ),
      Seg({'expense': _t('Expense'), 'income': _t('Income')}, type, (v) {
        if (v == type) return;
        setState(() {
          type = v;
          catSet = false;
          catId = _firstCat(v);
        });
      }, colors: {'expense': pal.exp, 'income': pal.inc}),
      Label(_amountLabel),
      AmountField(amount, big: true, focus: amountFocus, key: const ValueKey('amount')),
      Label(_t('Description')),
      DescField(note, type: type, catId: catId, onPick: (s) {
        if (!catSet && app.b.cats(type).any((c) => c['id'] == s.catId)) setState(() => catId = s.catId);
      }),
      if (same > 0 && changed) Check(_t('Also change it in {0} other records', [same]), renameAll, (v) => setState(() => renameAll = v)),
      Label(_t('Category')),
      CategoryGrid(type, catId, (id) => setState(() {
            catId = id;
            catSet = true;
          })),
      Label(_t('Date')),
      _PickBox(app.b.fullDate(date), Icons.calendar_today_outlined, _pickDate),
      const SizedBox(height: 6),
      if (isNew) Check(_t('Repeat every month (salary, rent, bills…)'), repeat, (v) => setState(() => repeat = v)) else if (rec != null) Check(_t('Also change it for the coming months'), updateRec, (v) => setState(() => updateRec = v)),
      Btns([if (!isNew) Btn(_t('Delete'), _delete, kind: BtnKind.danger), Btn(_t('Save'), _save, kind: BtnKind.primary, key: const ValueKey('save'))]),
    ]);
  }
}

class _PickBox extends StatelessWidget {
  const _PickBox(this.text, this.icon, this.onTap);
  final String text;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(decoration: const InputDecoration(), child: Row(children: [Expanded(child: Text(text)), Icon(icon, size: 18, color: pal.muted)])),
      );
}

/* ---------- goals ---------- */
Future<void> deleteGoal(Json g, {bool inSheet = false}) async {
  if (!await ask(_t('Delete goal “{0}”? Its history will be removed.', [g['name']]), 'Delete')) return;
  final snap = app.snapshot();
  app.b.goals.removeWhere((x) => x['id'] == g['id']);
  if (inSheet) closeAll();
  commit();
  toast(_t('Goal deleted'), undo: snap);
}

Future<void> openGoal(Json? g) => openSheet(_t(g == null ? 'New goal' : 'Edit goal'), GoalForm(g));

class GoalForm extends StatefulWidget {
  const GoalForm(this.g, {super.key});
  final Json? g;
  @override
  State<GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends State<GoalForm> {
  final name = TextEditingController(), target = TextEditingController(), initial = TextEditingController(), value = TextEditingController(text: '10');
  String icon = '🎯', color = '#7c3aed', type = 'percent', deadline = '';
  bool open = false, paused = false;

  @override
  void initState() {
    super.initState();
    final g = widget.g;
    if (g != null) {
      var r = Budget.ruleFor(g, curMonth());
      if (g['paused'] == true && g['_resume'] is Map) r = Map<String, dynamic>.from(g['_resume']);
      name.text = g['name'];
      icon = g['icon'];
      color = g['color'];
      open = Budget.isOpen(g);
      if (!open) target.text = numText(g['target']);
      if (((g['initial'] as num?) ?? 0) > 0) initial.text = numText(g['initial']);
      type = r?['type'] ?? 'percent';
      value.text = numText((r?['value'] as num?) ?? 10);
      deadline = g['deadline'] ?? '';
      paused = g['paused'] == true;
    }
    value.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in [name, target, initial, value]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final cm = curMonth(), goalTarget = open ? 0 : parseAmt(target.text), v = parseAmt(value.text), title = name.text.trim();
    if (title.isEmpty) return toast(_t('Give your goal a name'));
    if (!open && goalTarget <= 0) return toast(_t('Enter a target amount, or choose “No target”'));
    if (type == 'percent' && v > 100) return toast(_t('Percent must be 100 or less'));
    final basics = {'name': title, 'icon': icon, 'color': color, 'initial': parseAmt(initial.text), 'deadline': open ? '' : deadline};
    final g = widget.g;
    if (g == null) {
      app.b.goals.add(<String, dynamic>{'id': uid(), ...basics, 'target': goalTarget, 'startMonth': cm, 'alloc': <dynamic>[<String, dynamic>{'from': cm, 'type': type, 'value': v}], 'adjust': <dynamic>[], 'paused': false});
    } else {
      if (goalTarget != g['target']) {
        g['targets'] = <dynamic>[
          for (final x in (g['targets'] as List?) ?? [<String, dynamic>{'from': g['startMonth'], 'value': g['target']}])
            if (x['from'] != cm) x,
          <String, dynamic>{'from': cm, 'value': goalTarget},
        ];
      }
      g.addAll({...basics, 'target': goalTarget});
      final rule = <String, dynamic>{'from': cm, 'type': type, 'value': paused ? 0 : v}, old = Budget.ruleFor(g, cm);
      if (old == null || old['type'] != rule['type'] || old['value'] != rule['value']) {
        g['alloc'] = <dynamic>[for (final a in g['alloc']) if (a['from'] != cm) a, rule];
      }
      if (paused && g['paused'] != true) g['_resume'] = <String, dynamic>{'type': type, 'value': v};
      g['paused'] = paused;
    }
    app.tab = 2;
    closeSheet(context);
    commit();
    toast(_t('Goal saved'));
  }

  @override
  Widget build(BuildContext context) {
    final inc = app.b.income(curMonth()), v = parseAmt(value.text);
    final hint = type == 'percent'
        ? (inc > 0 ? '= ${_t('{0} of this month’s income ({1})', [_fmt(r2(inc * v / 100)), _fmt(inc)])}' : _t('Taken from each month’s income once you add it.'))
        : '= ${v > 0 && inc > 0 ? _t('{0}% of this month’s income', [(v / inc * 100).round()]) : _t('the same amount every month')}';
    Widget box(String l, TextEditingController c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Label(l), AmountField(c)]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Label(_t('Name')),
      TextField(key: const ValueKey('goal-name'), controller: name, decoration: InputDecoration(hintText: _t('e.g. Emergency fund, New car, Trip'))),
      Label(_t('Type')),
      Seg({'0': _t('Has a target'), '1': _t('No target (ongoing)')}, open ? '1' : '0', (x) => setState(() => open = x == '1')),
      if (open) Padding(padding: const EdgeInsets.only(top: 6), child: Muted(_t('Keeps saving every month with no limit. Good for an emergency fund.'))),
      if (open) box(_t('Already saved'), initial) else Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: box(_t('Target amount'), target)), const SizedBox(width: 10), Expanded(child: box(_t('Already saved'), initial))]),
      Label(_t('Each month this goal takes')),
      Seg({'percent': _t('% of income'), 'fixed': _t('Fixed amount')}, type, (x) => setState(() => type = x)),
      const SizedBox(height: 10),
      Row(children: [Expanded(child: AmountField(value, hint: false)), const SizedBox(width: 10), Text(type == 'percent' ? '%' : app.b.curName(), style: bold)]),
      const SizedBox(height: 6),
      Muted(hint),
      if (!open) ...[
        Label(_t('Deadline (optional)')),
        Row(children: [
          Expanded(
            child: _PickBox(deadline.isEmpty ? '—' : app.b.monthLabel(deadline), Icons.event_outlined, () async {
              final now = clock(), first = DateTime(now.year, now.month), cur = deadline.isEmpty ? first : DateTime.parse('$deadline-01');
              final d = await showDatePicker(context: context, initialDate: cur.isBefore(first) ? first : cur, firstDate: first, lastDate: DateTime(2099, 12, 31), initialDatePickerMode: DatePickerMode.year);
              if (d != null) setState(() => deadline = monthOf(isoDay(d)));
            }),
          ),
          if (deadline.isNotEmpty) IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => deadline = '')),
        ]),
      ],
      IconColorPicker(icon: icon, color: color, onIcon: (x) => setState(() => icon = x), onColor: (x) => setState(() => color = x)),
      if (widget.g != null) ...[const SizedBox(height: 10), Check(_t('Pause this goal (stops taking money from income)'), paused, (x) => setState(() => paused = x))],
      Btns([if (widget.g != null) Btn(_t('Delete'), () => deleteGoal(widget.g!, inSheet: true), kind: BtnKind.danger), Btn(_t('Save goal'), _save, kind: BtnKind.primary, key: const ValueKey('save-goal'))]),
    ]);
  }
}

Future<void> openGoalMoney(Json g, int sign, [Json? adj]) => openSheet(adj != null ? _t(sign > 0 ? 'Edit deposit' : 'Edit withdrawal') : _t(sign > 0 ? 'Add money to {0}' : 'Withdraw from {0}', [g['name']]), GoalMoneyForm(g, sign, adj));

class GoalMoneyForm extends StatefulWidget {
  const GoalMoneyForm(this.g, this.sign, this.adj, {super.key});
  final Json g;
  final int sign;
  final Json? adj;
  @override
  State<GoalMoneyForm> createState() => _GoalMoneyFormState();
}

class _GoalMoneyFormState extends State<GoalMoneyForm> {
  late final amount = TextEditingController(text: widget.adj == null ? '' : numText((widget.adj!['amount'] as num).abs()));
  late final note = TextEditingController(text: widget.adj?['note'] ?? '');
  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  /// Tries a change to the movements; refuses it if more would have been withdrawn than was saved.
  bool _try(List<dynamic> list) {
    final g = widget.g, old = g['adjust'];
    g['adjust'] = list;
    app.b.changed();
    if (app.b.goalCalc(g, curMonth()).low >= 0) return true;
    g['adjust'] = old;
    app.b.changed();
    toast(_t('Not possible: later withdrawals need this money.'));
    return false;
  }

  void _save() {
    final g = widget.g, adj = widget.adj, a = parseAmt(amount.text), text = note.text.trim(), v = r2(a * widget.sign);
    if (a <= 0) return toast(_t('Enter an amount'));
    if (adj != null) {
      if (!_try(<dynamic>[for (final x in g['adjust']) x['id'] == adj['id'] ? <String, dynamic>{...x, 'amount': v, 'note': text} : x])) return;
    } else {
      if (widget.sign < 0 && a > app.b.goalSaved(g)) return toast(_t('You can withdraw up to {0}', [_fmt(app.b.goalSaved(g))]));
      (g['adjust'] as List).add(<String, dynamic>{'id': uid(), 'date': today(), 'amount': v, 'note': text});
    }
    closeSheet(context);
    commit();
    toast(_t(adj != null ? 'Updated' : widget.sign > 0 ? 'Added to goal' : 'Withdrawn'));
  }

  Future<void> _delete() async {
    if (!await ask(_t('Delete this entry?'), 'Delete') || !mounted) return;
    final snap = app.snapshot();
    if (!_try(<dynamic>[for (final x in widget.g['adjust']) if (x['id'] != widget.adj!['id']) x])) return;
    closeSheet(context);
    commit();
    toast(_t('Deleted'), undo: snap);
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g, adj = widget.adj, sv = _fmt(app.b.goalSaved(g));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Muted('${Budget.isOpen(g) ? _t('Saved: {0}.', [sv]) : _t('Saved: {0} of {1}.', [sv, _fmt(g['target'])])} ${adj != null ? app.b.dayLabel(adj['date']) : _t(widget.sign > 0 ? 'This comes out of this month’s free money.' : 'This goes back into this month’s free money.')}'),
      Label(_amountLabel),
      AmountField(amount, big: true),
      Label(_t('Note')),
      TextField(controller: note, decoration: InputDecoration(hintText: _t('Optional'))),
      Btns([adj != null ? Btn(_t('Delete'), _delete, kind: BtnKind.danger) : Btn(_t('Cancel'), () => closeSheet(context)), Btn(_t(adj != null ? 'Save' : widget.sign > 0 ? 'Add' : 'Withdraw'), _save, kind: BtnKind.primary, key: const ValueKey('save-money'))]),
    ]);
  }
}

Future<void> openGoalMoves(Json g) => openSheet(
      _t('Deposits and withdrawals: {0}', [g['name']]),
      _Live((context) {
        final l = [for (final a in g['adjust']) a as Json]..sort((a, b) => '${b['date']}${b['id']}'.compareTo('${a['date']}${a['id']}'));
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Muted(_t('Tap an entry to change or delete it.')),
          if (l.isEmpty) Empty('', _t('Nothing yet.')),
          Rows([
            for (final a in l)
              _Item(
                title: ((a['note'] as String?) ?? '').isEmpty ? _t(a['amount'] > 0 ? 'Deposit' : 'Withdrawal') : a['note'],
                sub: app.b.dayLabel(a['date']),
                end: Text(_fmt((a['amount'] as num).abs(), a['amount'] > 0 ? '+' : '−'), style: bold.copyWith(color: a['amount'] > 0 ? pal.inc : null)),
                onTap: () => openGoalMoney(g, a['amount'] > 0 ? 1 : -1, a),
              ),
          ]),
        ]);
      }),
    );

class _Item extends StatelessWidget {
  const _Item({required this.title, this.sub, this.lead, this.end, this.onTap});
  final String title;
  final String? sub;
  final Widget? lead, end;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            if (lead != null) ...[lead!, const SizedBox(width: 12)],
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: bold), if (sub != null) Muted(sub!)])),
            if (end != null) ...[const SizedBox(width: 8), end!],
          ]),
        ),
      );
}

/* ---------- budgets and categories ---------- */
Future<void> openBudget(Json c) => openSheet('${c['icon']} ${_t('{0}: monthly budget', [app.b.cname(c)])}', BudgetForm(c));

class BudgetForm extends StatefulWidget {
  const BudgetForm(this.c, {super.key});
  final Json c;
  @override
  State<BudgetForm> createState() => _BudgetFormState();
}

class _BudgetFormState extends State<BudgetForm> {
  late final amount = TextEditingController(text: ((widget.c['budget'] as num?) ?? 0) > 0 ? numText(widget.c['budget']) : '');
  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Muted(_t('Spent in {0}: {1}. Set 0 for no limit.', [app.b.monthLabel(app.month), _fmt(app.b.spentIn(app.month, widget.c['id']))])),
        Label('${_t('Monthly limit')} (${app.b.curName()})'),
        AmountField(amount, big: true),
        Btns([
          Btn(_t('Edit category'), () {
            closeSheet(context);
            openCategory(widget.c);
          }),
          Btn(_t('Save'), () {
            widget.c['budget'] = parseAmt(amount.text);
            closeSheet(context);
            commit();
            toast(_t('Budget saved'));
          }, kind: BtnKind.primary, key: const ValueKey('save-budget')),
        ]),
      ]);
}

Future<void> openCategory(Json? c) => openSheet(_t(c == null ? 'New category' : 'Edit category'), CategoryForm(c));

class CategoryForm extends StatefulWidget {
  const CategoryForm(this.c, {super.key});
  final Json? c;
  @override
  State<CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<CategoryForm> {
  late final name = TextEditingController(text: widget.c == null ? '' : app.b.cname(widget.c!));
  late String icon = widget.c?['icon'] ?? '📦', color = widget.c?['color'] ?? colorChoices.first, type = widget.c?['type'] ?? 'expense';
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void _save() {
    final n = name.text.trim(), c = widget.c;
    if (n.isEmpty) return toast(_t('Enter a name'));
    if (c == null) {
      app.b.categories.add(<String, dynamic>{'id': uid(), 'name': n, 'icon': icon, 'color': color, 'type': type, 'budget': 0});
    } else {
      // An unchanged built-in name stays in its original form, so it keeps following the app language.
      c.addAll({'name': n == app.b.cname(c) ? c['name'] : n, 'icon': icon, 'color': color});
    }
    closeSheet(context);
    commit();
    toast(_t('Category saved'));
  }

  Future<void> _delete() async {
    final c = widget.c!, n = app.b.txns.where((t) => t['catId'] == c['id']).length;
    if (!await ask('${_t('Delete “{0}”?', [app.b.cname(c)])}${n > 0 ? ' ${_t('Its {0} transaction(s) will move to “Other”.', [n])}' : ''}', 'Delete') || !mounted) return;
    final snap = app.snapshot(), to = c['type'] == 'income' ? 'other_inc' : 'other_exp';
    for (final x in [...app.b.txns, ...app.b.recurring]) {
      if (x['catId'] == c['id']) x['catId'] = to;
    }
    app.b.categories.removeWhere((x) => x['id'] == c['id']);
    closeAll();
    commit();
    toast(_t('Category deleted'), undo: snap);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.c == null) Seg({'expense': _t('Expense'), 'income': _t('Income')}, type, (v) => setState(() => type = v), colors: {'expense': pal.exp, 'income': pal.inc}),
        Label(_t('Name')),
        TextField(key: const ValueKey('cat-name'), controller: name, decoration: InputDecoration(hintText: _t('e.g. Internet, Coffee, Gym'))),
        IconColorPicker(icon: icon, color: color, onIcon: (x) => setState(() => icon = x), onColor: (x) => setState(() => color = x)),
        Btns([if (widget.c != null && !(widget.c!['id'] as String).startsWith('other_')) Btn(_t('Delete'), _delete, kind: BtnKind.danger), Btn(_t('Save'), _save, kind: BtnKind.primary, key: const ValueKey('save-cat'))]),
      ]);
}

Future<void> openCategories() => openSheet(
      _t('Categories'),
      _Live((context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (ty, l) in [('expense', 'Expenses'), ('income', 'Income')]) ...[
              Label(_t(l)),
              Rows([for (final c in app.b.cats(ty)) _Item(title: app.b.cname(c), lead: Badge2(c['icon'], c['color']), end: Icon(Icons.edit_outlined, size: 18, color: pal.muted), onTap: () => openCategory(c))]),
            ],
            Btns([Btn(_t('+ New category'), () => openCategory(null), kind: BtnKind.primary)]),
          ])),
    );

/* ---------- monthly items ---------- */
Future<void> openRecurring() => openSheet(
      _t('Monthly repeating items'),
      _Live((context) {
        final cm = curMonth();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Muted(_t('These are added for you at the start of each month. Stopping one keeps its past entries.')),
          if (app.b.recurring.isEmpty) Empty('', _t('None yet. When you add a transaction, tick “Repeat every month”.')),
          Rows([
            for (final Json r in app.b.recurring.cast<Json>())
              () {
                final c = app.b.cat(r['catId']);
                final String end = r['endMonth'] ?? '';
                final active = end.isEmpty || end.compareTo(cm) >= 0;
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _Item(
                    title: _title((r['note'] as String?) ?? '', r['catId']),
                    sub: '${_t('{0} on day {1}', [_fmt(r['amount'], r['type'] == 'income' ? '+' : '−'), r['day']])} · ${active ? _t('active') : _t('stopped after {0}', [app.b.monthLabel(end)])}',
                    lead: Badge2(c['icon'], c['color']),
                  ),
                  Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                    if (active) ...[
                      Link(_t('Edit'), () => openSheet(_t('Edit monthly item'), RecurringForm(r))),
                      Link(_t('Stop'), () async {
                        if (!await ask(_t('Stop repeating after this month?'))) return;
                        r['endMonth'] = cm;
                        app.b.txns.removeWhere((t) => t['recId'] == r['id'] && Budget.recMonth(t).compareTo(cm) > 0);
                        commit();
                      }),
                    ] else
                      Link(_t('Remove'), () async {
                        if (!await ask(_t('Remove “{0}” from the monthly items? Its past entries stay.', [_title((r['note'] as String?) ?? '', r['catId'])]), 'Remove')) return;
                        final snap = app.snapshot();
                        app.b.recurring.removeWhere((x) => x['id'] == r['id']);
                        closeAll();
                        commit();
                        toast(_t('Deleted'), undo: snap);
                      }, color: pal.exp),
                  ]),
                ]);
              }(),
          ]),
        ]);
      }),
    );

class RecurringForm extends StatefulWidget {
  const RecurringForm(this.r, {super.key});
  final Json r;
  @override
  State<RecurringForm> createState() => _RecurringFormState();
}

class _RecurringFormState extends State<RecurringForm> {
  late final amount = TextEditingController(text: numText(widget.r['amount'])), note = TextEditingController(text: widget.r['note'] ?? ''), day = TextEditingController(text: numText(widget.r['day']));
  late String catId = widget.r['catId'];
  late final Json? now = app.b.txns.cast<Json>().where((t) => t['recId'] == widget.r['id'] && Budget.recMonth(t) == curMonth()).firstOrNull;
  bool catSet = false, alsoNow = false;
  @override
  void dispose() {
    for (final c in [amount, note, day]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final r = widget.r, n = parseAmt(amount.text), d = int.tryParse(latin(day.text).trim()) ?? 0, cm = curMonth();
    if (n <= 0) return toast(_t('Enter an amount'));
    if (d < 1 || d > 31) return toast(_t('Pick a day from 1 to 31'));
    final v = <String, dynamic>{'amount': n, 'catId': catId, 'note': note.text.trim()}, moved = d != r['day'];
    if (now != null && alsoNow) now!.addAll({...v, if (moved) 'date': dayInMonth(monthOf(now!['date']), d)});
    for (final t in app.b.txns) {
      if (t['recId'] == r['id'] && Budget.recMonth(t).compareTo(cm) > 0) t.addAll({...v, if (moved) 'date': dayInMonth(Budget.recMonth(t), d)});
    }
    r.addAll({...v, 'day': d});
    closeSheet(context);
    commit();
    toast(_t('Updated'));
  }

  @override
  Widget build(BuildContext context) {
    final String type = widget.r['type'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Label(_amountLabel),
      AmountField(amount, big: true),
      Label(_t('Description')),
      DescField(note, type: type, catId: catId, onPick: (s) {
        if (!catSet && app.b.cats(type).any((c) => c['id'] == s.catId)) setState(() => catId = s.catId);
      }),
      Label(_t('Category')),
      CategoryGrid(type, catId, (id) => setState(() {
            catId = id;
            catSet = true;
          })),
      Label(_t('Day of the month')),
      TextField(key: const ValueKey('rec-day'), controller: day, keyboardType: TextInputType.number),
      if (now != null) Check(_t('Also change this month’s entry'), alsoNow, (v) => setState(() => alsoNow = v)),
      const SizedBox(height: 8),
      Muted(_t('The change applies from the next entry. Past months stay as they are.')),
      Btns([Btn(_t('Cancel'), () => closeSheet(context)), Btn(_t('Save'), _save, kind: BtnKind.primary, key: const ValueKey('save-rec'))]),
    ]);
  }
}

/* ---------- descriptions ---------- */
Future<void> openDescriptions() => openSheet(_t('Descriptions'), const DescriptionList());

class DescriptionList extends StatefulWidget {
  const DescriptionList({super.key});
  @override
  State<DescriptionList> createState() => _DescriptionListState();
}

class _DescriptionListState extends State<DescriptionList> {
  String q = '';
  @override
  Widget build(BuildContext context) => _Live((context) {
        final all = app.b.descriptions()..sort((a, b) => a.count != b.count ? b.count - a.count : a.text.compareTo(b.text));
        final k = norm(q).trim();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Muted(_t(all.isEmpty ? 'No descriptions yet.' : 'Tap one to correct it in every record at once.')),
          if (all.length > 8) Padding(padding: const EdgeInsets.only(top: 8), child: TextField(decoration: InputDecoration(hintText: _t('Search…')), onChanged: (v) => setState(() => q = v))),
          Rows([
            for (final x in all.where((x) => x.key.contains(k)).take(100))
              _Item(title: x.text, sub: _t(x.rank == 1 ? 'Income' : 'Expense'), end: Text('×${x.count}', style: bold), onTap: () => openSheet(_t('Change description'), _RenameForm(x))),
          ]),
        ]);
      });
}

class _RenameForm extends StatefulWidget {
  const _RenameForm(this.x);
  final Suggestion x;
  @override
  State<_RenameForm> createState() => _RenameFormState();
}

class _RenameFormState extends State<_RenameForm> {
  late final c = TextEditingController(text: widget.x.text);
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(key: const ValueKey('rename'), controller: c, autofocus: true),
        const SizedBox(height: 8),
        Muted(_t('This changes {0} records.', [widget.x.count])),
        Btns([
          Btn(_t('Cancel'), () => closeSheet(context)),
          Btn(_t('Save'), () {
            final v = c.text.trim();
            if (v.isEmpty) return toast(_t('Write a description'));
            final snap = app.snapshot(), n = app.b.renameDesc(widget.x.text, widget.x.rank == 1 ? 'income' : 'expense', v);
            closeAll();
            commit();
            toast(_t('Changed in {0} records', [n]), undo: snap);
          }, kind: BtnKind.primary, key: const ValueKey('save-rename')),
        ]),
      ]);
}

/* ---------- settings ---------- */
Future<void> openCurrency() => openSheet(_t('Currency'), const _CurrencyForm());

class _CurrencyForm extends StatefulWidget {
  const _CurrencyForm();
  @override
  State<_CurrencyForm> createState() => _CurrencyFormState();
}

class _CurrencyFormState extends State<_CurrencyForm> {
  final own = TextEditingController();
  @override
  void dispose() {
    own.dispose();
    super.dispose();
  }

  void _use(String c, int after) {
    app.s['currency'] = c;
    app.s['curAfter'] = after;
    closeSheet(context);
    commit();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [for (final (c, after) in currencies) ChoiceChip(label: Text(app.b.curName(c)), selected: app.s['currency'] == c, onSelected: (_) => _use(c, after))]),
        Label(_t('Or type your own')),
        Row(children: [
          Expanded(child: TextField(controller: own, maxLength: 5, decoration: InputDecoration(hintText: _t('e.g. JOD'), counterText: ''))),
          const SizedBox(width: 8),
          SizedBox(
              width: 110,
              child: Btn(_t('Use'), () {
                final v = own.text.replaceAll(RegExp('[<>&"\']'), '').trim();
                if (v.isNotEmpty) _use(v, v.length > 1 ? 1 : 0);
              }, kind: BtnKind.primary)),
        ]),
      ]);
}

Future<void> openLockSettings() async {
  if (!app.lockOn) {
    return openSheet(
      _t('Before you turn on the lock'),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_t('If you forget the PIN nobody can recover it. The only way back in is to erase the data and restore a backup. Make a backup first.')),
        Btns([Btn(_t('Back up now'), openBackup), Btn(_t('Choose a PIN'), choosePin, kind: BtnKind.primary)]),
      ]),
    );
  }
  if (!await askPin(_t('Enter your PIN'), app.checkPin)) return;
  final can = await biometric.available();
  await openSheet(
    _t('🔒 App lock'),
    _Live((context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SwitchListTile(
            key: const ValueKey('bio-switch'),
            contentPadding: EdgeInsets.zero,
            secondary: Icon(Icons.fingerprint, size: 30, color: pal.brand),
            title: Text(_t('Open with fingerprint or face'), style: bold),
            subtitle: Muted(_t(can ? 'The PIN still works if it does not.' : 'No fingerprint or face that apps can use was found. Add one in the phone’s own settings, then come back.')),
            value: app.biometricKey != null,
            onChanged: !can && app.biometricKey == null
                ? null
                : (on) {
                    if (on) {
                      turnOnBiometric();
                    } else {
                      app.setBiometric(null);
                    }
                  },
          ),
          Btns([
            Btn(_t('Turn off'), () {
              closeAll();
              app.removePin();
              toast(_t('App lock is off'));
            }, kind: BtnKind.danger),
            Btn(_t('Change PIN'), choosePin, kind: BtnKind.primary),
          ]),
        ])),
  );
}

Future<void> eraseEverything() async {
  if (!await ask(_t('Erase ALL transactions, goals and settings? This cannot be undone.'), 'Erase') || !await ask(_t('Are you really sure?'), 'Erase')) return;
  hideToast();
  app.eraseAll();
  toast(_t('All data erased'));
}

/* ---------- backup ---------- */
/// Returns true unless the person closed the share menu without choosing anything.
Future<bool> _share(BuildContext context, String name, Uint8List bytes, String mime) async {
  // The share menu on iPad needs a place on the screen to open from.
  final box = context.findRenderObject() as RenderBox?;
  final from = box != null && box.hasSize ? box.localToGlobal(Offset.zero) & Size(box.size.width, math.min(box.size.height, 200)) : null;
  try {
    final r = await SharePlus.instance.share(ShareParams(files: [XFile.fromData(bytes, mimeType: mime, name: name)], fileNameOverrides: [name], sharePositionOrigin: from));
    return r.status != ShareResultStatus.dismissed;
  } catch (e) {
    debugPrint('Share failed: $e');
    toast(_t(mime == 'application/json' ? 'The share menu did not open. Use Copy instead.' : 'The file could not be saved. Try again.'));
    return false;
  }
}

/// Replaced in tests, which have no share menu.
Future<bool> Function(BuildContext context, String name, Uint8List bytes, String mime) shareFile = _share;

Future<void> openBackup() {
  final text = app.snapshot();
  return openSheet(
    _t('Back up data'),
    _TextOut(text, _t('Copy this text and keep it somewhere safe (notes app, email to yourself). Use “Restore from backup” to load it again.'), 'pocket-budget-${today()}.json', 'application/json', onDone: app.backedUp),
  );
}

Future<void> openExcel() => openSheet(_t('Export to Excel'), const ExcelForm());

/// Pick a month or any two dates, see the totals, then save or send the workbook.
class ExcelForm extends StatefulWidget {
  const ExcelForm({super.key});
  @override
  State<ExcelForm> createState() => _ExcelFormState();
}

class _ExcelFormState extends State<ExcelForm> {
  bool period = false, busy = false;
  String month = app.month;
  late String from = '$month-01', to = dayInMonth(month, 31);

  void _month(String m) => setState(() {
        month = m;
        from = '$m-01';
        to = dayInMonth(m, 31);
      });

  Future<String?> _date(String day, {bool year = false}) async {
    final d = await showDatePicker(context: context, initialDate: DateTime.parse(day), firstDate: DateTime(2000), lastDate: DateTime(2099, 12, 31), initialDatePickerMode: year ? DatePickerMode.year : DatePickerMode.day);
    return d == null ? null : isoDay(d);
  }

  Future<void> _export(Statement s) async {
    if (s.rows.isEmpty && s.moves.isEmpty) return toast(_t('Nothing was recorded in this period.'));
    if (busy) return;
    busy = true;
    final name = 'pocket-budget-${period ? '$from-to-$to' : month}.xlsx';
    await shareFile(context, name, buildWorkbook(app.b, s), 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    busy = false;
  }

  @override
  Widget build(BuildContext context) {
    final s = statement(app.b, from, to);
    Widget line(String l, String v, {Color? color, double size = 15}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [Expanded(child: Text(l, style: size > 15 ? bold : null)), const SizedBox(width: 8), Expanded(child: Align(alignment: AlignmentDirectional.centerEnd, child: Fit(v, size: size, color: color, align: AlignmentDirectional.centerEnd)))]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Seg({'month': _t('A full month'), 'period': _t('From date to date')}, period ? 'period' : 'month', (v) {
        period = v == 'period';
        _month(month);
      }),
      const SizedBox(height: 12),
      if (!period)
        Row(children: [
          IconButton(key: const ValueKey('month-back'), tooltip: _t('Previous month'), icon: const Icon(Icons.chevron_left), onPressed: () => _month(addMonths(month, -1))),
          Expanded(
            child: _PickBox(app.b.monthLabel(month), Icons.calendar_today_outlined, () async {
              final d = await _date('$month-01', year: true);
              if (d != null) _month(monthOf(d));
            }),
          ),
          IconButton(key: const ValueKey('month-next'), tooltip: _t('Next month'), icon: const Icon(Icons.chevron_right), onPressed: () => _month(addMonths(month, 1))),
        ])
      else
        Row(children: [
          for (final (i, l) in ['From', 'To'].indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Muted(_t(l)),
                const SizedBox(height: 4),
                _PickBox(app.b.fullDate(i == 0 ? from : to), Icons.calendar_today_outlined, () async {
                  final d = await _date(i == 0 ? from : to);
                  if (d == null) return;
                  setState(() {
                    i == 0 ? from = d : to = d;
                    // Keep the two dates in order.
                    if (from.compareTo(to) > 0) i == 0 ? to = d : from = d;
                  });
                }),
              ]),
            ),
          ],
        ]),
      Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(12)),
        child: Column(children: [
          line(_t('Transactions'), '${s.rows.length}'),
          line(_t('Income'), _fmt(s.income), color: pal.inc),
          line(_t('Expenses'), _fmt(s.expense), color: pal.exp),
          Divider(height: 12, color: pal.line),
          line(_t('Balance'), _fmt(s.balance), size: 19, color: s.balance < 0 ? pal.exp : null),
          if (s.goals != 0) ...[
            line(_t('To goals'), _fmt(s.goals), color: pal.goal),
            line(_t('Left after goals'), _fmt(s.afterGoals)),
          ],
        ]),
      ),
      const SizedBox(height: 8),
      Muted(_t('The file lists every transaction and goal movement in this period, then the totals and the balance. Your goals are on a second sheet.')),
      Btns([Btn(_t('Export Excel file'), () => _export(s), kind: BtnKind.primary, key: const ValueKey('export'))]),
    ]);
  }
}

/* ---------- import from Excel ---------- */
/// Replaced in tests, which have no file picker.
Future<Uint8List?> Function() pickWorkbook = () async {
  const types = XTypeGroup(label: 'Excel', extensions: ['xlsx'], mimeTypes: ['application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'application/octet-stream'], uniformTypeIdentifiers: ['org.openxmlformats.spreadsheetml.sheet', 'public.data']);
  final f = await openFile(acceptedTypeGroups: const [types]);
  return f?.readAsBytes();
};

Future<void> openImport() => openSheet(_t('Import from Excel'), const ImportForm());

class ImportForm extends StatefulWidget {
  const ImportForm({super.key});
  @override
  State<ImportForm> createState() => _ImportFormState();
}

class _ImportFormState extends State<ImportForm> {
  ImportPlan? plan;
  bool busy = false;
  final Map<ImportStep, int> _shown = {ImportStep.add: 30, ImportStep.edit: 30, ImportStep.ask: 30};

  Future<void> _pick() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final bytes = await pickWorkbook();
      if (bytes == null || !mounted) return;
      final p = planImport(app.b, bytes);
      setState(() => plan = p);
    } on ImportError catch (e) {
      toast(_t(e.message));
    } catch (e) {
      debugPrint('Import failed: $e');
      toast(_t('The file could not be read.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _save() {
    final p = plan!, n = p.count;
    if (p.undecided) return toast(_t('Choose what to do with the lines that need your decision.'));
    if (n == 0) return toast(_t('Nothing is selected.'));
    Json? next;
    String? goal;
    try {
      (next, goal) = applyImport(app.b, p);
    } catch (e) {
      debugPrint('Import refused: $e');
      return toast(_t('The file could not be read.'));
    }
    if (next == null) return toast(_t('In “{0}”, more would be withdrawn than was saved. Nothing was imported.', [goal]));
    final snap = app.snapshot();
    app.b.s = next;
    closeSheet(context);
    commit();
    toast(_t('Imported: {0}', [n]), undo: snap);
  }

  String _group(Rec r) {
    if (r.type != 'goal') return '${app.b.cat(r.group)['icon']} ${app.b.cname(app.b.cat(r.group))}';
    final g = [...app.b.goals, ...plan!.goals.map((c) => c.goal)].where((g) => g['id'] == r.group).firstOrNull;
    return '${g?['icon'] ?? '🎯'} ${g?['name'] ?? ''}';
  }

  String _money(Rec r) => r.type == 'goal' ? _fmt(r.amount, '+') : _fmt(r.amount, r.type == 'income' ? '+' : '−');

  String _was(String old, String now) => _t('from {0} to {1}', [old, now]);
  String _changes(Rec o, Rec r) => [
        if (o.amount != r.amount || o.type != r.type) _was(_money(o), _money(r)),
        if (o.note != r.note) _was(o.note.isEmpty ? '—' : o.note, r.note.isEmpty ? '—' : r.note),
        if (o.date != r.date) _was(app.b.dayLabel(o.date), app.b.dayLabel(r.date)),
        if (o.group != r.group) _was(_group(o), _group(r)),
      ].join('\n');

  Widget _line(String title, String sub, {Widget? end, bool? on, ValueChanged<bool>? tap}) => InkWell(
        onTap: tap == null ? null : () => tap(!on!),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            if (tap != null) Checkbox(value: on, onChanged: (v) => tap(v ?? false)),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: bold.copyWith(fontSize: 14)), Muted(sub)])),
            if (end != null) ...[const SizedBox(width: 8), end],
          ]),
        ),
      );

  Widget _amountOf(Rec r) => ConstrainedBox(constraints: const BoxConstraints(maxWidth: 110), child: Fit(_money(r), size: 14, align: AlignmentDirectional.centerEnd, color: r.type == 'income' ? pal.inc : r.type == 'goal' ? pal.goal : null));

  List<Widget> _section(ImportStep step, String title, Widget Function(ImportItem x) build) {
    final l = plan!.of(step).toList(), n = _shown[step]!;
    if (l.isEmpty) return const [];
    return [
      Label('$title (${l.length})'),
      Rows([for (final x in l.take(n)) build(x)]),
      if (l.length > n) Center(child: Link(_t('Show more ({0})', [l.length - n]), () => setState(() => _shown[step] = n + 100))),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = plan;
    if (p == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_t('Choose a file exported from this app, even after editing it or adding lines, or any sheet with these columns: date, description, category, income, expenses.')),
        const SizedBox(height: 8),
        Muted(_t('You will see what changes before anything is saved. Lines missing from the file are never deleted from the app.')),
        Btns([Btn(busy ? '…' : '📁 ${_t('Choose an Excel file')}', busy ? null : _pick, kind: BtnKind.primary, key: const ValueKey('pick'))]),
      ]);
    }
    final asks = p.of(ImportStep.ask).toList();
    Widget stat(int n, String l, Color c) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(99)),
          child: Text('$n $l', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c)),
        );
    void all(Choice c) => setState(() {
          for (final x in asks) {
            x.choice = c;
          }
        });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        stat(p.of(ImportStep.add).length, _t('new'), pal.inc),
        stat(p.of(ImportStep.edit).length, _t('changed'), pal.brand),
        if (asks.isNotEmpty) stat(asks.length, _t('need your decision'), pal.warn),
        if (p.goals.isNotEmpty) stat(p.goals.length, _t('goals'), pal.goal),
        stat(p.same, _t('already there'), pal.muted),
      ]),
      const SizedBox(height: 8),
      if (p.unknown > 0) Muted(_t('{0} lines have a category the app does not know. They go to “Other”.', [p.unknown])),
      if (p.shares > 0) Muted(_t('Monthly shares of goals are not imported. The app works them out from your income.')),
      if (p.problems.isNotEmpty) ...[
        const SizedBox(height: 8),
        Warn('⚠️ ${_t('Lines that will be skipped ({0})', [p.problems.length])}\n${p.problems.take(20).join('\n')}${p.problems.length > 20 ? '\n…' : ''}'),
      ],
      ..._section(
        ImportStep.ask,
        _t('Need your decision'),
        (x) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${app.b.dayLabel(x.rec.date)} · ${_group(x.rec)}', style: bold.copyWith(fontSize: 14)),
            Muted('${_t('In the app')}: ${_money(x.old!)}${x.old!.note.isEmpty ? '' : ' · ${x.old!.note}'}'),
            Muted('${_t('In the file')}: ${_money(x.rec)}${x.rec.note.isEmpty ? '' : ' · ${x.rec.note}'}'),
            const SizedBox(height: 6),
            Seg({'edit': _t('Change it'), 'add': _t('Add as new'), 'skip': _t('Skip')}, x.choice?.name ?? '', (v) => setState(() => x.choice = Choice.values.byName(v)), key: ValueKey('ask-${x.rec.row}')),
          ]),
        ),
      ),
      if (asks.length > 1) Wrap(alignment: WrapAlignment.center, spacing: 8, children: [Link(_t('Change all'), () => all(Choice.edit)), Link(_t('Add all as new'), () => all(Choice.add)), Link(_t('Skip all'), () => all(Choice.skip))]),
      if (p.goals.isNotEmpty) ...[
        Label('${_t('Goals')} (${p.goals.length})'),
        Rows([for (final c in p.goals) _line('${c.goal['icon']} ${c.goal['name']}', c.isNew ? _t('New goal') : c.what.join('\n'), on: c.on, tap: (v) => setState(() => _goal(c, v)))]),
      ],
      ..._section(ImportStep.edit, _t('Changed'), (x) => _line('${x.old!.note.isEmpty ? _group(x.old!) : x.old!.note} · ${app.b.dayLabel(x.old!.date)}', _changes(x.old!, x.rec), on: x.on, tap: (v) => setState(() => x.on = v))),
      ..._section(ImportStep.add, _t('New'), (x) => _line(x.rec.note.isEmpty ? _group(x.rec) : x.rec.note, '${_group(x.rec)} · ${app.b.dayLabel(x.rec.date)}', end: _amountOf(x.rec), on: x.on, tap: (v) => setState(() => x.on = v))),
      if (p.items.isEmpty && p.goals.isEmpty) Empty('👌', _t('Everything in this file is already in the app.')),
      Btns([Btn(_t('Cancel'), () => closeSheet(context)), if (p.items.isNotEmpty || p.goals.isNotEmpty) Btn('${_t('Import')} (${p.count})', _save, kind: BtnKind.primary, key: const ValueKey('import'))]),
    ]);
  }

  /// Leaving out a new goal leaves out its movements too.
  void _goal(GoalChange c, bool on) {
    c.on = on;
    if (c.isNew) {
      for (final x in plan!.items) {
        if (x.rec.type == 'goal' && x.rec.group == c.goal['id']) x.on = on;
      }
    }
  }
}

class _TextOut extends StatelessWidget {
  const _TextOut(this.text, this.about, this.file, this.mime, {this.onDone});
  final String text, about, file, mime;
  final VoidCallback? onDone;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Muted(about),
        Container(
          height: 130,
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(12)),
          child: SingleChildScrollView(child: Text(text.length > 3000 ? '${text.substring(0, 3000)}…' : text, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 11))),
        ),
        Btns([
          Btn(_t('Copy'), () async {
            await copyText(text);
            onDone?.call();
          }),
          Btn(_t('Save or send a file'), () async {
            if (await shareFile(context, file, Uint8List.fromList(utf8.encode(text)), mime)) onDone?.call();
          }, kind: BtnKind.primary),
        ]),
      ]);
}

Future<void> openRestore() => openSheet(_t('Restore from backup'), const RestoreForm());

class RestoreForm extends StatefulWidget {
  const RestoreForm({super.key});
  @override
  State<RestoreForm> createState() => _RestoreFormState();
}

class _RestoreFormState extends State<RestoreForm> {
  final c = TextEditingController();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  Future<void> _file() async {
    try {
      const types = XTypeGroup(label: 'Backup', extensions: ['json', 'txt'], mimeTypes: ['application/json', 'text/plain', 'application/octet-stream'], uniformTypeIdentifiers: ['public.json', 'public.plain-text', 'public.data']);
      final f = await openFile(acceptedTypeGroups: const [types]);
      if (f == null) return;
      await _restore(utf8.decode(await f.readAsBytes(), allowMalformed: true));
    } catch (e) {
      debugPrint('Open failed: $e');
      toast(_t('That doesn’t look like a valid backup'));
    }
  }

  Future<void> _restore(String text) async {
    final Json d;
    try {
      d = clean(jsonDecode(text.replaceFirst('\ufeff', '').trim()), true);
    } catch (_) {
      return toast(_t('That doesn’t look like a valid backup'));
    }
    if (!await ask(_t('Replace all current data with this backup?')) || !mounted) return;
    final snap = app.snapshot();
    app.b.s = d;
    app.b.changed();
    app.b.genRecurring();
    app.month = curMonth();
    closeSheet(context);
    commit();
    toast(_t('Backup restored'), undo: snap);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Muted(_t('Paste the backup text. This replaces everything currently in the app.')),
        const SizedBox(height: 10),
        Btn('📁 ${_t('Choose a backup file')}', _file),
        Label(_t('Or paste the backup text:')),
        TextField(key: const ValueKey('paste'), controller: c, minLines: 4, maxLines: 6, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12), decoration: InputDecoration(hintText: _t('Paste here…'))),
        Btns([Btn(_t('Cancel'), () => closeSheet(context)), Btn(_t('Restore'), () => _restore(c.text), kind: BtnKind.primary, key: const ValueKey('restore'))]),
      ]);
}
