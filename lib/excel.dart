/// Writes the transactions of a period as a real Excel workbook (.xlsx): one line each,
/// income and expenses in their own columns, then the totals and the balance as formulas.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'core.dart';

class Statement {
  Statement(this.from, this.to, this.rows, this.income, this.expense, this.goals);
  final String from, to;
  final List<Json> rows;
  final num income, expense;

  /// Money moved to goals in the period. Shown for information, not taken off the balance.
  final num goals;
  num get balance => r2(income - expense);
}

/// Everything recorded from one day to another, both included, oldest first.
Statement statement(Budget b, String from, String to) {
  final indexed = [
    for (final (i, x) in b.txns.indexed)
      if ((x['date'] as String).compareTo(from) >= 0 && (x['date'] as String).compareTo(to) <= 0) (i, x as Json)
  ]..sort((a, c) {
      final d = (a.$2['date'] as String).compareTo(c.$2['date']);
      return d != 0 ? d : a.$1 - c.$1;
    });
  final rows = [for (final x in indexed) x.$2];
  num total(String type) => r2(sum(rows.where((x) => x['type'] == type).map((x) => x['amount'] as num)));
  // Deposits and withdrawals have a date; a goal's monthly share counts when the whole month is in the period.
  num goals = 0;
  for (final g in b.goals) {
    goals += sum([
      for (final a in g['adjust'])
        if ((a['date'] as String).compareTo(from) >= 0 && (a['date'] as String).compareTo(to) <= 0) a['amount'] as num
    ]);
    for (var m = monthOf(from); m.compareTo(monthOf(to)) <= 0 && m.compareTo(curMonth()) <= 0; m = addMonths(m, 1)) {
      if (from.compareTo('$m-01') <= 0 && to.compareTo(dayInMonth(m, 31)) >= 0) goals += b.goalMonth(g, m).alloc;
    }
  }
  return Statement(from, to, rows, total('income'), total('expense'), r2(goals));
}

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
  final out = StringBuffer();
  // Text cells are stored as text, so a description starting with "=" is never run as a formula.
  String text(String ref, String v, int style) => '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">${_xml(v)}</t></is></c>';
  String number(String ref, num v, int style) => '<c r="$ref" s="$style"><v>${numText(v)}</v></c>';
  String formula(String ref, String f, num v, int style) => '<c r="$ref" s="$style"><f>$f</f><v>${numText(v)}</v></c>';
  String blank(String ref, int style) => '<c r="$ref" s="$style"/>';
  void row(int n, String cells, [int height = 20]) => out.write('<row r="$n" ht="$height" customHeight="1">$cells</row>');

  row(1, text('A1', t('Transactions from {0} to {1}', [b.fullDate(s.from), b.fullDate(s.to)]), 1), 26);
  row(3, [
    for (final (i, h) in [t('Date'), t('Description'), t('Category'), '${t('Income')} ($cur)', '${t('Expenses')} ($cur)'].indexed) text('${'ABCDE'[i]}3', h, 2)
  ].join(), 24);
  var n = 3;
  for (final x in s.rows) {
    n++;
    final inc = x['type'] == 'income';
    final num a = x['amount'];
    out.write('<row r="$n">${number('A$n', _serial(x['date']), 3)}${text('B$n', ((x['note'] as String?) ?? '').trim(), 4)}${text('C$n', b.cname(b.cat(x['catId'])), 4)}${inc ? number('D$n', a, 5) : blank('D$n', 5)}${inc ? blank('E$n', 5) : number('E$n', a, 5)}</row>');
  }
  final last = n < 4 ? 4 : n, total = last + 1, bal = last + 2;
  row(total, '${text('A$total', t('Total'), 6)}${blank('B$total', 6)}${blank('C$total', 6)}${formula('D$total', 'SUM(D4:D$last)', s.income, 7)}${formula('E$total', 'SUM(E4:E$last)', s.expense, 7)}', 24);
  row(bal, '${text('A$bal', t('Balance (income − expenses)'), 8)}${blank('B$bal', 8)}${blank('C$bal', 8)}${formula('D$bal', 'D$total-E$total', s.balance, 9)}${blank('E$bal', 9)}', 28);
  var end = bal;
  if (s.goals != 0) {
    end = bal + 2;
    row(end, '${text('A$end', t('Moved to goals (not taken off the balance)'), 4)}${blank('B$end', 4)}${blank('C$end', 4)}${number('D$end', s.goals, 5)}');
  }
  const ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main', rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships', head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
  final merges = ['A1:E1', 'A$total:C$total', 'A$bal:C$bal', 'D$bal:E$bal', if (end != bal) 'A$end:C$end'];
  final sheet = '$head<worksheet xmlns="$ns"><sheetPr><pageSetUpPr fitToPage="1"/></sheetPr><sheetViews><sheetView showGridLines="0" workbookViewId="0"${b.isAr ? ' rightToLeft="1"' : ''}><pane ySplit="3" topLeftCell="A4" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight="18"/>'
      '<cols><col min="1" max="1" width="14" customWidth="1"/><col min="2" max="2" width="36" customWidth="1"/><col min="3" max="3" width="18" customWidth="1"/><col min="4" max="5" width="18" customWidth="1"/></cols>'
      '<sheetData>$out</sheetData><mergeCells count="${merges.length}">${merges.map((m) => '<mergeCell ref="$m"/>').join()}</mergeCells><pageMargins left="0.5" right="0.5" top="0.6" bottom="0.6" header="0.3" footer="0.3"/><pageSetup paperSize="9" fitToHeight="0"/></worksheet>';
  const line = '<border><left/><right/><top/><bottom style="thin"><color rgb="FFE2E8F0"/></bottom><diagonal/></border>';
  String xf(int num, int font, int fill, int border, String align) => '<xf numFmtId="$num" fontId="$font" fillId="$fill" borderId="$border" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center" $align/></xf>';
  final styles = '$head<styleSheet xmlns="$ns"><numFmts count="2"><numFmt numFmtId="164" formatCode="yyyy\\-mm\\-dd"/><numFmt numFmtId="165" formatCode="#,##0.00;[Red]\\-#,##0.00"/></numFmts>'
      '<fonts count="4"><font><sz val="11"/><name val="Arial"/></font><font><b/><sz val="14"/><name val="Arial"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Arial"/></font><font><b/><sz val="11"/><name val="Arial"/></font></fonts>'
      '<fills count="5"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>${['FF0F766E', 'FFF1F5F9', 'FFCCFBF1'].map((c) => '<fill><patternFill patternType="solid"><fgColor rgb="$c"/><bgColor indexed="64"/></patternFill></fill>').join()}</fills>'
      '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>$line</borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="10"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '${xf(0, 1, 0, 0, '')}${xf(0, 2, 2, 0, 'horizontal="center"')}${xf(164, 0, 0, 1, 'horizontal="center"')}${xf(0, 0, 0, 1, 'wrapText="1"')}${xf(165, 0, 0, 1, '')}${xf(0, 3, 3, 0, '')}${xf(165, 3, 3, 0, '')}${xf(0, 3, 4, 0, '')}${xf(165, 3, 4, 0, 'horizontal="center"')}'
      '</cellXfs></styleSheet>';
  return _zip({
    '[Content_Types].xml': '$head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>',
    '_rels/.rels': '$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '$head<workbook xmlns="$ns" xmlns:r="$rel"><sheets><sheet name="${_xml(t('Transactions'))}" sheetId="1" r:id="rId1"/></sheets><calcPr calcId="191029" fullCalcOnLoad="1"/></workbook>',
    'xl/_rels/workbook.xml.rels': '$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="$rel/styles" Target="styles.xml"/></Relationships>',
    'xl/styles.xml': styles,
    'xl/worksheets/sheet1.xml': sheet,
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
