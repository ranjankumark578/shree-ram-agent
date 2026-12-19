import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'member.dart';

/// Printable member sheet: every filled detail + all saved photos, on A4 pages.
/// Pages are drawn with Flutter (so Nepali text needs no font file), captured as images and put into a PDF.
class MemberDocScreen extends StatefulWidget {
  final Member member;
  const MemberDocScreen({super.key, required this.member});

  @override
  State<MemberDocScreen> createState() => _MemberDocScreenState();
}

typedef _Row = (int, String, String); // kind: 0 section title, 1 detail

class _MemberDocScreenState extends State<MemberDocScreen> {
  static const _w = 794.0, _h = 1123.0; // A4 at 96 dpi
  static const _tabs = {
    'basic': 'Basic Info',
    'address': 'Address Info',
    'other': 'Other Info',
    'group': 'Group & Unit',
    'company': 'Company Details',
  };
  late final Member _m = widget.member;
  late final List<_Row> _memberRows = _rows();
  late final List<_Row> _nomineeRows = _nomRows();
  late final bool _hasDocs = _has('citizenship') || _has('nomineeCitizenship') || _has('extra');
  late final int _total = _hasDocs ? 2 : 1; // page 1 = every detail + photos + signature, page 2 = documents
  late final List<GlobalKey> _keys = List.generate(_total, (_) => GlobalKey());
  bool _busy = false;

  String get _name => [for (final k in ['firstName', 'middleName', 'lastName']) _m.f[k] ?? '']
      .where((x) => x.trim().isNotEmpty)
      .join(' ');

  static const _nomKeys = [
    'nominee', 'nomineeNp', 'nomineeCitNo', 'nomineeIssueDistrict', 'nomineeIssueDate', 'nomineeDobBs', 'relation'
  ];

  bool _has(String k) => _m.img[k] != null && File(_m.img[k]!).existsSync();

  String _short(String l) => l.replaceAll(' (B.S. yyyy/MM/dd)', ' (B.S.)');

  /// Member details by tab; nominee fields and PAN are printed separately.
  List<_Row> _rows() {
    final out = <_Row>[];
    _tabs.forEach((t, title) {
      final r = <_Row>[];
      for (final f in Member.fields) {
        if (f.tab != t || f.type == T.header || f.key == 'panNo' || _nomKeys.contains(f.key)) continue;
        var v = (_m.f[f.key] ?? '').trim();
        if (f.type == T.check) v = v == 'true' ? 'Yes' : '';
        if (v.isNotEmpty) r.add((1, _short(f.label), v));
      }
      if (r.isNotEmpty) {
        out.add((0, title, ''));
        out.addAll(r);
      }
    });
    return out;
  }

  List<_Row> _nomRows() {
    final r = <_Row>[];
    for (final k in _nomKeys) {
      final f = Member.fields.firstWhere((x) => x.key == k);
      final v = (_m.f[k] ?? '').trim();
      if (v.isNotEmpty) r.add((1, _short(f.label), v));
    }
    return r;
  }

  // Cooperative details printed at the top of every page (edit here if they ever change).
  static const _coopNp = 'श्रीराम बचत तथा ऋण सहकारी संस्था लिमिटेड';
  static const _coopEn = 'Shree Ram Saving & Credit Co-operative Ltd.';
  static const _headOffice = 'प्रधान कार्यालय : महागढीमाई न.पा. २, बरियारपुर (बारा)';
  static const _regNo = 'दर्ता नं. ६७/०६५/०६६';
  static const _estd = 'स्था. २०६४';
  // Cooperative PAN number: type it between the quotes (it prints in the letterhead once filled in).
  static const _coopPan = '३०४८४२९६८';

  Widget _letterhead() => Column(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Image.asset('assets/logo.png', width: 70, height: 62, fit: BoxFit.contain),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(children: [
              Text(_coopNp, textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              Text(_coopEn, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black87)),
              SizedBox(height: 2),
              Text(_headOffice, textAlign: TextAlign.center, style: TextStyle(fontSize: 13)),
            ]),
          ),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Text(_regNo, style: TextStyle(fontSize: 11)),
            const Text(_estd, style: TextStyle(fontSize: 11)),
            if (_coopPan.isNotEmpty) Text('पान नं. $_coopPan', style: const TextStyle(fontSize: 11)),
          ]),
        ]),
        const SizedBox(height: 4),
        const Divider(color: Colors.black, thickness: 2, height: 10),
        const SizedBox(height: 8),
      ]);

  Widget _frame(int n, Widget child) => Material(
        color: Colors.white,
        child: Container(
          width: _w,
          height: _h,
          padding: const EdgeInsets.fromLTRB(44, 36, 44, 24),
          child: DefaultTextStyle(
            style: const TextStyle(color: Colors.black, fontSize: 14),
            child: Column(children: [
              _letterhead(),
              Expanded(child: ClipRect(child: child)),
              const Divider(color: Colors.black38),
              Text('$_coopEn  |  ${_name.isEmpty ? 'Member' : _name}  -  page $n of $_total',
                  style: const TextStyle(fontSize: 11, color: Colors.black54)),
            ]),
          ),
        ),
      );

  Widget _img(String k, {double? w, double? h}) {
    final path = _m.img[k];
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(border: Border.all(color: Colors.black26)),
      child: path != null && File(path).existsSync()
          ? Image.file(File(path), fit: BoxFit.contain)
          : const SizedBox(),
    );
  }

  Widget _bar(String t) => Container(
        margin: const EdgeInsets.only(top: 8, bottom: 3),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        width: double.infinity,
        color: Colors.black12,
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
      );

  Widget _cell(_Row r) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 112, child: Text(r.$2, style: const TextStyle(color: Colors.black54, fontSize: 11))),
          Expanded(child: Text(r.$3, style: const TextStyle(fontSize: 12.5))),
        ]),
      );

  /// Two details per line, so the whole record fits on one page.
  Widget _grid(List<_Row> rows) => Column(children: [
        for (var i = 0; i < rows.length; i += 2)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _cell(rows[i])),
            const SizedBox(width: 10),
            Expanded(child: i + 1 < rows.length ? _cell(rows[i + 1]) : const SizedBox()),
          ]),
      ]);

  List<Widget> _sections() {
    final w = <Widget>[];
    var buf = <_Row>[];
    void flush() {
      if (buf.isNotEmpty) w.add(_grid(buf));
      buf = [];
    }

    for (final r in _memberRows) {
      if (r.$1 == 0) {
        flush();
        w.add(_bar(r.$2));
      } else {
        buf.add(r);
      }
    }
    flush();
    return w;
  }

  /// "For office use" box (mirrors the printed account-opening form), left blank to be filled by hand.
  Widget _officeUse() {
    Widget line(String l) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(l, style: const TextStyle(fontSize: 11.5)),
            const SizedBox(width: 6),
            Expanded(child: Container(height: 1, color: Colors.black54)),
          ]),
        );
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(border: Border.all(color: Colors.black87, width: 1.2)),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Center(
            child: Text('कार्यालय प्रयोजनको लागि  /  For office use',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold))),
        const SizedBox(height: 2),
        Row(children: [
          Expanded(child: line('नाम / Name:')),
          const SizedBox(width: 18),
          Expanded(child: line('बजार कोड / Market code:')),
        ]),
        Row(children: [
          Expanded(child: line('दस्तखत / Signature:')),
          const SizedBox(width: 18),
          Expanded(child: line('प्रमाणित गर्ने / Verified by:')),
        ]),
      ]),
    );
  }

  /// Page 1: member + nominee details, both photos and the signature. Shrinks to fit if a record is very long.
  Widget _detailsPage() {
    final pan = (_m.f['panNo'] ?? '').trim();
    final cit = (_m.f['citizenshipNo'] ?? '').trim();
    return _frame(
      1,
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: _w - 88,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('सदस्यता आवेदन फारम  /  Member Application',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text(_name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  if ((_m.f['nameNp'] ?? '').isNotEmpty) Text(_m.f['nameNp']!, style: const TextStyle(fontSize: 18)),
                  const SizedBox(height: 6),
                  if (cit.isNotEmpty) Text('Citizenship No. $cit', style: const TextStyle(fontSize: 13)),
                  Text('PAN No.: ${pan.isEmpty ? '________________' : pan}', style: const TextStyle(fontSize: 13)),
                ]),
              ),
              Column(children: [
                _img('photo', w: 100, h: 125),
                const Text('Member', style: TextStyle(fontSize: 10, color: Colors.black54)),
              ]),
            ]),
            const SizedBox(height: 4),
            ..._sections(),
            // member signature sits right under the member details, above the nominee
            const SizedBox(height: 12),
            const Text('Member Signature', style: TextStyle(fontSize: 11, color: Colors.black54)),
            const SizedBox(height: 3),
            _img('signature', w: 220, h: 70),
            if (_nomineeRows.isNotEmpty || _has('nominee')) ...[
              _bar('Nominee Details'),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: _grid(_nomineeRows)),
                if (_has('nominee')) ...[
                  const SizedBox(width: 12),
                  Column(children: [
                    _img('nominee', w: 100, h: 125),
                    const Text('Nominee', style: TextStyle(fontSize: 10, color: Colors.black54)),
                  ]),
                ],
              ]),
            ],
            const SizedBox(height: 16),
            _officeUse(),
          ]),
        ),
      ),
    );
  }

  Widget _labelled(String k, Widget w) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(Member.imageLabels[k] ?? k, style: const TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 4),
        w,
      ]);

  /// Page 2: member + nominee citizenship side by side, extra photo underneath.
  Widget _docsPage() {
    final cit = [for (final k in ['citizenship', 'nomineeCitizenship']) if (_has(k)) k];
    final extra = _has('extra');
    return _frame(
      _total,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Documents - $_name', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        if (cit.isNotEmpty)
          Expanded(
            flex: extra ? 3 : 1,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < cit.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(child: _labelled(cit[i], Expanded(child: _img(cit[i], w: double.infinity)))),
              ],
            ]),
          ),
        if (cit.isNotEmpty && extra) const SizedBox(height: 12),
        if (extra) Expanded(flex: 2, child: _labelled('extra', Expanded(child: _img('extra', w: double.infinity)))),
      ]),
    );
  }

  Future<Uint8List> _pdf() async {
    await precacheImage(const AssetImage('assets/logo.png'), context);
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final doc = pw.Document();
    for (final k in _keys) {
      final b = k.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final im = await b.toImage(pixelRatio: 2);
      final png = (await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill),
      ));
    }
    return doc.save();
  }

  String get _file => 'Member_${_name.replaceAll(RegExp(r'\s+'), '_')}.pdf';

  Future<void> _run(Future<void> Function(Uint8List) action) async {
    setState(() => _busy = true);
    try {
      await action(await _pdf());
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_detailsPage(), if (_hasDocs) _docsPage()];
    return Scaffold(
      appBar: AppBar(title: Text(_name.isEmpty ? 'Member sheet' : _name)),
      body: Column(children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(children: [
              for (var i = 0; i < pages.length; i++)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Card(
                    elevation: 3,
                    margin: EdgeInsets.zero,
                    child: FittedBox(fit: BoxFit.fitWidth, child: RepaintBoundary(key: _keys[i], child: pages[i])),
                  ),
                ),
            ]),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: _busy
                ? const LinearProgressIndicator()
                : Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _run((b) => Printing.layoutPdf(name: _file, onLayout: (_) async => b)),
                        icon: const Icon(Icons.print),
                        label: const Text('Print / Save PDF'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => _run((b) => Printing.sharePdf(bytes: b, filename: _file)),
                        icon: const Icon(Icons.download),
                        label: const Text('Download / Share'),
                      ),
                    ),
                  ]),
          ),
        ),
      ]),
    );
  }
}
