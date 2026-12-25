/// The five tabs.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app.dart';
import 'core.dart';
import 'sheets.dart';
import 'ui.dart';

String t(String k, [List<Object?> v = const []]) => app.t(k, v);
String fmt(num n, [String sign = '']) => app.fmt(n, sign);
int _pct(num a, num b) => (a / b * 100 + .5).floor();

class TxnRow extends StatelessWidget {
  const TxnRow(this.x, {super.key, this.full = false});
  final Json x;
  final bool full;
  @override
  Widget build(BuildContext context) {
    final c = app.b.cat(x['catId']), inc = x['type'] == 'income', note = ((x['note'] as String?) ?? '').trim();
    final tags = [
      if (x['recId'] != null) (t('🔁 monthly'), pal.soft, pal.muted),
      if ((x['date'] as String).compareTo(today()) > 0) (t(x['expected'] == true ? 'expected' : 'upcoming'), pal.warnBg, pal.warnText),
    ];
    return InkWell(
      onTap: () => x['expected'] == true ? toast(t('Expected item. It will be added when the month starts.')) : openTxn(x),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Badge2(c['icon'], c['color']),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(note.isEmpty ? app.b.cname(c) : note, style: bold, maxLines: full ? null : 1, overflow: full ? null : TextOverflow.ellipsis),
              Muted('${app.b.cname(c)} · ${app.b.dayLabel(x['date'])}'),
              if (tags.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Wrap(spacing: 4, runSpacing: 4, children: [
                    for (final (text, bg, fg) in tags) Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)), child: Text(text, style: TextStyle(fontSize: 11, color: fg))),
                  ]),
                ),
            ]),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 130), child: Fit(fmt(x['amount'], inc ? '+' : '−'), size: 15, color: inc ? pal.inc : null, align: AlignmentDirectional.centerEnd)),
        ]),
      ),
    );
  }
}

class Two extends StatelessWidget {
  const Two(this.a, this.b, {super.key});
  final Widget a, b;
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)]);
}

class Figure extends StatelessWidget {
  const Figure(this.label, this.value, {super.key, this.color, this.size = 20});
  final String label, value;
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Muted(label), Fit(value, size: size, color: color)]);
}

/* ---------- home ---------- */
class HomeTab extends StatelessWidget {
  const HomeTab({super.key});
  @override
  Widget build(BuildContext context) {
    final b = app.b, m = app.month, cm = curMonth(), inc = b.income(m), exp = b.expense(m), go = b.goalOut(m), lf = b.left(m), due = app.backupDue;
    final over = [for (final c in b.cats('expense')) if (((c['budget'] as num?) ?? 0) > 0 && b.spentIn(m, c['id']) >= c['budget'] * .8) c];
    final parts = [for (final c in b.cats('expense')) (c, b.spentIn(m, c['id']))].where((x) => x.$2 > 0).toList()..sort((x, y) => y.$2.compareTo(x.$2));
    final recent = [...b.txIn(m)]..sort(_newest);
    return Column(children: [
      if (due != null)
        Warn(due < 0 ? t('You have not backed up your data yet. If you lose this phone, it is gone.') : t('Your last backup was {0} ago.', [b.nDays(due)]), buttons: [Btn(t('Back up now'), openBackup), Btn(t('Later'), app.snoozeBackup)]),
      if (b.txns.isEmpty && b.goals.isEmpty)
        Panel(
          child: Column(children: [
            Empty('👋', t('Welcome to Pocket Budget'), text: '${t('1. Add your monthly income (tick “repeat monthly” for salary).')}\n${t('2. Create a goal and choose how much of your income it takes.')}\n${t('3. Log your bills, food and shopping.')}'),
            Btns([Btn(t('Add income'), () => openTxn(null, type: 'income'), kind: BtnKind.primary), Btn(t('New goal'), () => openGoal(null))]),
          ]),
        ),
      _Hero(m: m, inc: inc, exp: exp, go: go, left: lf),
      if (m.compareTo(cm) > 0 && inc == 0) Warn(t('No income expected this month yet. Add your salary with “Repeat every month” to see it here.')),
      if (over.isNotEmpty)
        Warn([
          for (final c in over)
            () {
              final num s = b.spentIn(m, c['id']), bg = c['budget'];
              return s > bg ? '⚠️ ${t('{0} is over budget by {1}', [b.cname(c), fmt(r2(s - bg))])}' : '⏳ ${t('{0} has used {1}% of its budget', [b.cname(c), _pct(s, bg)])}';
            }()
        ].join('\n')),
      if (b.goals.isNotEmpty)
        Panel(
          title: t('Goals'),
          action: t('See all'),
          onAction: () => app.go(2),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final g in b.goals) _GoalMini(g, m)]),
          ),
        ),
      Panel(
        title: t('Spending by category'),
        action: t('Budgets'),
        onAction: () => app.go(3),
        child: parts.isEmpty
            ? Empty('', t('No expenses this month yet.'))
            : Row(children: [
                SizedBox(
                  width: 120,
                  height: 120,
                  child: CustomPaint(
                    painter: _Donut([for (final (c, v) in parts) (hex(c['color']), v.toDouble())], pal.soft),
                    child: Padding(padding: const EdgeInsets.all(24), child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Muted(t('Spent')), Fit(fmt(exp.round()), size: 13, align: Alignment.center)]))),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(children: [
                    for (final (c, v) in parts.take(7))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(children: [
                          _Dot(hex(c['color'])),
                          Expanded(child: Text('${c['icon']} ${b.cname(c)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                          Text('${_pct(v, exp)}%', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        ]),
                      ),
                  ]),
                ),
              ]),
      ),
      Panel(title: t('Recent'), action: t('See all'), onAction: () => app.go(1), child: recent.isEmpty ? Empty('', t('Nothing logged this month. Tap + to add.')) : Rows([for (final x in recent.take(5)) TxnRow(x)])),
      Panel(title: t('Last 6 months'), child: _Trend(m)),
    ]);
  }
}

int _newest(Json a, Json b) {
  final d = (b['date'] as String).compareTo(a['date']);
  return d != 0 ? d : (b['id'] as String).compareTo(a['id']);
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);
  final Color color;
  @override
  Widget build(BuildContext context) => Container(width: 8, height: 8, margin: const EdgeInsetsDirectional.only(end: 5), decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

class _Hero extends StatelessWidget {
  const _Hero({required this.m, required this.inc, required this.exp, required this.go, required this.left});
  final String m;
  final num inc, exp, go, left;
  @override
  Widget build(BuildContext context) {
    final cur = m == curMonth(), days = app.b.daysLeft(), label = app.b.monthLabel(m);
    const soft = Color(0xffccfbf1);
    Widget pill(String s) => Container(margin: const EdgeInsets.only(top: 2), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2), decoration: BoxDecoration(color: Colors.white.withAlpha(40), borderRadius: BorderRadius.circular(99)), child: Text(s, style: const TextStyle(color: Colors.white, fontSize: 12)));
    Widget part(Color dot, String l, num v) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [_Dot(dot), Flexible(child: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: soft, fontSize: 12)))]),
            Fit(fmt(v.abs() >= 1e5 ? v.round() : v), size: 15, color: Colors.white),
          ]),
        );
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: pal.dark ? const [Color(0xff115e59), Color(0xff0f3d3a)] : const [Color(0xff0f766e), Color(0xff134e4a)])),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(cur ? t('Left to spend this month') : t(m.compareTo(curMonth()) > 0 ? 'Expected left in {0}' : 'Left in {0}', [label]), style: const TextStyle(color: soft, fontSize: 13)),
        Fit(fmt(left), size: 34, color: left < 0 ? const Color(0xfffecdd3) : Colors.white),
        if (cur && left > 0) pill(t('≈ {0} a day for {1}', [fmt(r2(left / days)), app.b.nDays(days)])),
        if (left < 0) pill(t('You are over by {0}', [fmt(-left)])),
        const SizedBox(height: 14),
        Row(children: [part(const Color(0xff86efac), t('Income'), inc), const SizedBox(width: 8), part(const Color(0xfffda4af), t('Spent'), exp), const SizedBox(width: 8), part(const Color(0xffc4b5fd), t('To goals'), go)]),
        if (inc > 0) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: LayoutBuilder(builder: (_, box) {
              final a = (exp / inc).clamp(0, 1).toDouble(), g = math.min(1 - a, (go / inc).clamp(0, 1).toDouble());
              return Container(height: 10, color: Colors.white.withAlpha(46), child: Row(children: [Container(width: box.maxWidth * a, color: const Color(0xfffda4af)), Container(width: box.maxWidth * g, color: const Color(0xffc4b5fd))]));
            }),
          ),
          const SizedBox(height: 6),
          Text(t('{0}% spent · {1}% to goals · {2}% free', [_pct(exp, inc), _pct(go, inc), math.max(0, _pct(left, inc))]), style: const TextStyle(color: soft, fontSize: 13)),
        ],
      ]),
    );
  }
}

class _GoalMini extends StatelessWidget {
  const _GoalMini(this.g, this.m);
  final Json g;
  final String m;
  @override
  Widget build(BuildContext context) {
    final gm = app.b.goalMonth(g, m);
    final num sv = app.b.goalSaved(g), target = g['target'];
    return InkWell(
      onTap: () => app.go(2),
      child: Container(
        width: 150,
        margin: const EdgeInsetsDirectional.only(end: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(g['icon'], style: const TextStyle(fontSize: 22)),
          Text(g['name'], maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 6),
          if (Budget.isOpen(g)) ...[Muted(t('Ongoing fund')), Fit(t('{0} saved', [fmt(sv)]), size: 14)] else ...[
            Bar(sv / target * 100, color: hex(g['color']), track: pal.line),
            const SizedBox(height: 6),
            Fit('${fmt(sv)} / ${fmt(target)}', size: 13, color: pal.muted, weight: FontWeight.w400),
          ],
          Fit(t('{0} this month', [fmt(r2(gm.alloc + gm.adj), '+')]), size: 13, color: pal.muted, weight: FontWeight.w400),
        ]),
      ),
    );
  }
}

class _Donut extends CustomPainter {
  _Donut(this.parts, this.track);
  final List<(Color, double)> parts;
  final Color track;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width / 2 - 9);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 17
      ..color = track;
    canvas.drawArc(r, 0, math.pi * 2, false, p);
    final total = parts.fold<double>(0, (a, x) => a + x.$2);
    var a = -math.pi / 2;
    for (final (c, v) in parts) {
      final s = v / total * math.pi * 2;
      canvas.drawArc(r, a, s, false, p..color = c);
      a += s;
    }
  }

  @override
  bool shouldRepaint(_Donut old) => true;
}

class _Trend extends StatelessWidget {
  const _Trend(this.m);
  final String m;
  @override
  Widget build(BuildContext context) {
    final ms = [for (var i = 5; i >= 0; i--) addMonths(m, -i)];
    final top = ms.fold<num>(1, (a, x) => math.max(a, math.max(app.b.income(x), app.b.expense(x))));
    Widget bar(num v, Color c) => Container(width: 14, height: math.max(0, v / top * 100).toDouble(), margin: const EdgeInsets.symmetric(horizontal: 1), decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)));
    return Column(children: [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final x in ms)
          Expanded(
            child: Semantics(
              label: '${app.b.monthLabel(x)}: ${t('Income')} ${fmt(app.b.income(x))}, ${t('Expenses')} ${fmt(app.b.expense(x))}',
              excludeSemantics: true,
              child: Column(children: [
                Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [bar(app.b.income(x), pal.inc), bar(app.b.expense(x), pal.exp)]),
                const SizedBox(height: 4),
                Fit(app.b.monthName(x, short: true), size: 11, color: x == m ? pal.text : pal.muted, align: Alignment.center, weight: x == m ? FontWeight.w700 : FontWeight.w400),
              ]),
            ),
          ),
      ]),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [_Dot(pal.inc), Muted(t('Income')), const SizedBox(width: 14), _Dot(pal.exp), Muted(t('Expenses'))]),
    ]);
  }
}

/* ---------- history ---------- */
class HistoryTab extends StatefulWidget {
  const HistoryTab({super.key});
  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  final _c = TextEditingController(text: app.search);
  static const _max = 200;
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// While searching, covers every month (stored entries) unless narrowed to the shown one.
  List<Json> _list(String q) {
    final b = app.b;
    return [
      for (final Json x in (q.isNotEmpty && app.allMonths ? b.txns.cast<Json>() : b.txIn(app.month)))
        if ((app.filter == 'all' || x['type'] == app.filter) &&
            (q.isEmpty ||
                norm(x['note']).contains(q) ||
                !app.descOnly && (norm(b.cat(x['catId'])['name']).contains(q) || norm(b.cname(b.cat(x['catId']))).contains(q) || numText(x['amount']).contains(q))))
          x
    ]..sort(_newest);
  }

  @override
  Widget build(BuildContext context) {
    if (_c.text != app.search) _c.text = app.search;
    final b = app.b, m = app.month, q = norm(app.search).trim(), on = q.isNotEmpty, list = _list(q);
    num total(String type) => on ? r2(sum(list.where((x) => x['type'] == type).map((x) => x['amount'] as num))) : type == 'income' ? b.income(m) : b.expense(m);
    final shown = on ? list.take(_max).toList() : list;
    final groups = <String, List<Json>>{};
    for (final x in shown) {
      groups.putIfAbsent(x['date'], () => []).add(x);
    }
    const pad = EdgeInsets.symmetric(horizontal: 14, vertical: 12);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Two(
        Panel(padding: pad, child: Figure(t(on ? 'Income found' : 'Income'), fmt(total('income')), color: pal.inc, size: 18)),
        Panel(padding: pad, child: Figure(t(on ? 'Expenses found' : 'Expenses'), fmt(total('expense')), color: pal.exp, size: 18)),
      ),
      TextField(
        key: const ValueKey('search'),
        controller: _c,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: t('Search descriptions or categories…'),
          fillColor: pal.card,
          suffixIcon: app.search.isEmpty ? const Icon(Icons.search) : IconButton(icon: const Icon(Icons.close), onPressed: () => _search('')),
        ),
        onChanged: _search,
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (k, l) in [('all', 'All'), ('expense', 'Expenses'), ('income', 'Income')])
          Material(
            color: app.filter == k ? pal.brand : pal.card,
            borderRadius: BorderRadius.circular(99),
            child: InkWell(
              key: ValueKey('filter-$k'),
              borderRadius: BorderRadius.circular(99),
              onTap: () {
                app.filter = k;
                app.refresh();
              },
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7), child: Text(t(l), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: app.filter == k ? pal.onBrand : pal.muted))),
            ),
          ),
      ]),
      if (on)
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
          Muted(t(app.allMonths ? 'Matching records in all months: {0}' : 'Matching records in {1}: {0}', [list.length, b.monthLabel(m)])),
          Link(app.allMonths ? t('Only {0}', [b.monthLabel(m)]) : t('All months'), () {
            app.allMonths = !app.allMonths;
            app.refresh();
          }),
          Link('${app.descOnly ? '• ' : ''}${t('Description only')}', () {
            app.descOnly = !app.descOnly;
            app.refresh();
          }),
        ]),
      const SizedBox(height: 8),
      if (list.isEmpty) Panel(child: Empty('🗂️', on ? t('No transactions match your search.') : t('No transactions in {0}.', [b.monthLabel(m)]))),
      if (on && list.length > _max) Padding(padding: const EdgeInsets.only(bottom: 8), child: Muted(t('Showing the latest {0}. The totals include all of them.', [_max]))),
      for (final e in groups.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
          child: Row(children: [Expanded(child: Text(b.dayLabel(e.key), style: TextStyle(fontSize: 12, color: pal.muted, fontWeight: FontWeight.w700))), Text(fmt(r2(sum(e.value.map((x) => x['type'] == 'income' ? x['amount'] as num : -(x['amount'] as num)))), '+'), style: TextStyle(fontSize: 12, color: pal.muted, fontWeight: FontWeight.w700))]),
        ),
        Panel(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: Rows([for (final x in e.value) TxnRow(x, full: true)])),
      ],
    ]);
  }

  void _search(String v) {
    final was = norm(app.search).trim().isNotEmpty;
    app.search = v;
    if (!was || norm(v).trim().isEmpty) app.allMonths = true;
    app.refresh();
  }
}

/* ---------- goals ---------- */
class GoalsTab extends StatelessWidget {
  const GoalsTab({super.key});
  @override
  Widget build(BuildContext context) {
    final b = app.b, cm = curMonth(), inc = b.income(cm), out = b.goalOut(cm);
    final asked = sum(b.goals.where((g) => g['paused'] != true).map((g) {
      final r = Budget.ruleFor(g, cm);
      return r != null && r['type'] == 'percent' ? r['value'] as num : 0;
    }));
    return Column(children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Two(Figure(t('Saved in all goals'), fmt(r2(sum(b.goals.map((g) => b.goalSaved(g)))))), Figure(t('Going to goals this month'), fmt(out), color: pal.goal)),
          const SizedBox(height: 8),
          Muted(inc > 0 ? t('That is {0}% of this month’s income ({1}).', [_pct(out, inc), fmt(inc)]) : t('Add this month’s income so percentage goals can take their share.')),
        ]),
      ),
      if (asked > 100) Warn('⚠️ ${t('Your goals ask for {0}% of income, more than you earn.', [numText(asked)])}') else if (inc > 0 && b.left(cm) < 0) Warn('⚠️ ${t('Goals plus expenses are more than your income this month.')}'),
      if (b.goals.isEmpty) Panel(child: Empty('🎯', t('No goals yet'), text: t('A goal takes a share of your income every month, as a percentage or a fixed amount, until you reach it.'))),
      for (final g in b.goals) _GoalCard(g),
      Btn(t('+ New goal'), () => openGoal(null), kind: BtnKind.primary),
    ]);
  }
}

class _GoalCard extends StatelessWidget {
  const _GoalCard(this.g);
  final Json g;
  @override
  Widget build(BuildContext context) {
    final b = app.b, cm = curMonth(), inc = b.income(cm), open = Budget.isOpen(g);
    final num sv = b.goalSaved(g), target = g['target'];
    final pct = open ? 0 : sv / target * 100, done = !open && sv >= target, r = Budget.ruleFor(g, cm), gm = b.goalMonth(g, cm), rem = r2(math.max<num>(0, target - sv)), paused = g['paused'] == true;
    final num per = paused || r == null ? 0 : (r['type'] == 'percent' ? inc * (r['value'] as num) / 100 : r['value']);
    final String deadline = g['deadline'] ?? '';
    var eta = '—';
    if (done) {
      eta = t('Reached 🎉');
    } else if (!open && per > 0) {
      final n = math.min(1200, (rem / per).ceil());
      eta = '${b.monthLabel(addMonths(cm, n))} (${b.nMonths(n)})';
    }
    final rule = paused ? t('Paused') : r == null ? '—' : r['type'] == 'percent' ? t('{0}% of income', [numText(r['value'])]) : t('{0} / month', [fmt(r['value'])]);
    Widget cell(String l, String v) => Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(12)), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text(l, style: TextStyle(fontSize: 12, color: pal.muted)), Fit(v, size: 14)]));
    final cells = [
      cell(t('This month'), fmt(r2(gm.alloc + gm.adj))),
      if (open) cell(t('Per year at this rate'), fmt(r2(per * 12))) else ...[cell(t('Remaining'), fmt(rem)), cell(t('Est. finish'), eta)],
      if (deadline.isNotEmpty && !done && !open) cell(t('Needed to hit {0}', [b.monthLabel(deadline)]), t('{0}/mo', [fmt(((rem + gm.alloc) / math.max(1, monthsBetween(cm, deadline) + 1) * 100 - 1e-6).ceil() / 100)])) else cell(t('Started'), b.monthLabel(g['startMonth'])),
    ];
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Badge2(g['icon'], g['color']),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(g['name'], style: bold), Muted('$rule${deadline.isNotEmpty ? ' · ${t('by {0}', [b.monthLabel(deadline)])}' : ''}')])),
          Link(t('Edit'), () => openGoal(g)),
          IconButton(tooltip: t('Delete'), icon: Icon(Icons.delete_outline, color: pal.exp), onPressed: () => deleteGoal(g)),
        ]),
        const SizedBox(height: 10),
        if (open)
          Row(children: [Expanded(child: Fit(fmt(sv), size: 20)), Muted(t('saved · no target'))])
        else ...[
          Bar(pct, color: hex(g['color'])),
          const SizedBox(height: 6),
          Row(children: [Expanded(child: Fit(fmt(sv), size: 14)), const SizedBox(width: 8), Flexible(child: Fit(t('{0}% of {1}', [pct.floor(), fmt(target)]), size: 13, color: pal.muted, weight: FontWeight.w400, align: AlignmentDirectional.centerEnd))]),
        ],
        for (var i = 0; i < cells.length; i += 2) Padding(padding: const EdgeInsets.only(top: 8), child: Two(cells[i], i + 1 < cells.length ? cells[i + 1] : const SizedBox())),
        Btns([Btn(t('+ Add money'), () => openGoalMoney(g, 1)), Btn(t('− Withdraw'), () => openGoalMoney(g, -1))]),
        if ((g['adjust'] as List).isNotEmpty) Center(child: Link(t('Deposits and withdrawals ({0})', [(g['adjust'] as List).length]), () => openGoalMoves(g))),
      ]),
    );
  }
}

/* ---------- budget ---------- */
class BudgetTab extends StatelessWidget {
  const BudgetTab({super.key});
  @override
  Widget build(BuildContext context) {
    final b = app.b, m = app.month, exp = b.expense(m), ec = b.cats('expense');
    num lim(Json c) => (c['budget'] as num?) ?? 0;
    final total = sum(ec.map(lim));
    final rows = [for (final c in ec) (c, b.spentIn(m, c['id']))]..sort((x, y) {
        final a = (lim(y.$1) > 0 ? 1 : 0) - (lim(x.$1) > 0 ? 1 : 0);
        return a != 0 ? a : y.$2.compareTo(x.$2);
      });
    return Column(children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Two(Figure(t('Spent'), fmt(exp)), Figure(t('Total budget'), total > 0 ? fmt(total) : t('Not set'))),
          const SizedBox(height: 10),
          if (total > 0) ...[Bar(exp / total * 100, color: exp > total ? pal.exp : null), const SizedBox(height: 6), Muted(exp > total ? t('Over by {0}', [fmt(r2(exp - total))]) : t('{0} left in budgets', [fmt(r2(total - exp))]))] else Muted(t('Tap a category to set a monthly limit.')),
        ]),
      ),
      Panel(
        title: t('Categories'),
        action: t('+ Category'),
        onAction: () => openCategory(null),
        child: Rows([
          for (final (c, s) in rows)
            InkWell(
              key: ValueKey('budget-${c['id']}'),
              onTap: () => openBudget(c),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(children: [
                  Row(children: [
                    Badge2(c['icon'], c['color']),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(b.cname(c), style: bold), Muted(lim(c) > 0 ? t('{0} of {1}', [fmt(s), fmt(lim(c))]) : t('{0} spent · no limit', [fmt(s)]))])),
                    const SizedBox(width: 8),
                    ConstrainedBox(constraints: const BoxConstraints(maxWidth: 110), child: Fit(lim(c) == 0 ? t('Set') : s > lim(c) ? t('Over {0}', [fmt(r2(s - lim(c)))]) : t('{0} left', [fmt(r2(lim(c) - s))]), size: 13, color: lim(c) > 0 && s > lim(c) ? pal.exp : pal.muted, align: AlignmentDirectional.centerEnd)),
                  ]),
                  if (lim(c) > 0) Padding(padding: const EdgeInsetsDirectional.only(start: 52, top: 8), child: Bar(s / lim(c) * 100, color: s > lim(c) ? pal.exp : s >= lim(c) * .8 ? pal.warn : hex(c['color']))),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }
}

/* ---------- settings ---------- */
class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key});
  @override
  Widget build(BuildContext context) {
    final s = app.s, b = app.b;
    Widget row(String l, String v, VoidCallback f, {Color? color}) => InkWell(
          onTap: f,
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 13), child: Row(children: [Expanded(child: Text(l, style: TextStyle(color: color))), const SizedBox(width: 8), Muted(v)])),
        );
    void cycle(String k, List<String> l) {
      s[k] = l[(l.indexOf(s[k]) + 1) % l.length];
      commit();
    }

    const pad = EdgeInsets.symmetric(horizontal: 16, vertical: 4);
    return Column(children: [
      Panel(
        padding: pad,
        child: Rows([
          row(t('💱 Currency'), b.curName(), openCurrency),
          row('🌐 ${t('Language')}', {'ar': 'العربية', 'en': 'English'}[s['lang']] ?? t('System'), () => cycle('lang', ['auto', 'ar', 'en'])),
          row(t('🌓 Theme'), t({'light': 'Light', 'dark': 'Dark'}[s['theme']] ?? 'System'), () => cycle('theme', ['auto', 'light', 'dark'])),
          row(t('🏷️ Categories'), '${b.categories.length}', openCategories),
          row(t('📝 Descriptions'), '${b.descriptions().length}', openDescriptions),
          row(t('🔒 App lock'), t(app.lockOn ? 'On' : 'Off'), openLockSettings),
          row(t('🔁 Monthly repeating items'), '${b.recurring.length}', openRecurring),
        ]),
      ),
      Panel(
        padding: pad,
        child: Rows([
          row(t('📤 Back up data'), t('Last: {0}', [app.meta['backup'] is String ? b.dayLabel(app.meta['backup']) : t('Never')]), openBackup),
          row(t('📥 Restore from backup'), '', openRestore),
          row('📄 ${t('Export to Excel')}', '', openExcel),
          row('📊 ${t('Import from Excel')}', '', openImport),
          row(t('🗑️ Erase all data'), '', eraseEverything, color: pal.exp),
        ]),
      ),
      Muted('${t('Pocket Budget · your data stays on this phone.')}\n${t('{0} transactions · {1} goals', [b.txns.length, b.goals.length])} · v8', align: TextAlign.center),
    ]);
  }
}
