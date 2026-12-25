/// Writes a period as a real Excel workbook (.xlsx). First sheet: one line per transaction and goal
/// movement, with income, expenses and goals in their own columns, then the totals and the balance as
/// formulas. Second sheet: the goals. A hidden column holds each line's code, so an edited file can be
/// imported back onto the same records.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'core.dart';

/// Money put into a goal (or taken out, when negative). [share] marks the automatic part of the income.
class GoalMove {
  GoalMove(this.goal, this.date, this.amount, this.note, this.code, {this.share = false});
  final Json goal;
  final String date, note, code;
  final num amount;
  final bool share;
}

class Statement {
  Statement(this.from, this.to, this.rows, this.moves, this.income, this.expense);
  final String from, to;
  final List<Json> rows;
  final List<GoalMove> moves;
  final num income, expense;
  num get goals => r2(sum(moves.map((x) => x.amount)));
  num get balance => r2(income - expense);
  num get afterGoals => r2(balance - goals);
}

/// Everything recorded from one day to another, both included, oldest first.
Statement statement(Budget b, String from, String to) {
  bool within(String d) => d.compareTo(from) >= 0 && d.compareTo(to) <= 0;
  final indexed = [
    for (final (i, x) in b.txns.indexed)
      if (within(x['date'])) (i, x as Json)
  ]..sort((a, c) {
      final d = (a.$2['date'] as String).compareTo(c.$2['date']);
      return d != 0 ? d : a.$1 - c.$1;
    });
  final rows = [for (final x in indexed) x.$2];
  num total(String type) => r2(sum(rows.where((x) => x['type'] == type).map((x) => x['amount'] as num)));
  final moves = <GoalMove>[];
  for (final Json g in b.goals.cast<Json>()) {
    for (final a in g['adjust']) {
      if (within(a['date'])) moves.add(GoalMove(g, a['date'], a['amount'], ((a['note'] as String?) ?? '').trim(), 'goal:${g['id']}:${a['id']}'));
    }
    // A goal's monthly share has no day of its own, so it counts when the whole month is in the period.
    for (var m = monthOf(from); m.compareTo(monthOf(to)) <= 0 && m.compareTo(curMonth()) <= 0; m = addMonths(m, 1)) {
      if (from.compareTo('$m-01') > 0 || to.compareTo(dayInMonth(m, 31)) < 0) continue;
      final share = b.goalMonth(g, m).alloc;
      if (share != 0) moves.add(GoalMove(g, dayInMonth(m, 31), share, b.t('Monthly share'), 'share:${g['id']}:$m', share: true));
    }
  }
  return Statement(from, to, rows, moves, total('income'), total('expense'));
}

/// The parts of a goal that its line does not show, kept so a new phone gets the same goal back.
String goalDetails(Json g) => jsonEncode({
      for (final k in ['id', 'icon', 'color', 'startMonth', 'alloc', 'targets', 'paused', '_resume'])
        if (g[k] != null) k: g[k]
    });

String _xml(String s) => s
    .replaceAll(RegExp('[\u0000-\u0008\u000b\u000c\u000e-\u001f\ufffe\uffff]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

int _serial(String day) {
  final d = DateTime.parse(day);
  return DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1899, 12, 30)).inDays;
}

Uint8List buildWorkbook(Budget b, Statement s) {
  final t = b.t, cur = b.curName();
  // Text cells are stored as text, so a description starting with "=" is never run as a formula.
  String text(String ref, String v, int style) => '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">${_xml(v)}</t></is></c>';
  String number(String ref, num v, int style) => '<c r="$ref" s="$style"><v>${numText(v)}</v></c>';
  String formula(String ref, String f, num v, int style) => '<c r="$ref" s="$style"><f>$f</f><v>${numText(v)}</v></c>';
  String blank(String ref, int style) => '<c r="$ref" s="$style"/>';
  String row(int n, String cells, [int height = 20]) => '<row r="$n" ht="$height" customHeight="1">$cells</row>';
  String heads(int n, List<String> l) => row(n, [for (final (i, h) in l.indexed) text('${'ABCDEFGHIJ'[i]}$n', h, 2)].join(), 24);

  /* transactions */
  final out = StringBuffer()
    ..write(row(1, text('A1', t('Transactions from {0} to {1}', [b.fullDate(s.from), b.fullDate(s.to)]), 1), 26))
    ..write(heads(3, [t('Date'), t('Description'), t('Category'), '${t('Income')} ($cur)', '${t('Expenses')} ($cur)', '${t('Goals')} ($cur)', t('Code (do not change)')]));
  final lines = <(String, String, String, int, num, String)>[
    for (final x in s.rows) (x['date'], ((x['note'] as String?) ?? '').trim(), b.cname(b.cat(x['catId'])), x['type'] == 'income' ? 0 : 1, x['amount'], x['id']),
    for (final x in s.moves) (x.date, x.note, '${t('Goal')}: ${x.goal['name']}', 2, x.amount, x.code),
  ];
  final order = [for (var i = 0; i < lines.length; i++) i]..sort((x, y) {
      final d = lines[x].$1.compareTo(lines[y].$1);
      return d != 0 ? d : x - y;
    });
  var n = 3;
  for (final i in order) {
    n++;
    final (date, note, category, column, amount, code) = lines[i];
    out.write('<row r="$n">${number('A$n', _serial(date), 3)}${text('B$n', note, 4)}${text('C$n', category, 4)}${[for (var c = 0; c < 3; c++) c == column ? number('${'DEF'[c]}$n', amount, 5) : blank('${'DEF'[c]}$n', 5)].join()}${text('G$n', code, 11)}</row>');
  }
  final last = n < 4 ? 4 : n, total = last + 1, bal = last + 2, after = last + 3;
  String closing(int n, String label, num v, String f, int ls, int vs) => row(n, '${text('A$n', label, ls)}${blank('B$n', ls)}${blank('C$n', ls)}${formula('D$n', f, v, vs)}${blank('E$n', vs)}${blank('F$n', vs)}', 28);
  out
    ..write(row(total, '${text('A$total', t('Total'), 6)}${blank('B$total', 6)}${blank('C$total', 6)}${formula('D$total', 'SUM(D4:D$last)', s.income, 7)}${formula('E$total', 'SUM(E4:E$last)', s.expense, 7)}${formula('F$total', 'SUM(F4:F$last)', s.goals, 7)}', 24))
    ..write(closing(bal, t('Balance (income − expenses)'), s.balance, 'D$total-E$total', 8, 9))
    ..write(closing(after, t('Left after goals'), s.afterGoals, 'D$bal-F$total', 6, 10));
  const ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main', rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships', head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
  String sheet(String rows, int headRow, List<int> widths, List<String> merges, {required int hidden}) => '$head<worksheet xmlns="$ns"><sheetPr><pageSetUpPr fitToPage="1"/></sheetPr><sheetViews><sheetView showGridLines="0" workbookViewId="0"${b.isAr ? ' rightToLeft="1"' : ''}><pane ySplit="$headRow" topLeftCell="A${headRow + 1}" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight="18"/>'
      '<cols>${[for (final (i, w) in widths.indexed) '<col min="${i + 1}" max="${i + 1}" width="$w" customWidth="1"${i + 1 >= hidden ? ' hidden="1"' : ''}/>'].join()}</cols>'
      '<sheetData>$rows</sheetData>${merges.isEmpty ? '' : '<mergeCells count="${merges.length}">${merges.map((m) => '<mergeCell ref="$m"/>').join()}</mergeCells>'}<pageMargins left="0.5" right="0.5" top="0.6" bottom="0.6" header="0.3" footer="0.3"/><pageSetup paperSize="9" fitToHeight="0"/></worksheet>';
  final main = sheet('$out', 3, [14, 36, 20, 16, 16, 16, 20], ['A1:F1', 'A$total:C$total', for (final x in [bal, after]) ...['A$x:C$x', 'D$x:F$x']], hidden: 7);

  /* goals */
  final gs = StringBuffer(heads(1, [t('Goal name'), '${t('Target amount')} ($cur)', t('Monthly share'), t('Share type'), t('Saved before the app'), t('Start month'), t('Deadline'), '${t('Saved so far')} ($cur)', t('Code (do not change)')]));
  for (final (i, g) in b.goals.indexed) {
    final n = i + 2, r = Budget.ruleFor(g, curMonth());
    gs.write('<row r="$n">${text('A$n', g['name'], 4)}${number('B$n', g['target'], 5)}${number('C$n', (r?['value'] as num?) ?? 0, 5)}${text('D$n', t(r?['type'] == 'fixed' ? 'Fixed amount' : '% of income'), 4)}${number('E$n', (g['initial'] as num?) ?? 0, 5)}${text('F$n', g['startMonth'], 4)}${text('G$n', (g['deadline'] as String?) ?? '', 4)}${number('H$n', b.goalSaved(g), 5)}${text('I$n', goalDetails(g), 11)}</row>');
  }
  final goalSheet = sheet('$gs', 1, [28, 18, 16, 18, 20, 14, 14, 18, 20], const [], hidden: 9);
  const line = '<border><left/><right/><top/><bottom style="thin"><color rgb="FFE2E8F0"/></bottom><diagonal/></border>';
  String xf(int num, int font, int fill, int border, String align) => '<xf numFmtId="$num" fontId="$font" fillId="$fill" borderId="$border" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center" $align/></xf>';
  final styles = '$head<styleSheet xmlns="$ns"><numFmts count="2"><numFmt numFmtId="164" formatCode="yyyy\\-mm\\-dd"/><numFmt numFmtId="165" formatCode="#,##0.00;[Red]\\-#,##0.00"/></numFmts>'
      '<fonts count="4"><font><sz val="11"/><name val="Arial"/></font><font><b/><sz val="14"/><name val="Arial"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Arial"/></font><font><b/><sz val="11"/><name val="Arial"/></font></fonts>'
      '<fills count="5"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>${['FF0F766E', 'FFF1F5F9', 'FFCCFBF1'].map((c) => '<fill><patternFill patternType="solid"><fgColor rgb="$c"/><bgColor indexed="64"/></patternFill></fill>').join()}</fills>'
      '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>$line</borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="12"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '${xf(0, 1, 0, 0, '')}${xf(0, 2, 2, 0, 'horizontal="center"')}${xf(164, 0, 0, 1, 'horizontal="center"')}${xf(0, 0, 0, 1, 'wrapText="1"')}${xf(165, 0, 0, 1, '')}${xf(0, 3, 3, 0, '')}${xf(165, 3, 3, 0, '')}${xf(0, 3, 4, 0, '')}${xf(165, 3, 4, 0, 'horizontal="center"')}${xf(165, 3, 3, 0, 'horizontal="center"')}${xf(49, 0, 0, 0, 'horizontal="fill"')}'
      '</cellXfs></styleSheet>';
  return _zip({
    '[Content_Types].xml': '$head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>',
    '_rels/.rels': '$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '$head<workbook xmlns="$ns" xmlns:r="$rel"><sheets><sheet name="${_xml(t('Transactions'))}" sheetId="1" r:id="rId1"/><sheet name="${_xml(t('Goals'))}" sheetId="2" r:id="rId3"/></sheets><calcPr calcId="191029" fullCalcOnLoad="1"/></workbook>',
    'xl/_rels/workbook.xml.rels': '$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="$rel/styles" Target="styles.xml"/><Relationship Id="rId3" Type="$rel/worksheet" Target="worksheets/sheet2.xml"/></Relationships>',
    'xl/styles.xml': styles,
    'xl/worksheets/sheet1.xml': main,
    'xl/worksheets/sheet2.xml': goalSheet,
  });
}

/* ---------- a plain, uncompressed zip, which is what an .xlsx file is ---------- */
final List<int> _crcTable = [
  for (var n = 0; n < 256; n++)
    () {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = c & 1 == 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
      }
      return c;
    }()
];

Uint8List _zip(Map<String, String> files) {
  final body = BytesBuilder(), dir = BytesBuilder();
  List<int> le(int v, int size) => [for (var i = 0; i < size; i++) (v >>> (8 * i)) & 0xff];
  for (final e in files.entries) {
    final name = utf8.encode(e.key), data = utf8.encode(e.value), at = body.length;
    var crc = 0xffffffff;
    for (final x in data) {
      crc = _crcTable[(crc ^ x) & 0xff] ^ (crc >>> 8);
    }
    crc = (crc ^ 0xffffffff) & 0xffffffff;
    // version, UTF-8 names, stored, 1 January 1980, checksum, sizes, name length, no extra field
    final info = [...le(20, 2), ...le(0x800, 2), ...le(0, 2), ...le(0, 2), ...le(0x21, 2), ...le(crc, 4), ...le(data.length, 4), ...le(data.length, 4), ...le(name.length, 2), ...le(0, 2)];
    body
      ..add([0x50, 0x4b, 3, 4, ...info, ...name])
      ..add(data);
    dir.add([0x50, 0x4b, 1, 2, ...le(20, 2), ...info, ...le(0, 2), ...le(0, 2), ...le(0, 2), ...le(0, 4), ...le(at, 4), ...name]);
  }
  final start = body.length, size = dir.length;
  body
    ..add(dir.takeBytes())
    ..add([0x50, 0x4b, 5, 6, ...le(0, 4), ...le(files.length, 2), ...le(files.length, 2), ...le(size, 4), ...le(start, 4), ...le(0, 2)]);
  return body.takeBytes();
}
