import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'member.dart';

/// Printable member sheet: every filled detail + all saved photos, on A4 pages.
/// The PDF is made from HTML by the phone's own web engine, so all text is real, selectable vector text
/// (Nepali included, using the phone's fonts); photos are embedded as digital images.
/// If that is not possible on a device, pages drawn with Flutter are captured as images instead.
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
  late final List<String> _cits = [for (final k in ['citizenship', 'nomineeCitizenship']) if (_has(k)) k];
  // page 1 = details, then one page for both citizenships, then one page for the extra photo
  late final int _total = 1 + (_cits.isEmpty ? 0 : 1) + (_has('extra') ? 1 : 0);
  late final List<GlobalKey> _keys = List.generate(_total, (_) => GlobalKey());
  bool _busy = false;

  String get _name => [for (final k in ['firstName', 'middleName', 'lastName']) _m.f[k] ?? '']
      .where((x) => x.trim().isNotEmpty)
      .join(' ');

  static const _nomKeys = [
    'nominee', 'nomineeNp', 'nomineeCitNo', 'nomineeIssueDistrict', 'nomineeIssueDate', 'nomineeDobBs', 'relation'
  ];

  bool _has(String k) => _m.img[k] != null && File(_m.img[k]!).existsSync();

  /// The original-resolution photos of a document; older records only have the saved (smaller) one.
  List<String> _full(String k) {
    if (_has('${k}_full')) return ['${k}_full', if (_has('${k}_full2')) '${k}_full2'];
    final pre = k == 'citizenship' ? 'scan' : k == 'nomineeCitizenship' ? 'nscan' : null;
    if (pre != null && _has('${pre}_front')) return ['${pre}_front', if (_has('${pre}_back')) '${pre}_back'];
    return [k];
  }

  String _short(String l) => l.replaceAll(' (B.S. yyyy/MM/dd)', ' (B.S.)');

  /// Member details by tab; nominee fields and PAN are printed separately.
  List<_Row> _rows() {
    final out = <_Row>[];
    _tabs.forEach((t, title) {
      final r = <_Row>[];
      for (final f in Member.fields) {
        if (f.tab != t || f.type == T.header || f.key == 'panNo' || f.key == 'accountNo' || _nomKeys.contains(f.key)) continue;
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
          ? Image.file(File(path), fit: BoxFit.contain, cacheWidth: w == double.infinity ? 2000 : null)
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
    final acc = (_m.f['accountNo'] ?? '').trim();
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
                  const SizedBox(height: 4),
                  Text('Account No.: ${acc.isEmpty ? '______________________' : acc}',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Member Signature', style: TextStyle(fontSize: 11, color: Colors.black54)),
                const SizedBox(height: 3),
                _img('signature', w: 226, h: 113),
              ]),
              const SizedBox(width: 24),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Member Thumb Print', style: TextStyle(fontSize: 11, color: Colors.black54)),
                const SizedBox(height: 3),
                _img('thumb', w: 113, h: 113),
              ]),
            ]),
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

  Widget _docFrame(int n, String title, List<String> keys) => _frame(
        n,
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$title - $_name', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          for (final k in keys) ...[
            const SizedBox(height: 10),
            Expanded(
              child: _labelled(
                  k,
                  Expanded(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final path in _full(k)) Expanded(child: _img(path, w: double.infinity)),
                    ]),
                  )),
            ),
          ],
        ]),
      );

  List<Widget> _docPages() => [
        if (_cits.isNotEmpty) _docFrame(2, 'Citizenship', _cits),
        if (_has('extra')) _docFrame(_total, 'Extra Photo', ['extra']),
      ];

  // ---------- real vector-text PDF (HTML -> PDF by the phone's web engine) ----------
  String _esc(String t) => const HtmlEscape().convert(t);

  Future<String> _uri(String? path) async {
    if (path == null) return '';
    final f = File(path);
    if (!f.existsSync()) return '';
    var mime = path.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
    Uint8List? bytes;
    // Huge camera files make the PDF very slow. About 3000 px on the long side is still sharper
    // than a printer can show on A4; smaller photos keep their own size.
    if (await f.length() > 900 * 1024) {
      bytes = await FlutterImageCompress.compressWithFile(path,
          quality: 92, minWidth: 2200, minHeight: 2200, format: CompressFormat.jpeg);
      if (bytes != null) mime = 'image/jpeg';
    }
    return 'data:$mime;base64,${base64Encode(bytes ?? await f.readAsBytes())}';
  }

  String _pic(String cls, String uri) => uri.isEmpty ? '<div class="$cls"></div>' : '<img class="$cls" src="$uri">';

  String _cellHtml(_Row r) => '<div class="cell"><span class="l">${_esc(r.$2)}</span><span class="v">${_esc(r.$3)}</span></div>';

  String _letterheadHtml(String logo) => '''
<div class="lh">
  <img class="logo" src="$logo">
  <div class="c"><div class="np">${_esc(_coopNp)}</div><div class="en">${_esc(_coopEn)}</div><div class="ho">${_esc(_headOffice)}</div></div>
  <div class="rt">${_esc(_regNo)}<br>${_esc(_estd)}${_coopPan.isEmpty ? '' : '<br>पान नं. ${_esc(_coopPan)}'}</div>
</div>''';

  String _footerHtml(int n) =>
      '<div class="ft">${_esc(_coopEn)} &nbsp;|&nbsp; ${_esc(_name.isEmpty ? 'Member' : _name)} - page $n of $_total</div>';

  Future<String> _html() async {
    final logo = 'data:image/png;base64,${base64Encode((await rootBundle.load('assets/logo.png')).buffer.asUint8List())}';
    final photo = await _uri(_m.img['photo']);
    final nomPhoto = await _uri(_m.img['nominee']);
    final sig = await _uri(_m.img['signature']);
    final thumb = await _uri(_m.img['thumb']);
    final pan = (_m.f['panNo'] ?? '').trim();
    final acc = (_m.f['accountNo'] ?? '').trim();
    final cit = (_m.f['citizenshipNo'] ?? '').trim();
    final nameNp = (_m.f['nameNp'] ?? '').trim();

    final sections = StringBuffer();
    var open = false;
    for (final r in _memberRows) {
      if (r.$1 == 0) {
        if (open) sections.write('</div>');
        sections.write('<div class="bar">${_esc(r.$2)}</div><div class="grid">');
        open = true;
      } else {
        sections.write(_cellHtml(r));
      }
    }
    if (open) sections.write('</div>');

    final nominee = (_nomineeRows.isNotEmpty || nomPhoto.isNotEmpty)
        ? '''<div class="bar">Nominee Details</div>
<div class="nom"><div class="grid g1">${_nomineeRows.map(_cellHtml).join()}</div>
${nomPhoto.isEmpty ? '' : '<div class="pb">${_pic('ph', nomPhoto)}<div class="cap">Nominee</div></div>'}</div>'''
        : '';

    final page1 = '''
<div class="page">
${_letterheadHtml(logo)}
<div class="hd">
  <div>
    <div class="title">सदस्यता आवेदन फारम &nbsp;/&nbsp; Member Application</div>
    <div class="name">${_esc(_name)}</div>
    ${nameNp.isEmpty ? '' : '<div class="nnp">${_esc(nameNp)}</div>'}
    ${cit.isEmpty ? '' : '<div class="line">Citizenship No. ${_esc(cit)}</div>'}
    <div class="line">PAN No.: ${pan.isEmpty ? '________________' : _esc(pan)}</div>
    <div class="acc">Account No.: ${acc.isEmpty ? '______________________' : _esc(acc)}</div>
  </div>
  <div class="pb">${_pic('ph', photo)}<div class="cap">Member</div></div>
</div>
$sections
<div class="sgrow">
  <div><div class="cap">Member Signature</div>${_pic('sig', sig)}</div>
  <div><div class="cap">Member Thumb Print</div>${_pic('thb', thumb)}</div>
</div>
$nominee
<div class="office">
  <div class="ot">कार्यालय प्रयोजनको लागि &nbsp;/&nbsp; For office use</div>
  <div class="orow"><div class="of">नाम / Name:<i></i></div><div class="of">बजार कोड / Market code:<i></i></div></div>
  <div class="orow"><div class="of">दस्तखत / Signature:<i></i></div><div class="of">प्रमाणित गर्ने / Verified by:<i></i></div></div>
</div>
${_footerHtml(1)}
</div>''';

    Future<String> docPage(int n, String title, List<String> keys) async {
      final blocks = StringBuffer();
      for (final k in keys) {
        final pics = StringBuffer();
        for (final path in _full(k)) {
          pics.write(_pic('di', await _uri(_m.img[path])));
        }
        blocks.write('<div class="dc"><div class="cap">${_esc(Member.imageLabels[k] ?? k)}</div><div class="pics">$pics</div></div>');
      }
      return '''
<div class="page">
${_letterheadHtml(logo)}
<div class="title">$title - ${_esc(_name)}</div>
<div class="docs">$blocks</div>
${_footerHtml(n)}
</div>''';
    }

    var docs = '';
    if (_cits.isNotEmpty) docs += await docPage(2, 'Citizenship', _cits);
    if (_has('extra')) docs += await docPage(_total, 'Extra Photo', ['extra']);

    return '''<!DOCTYPE html><html><head><meta charset="utf-8">
<style>
@page { size: A4; margin: 0 }
* { box-sizing: border-box }
html, body { margin: 0; padding: 0 }
body { font-family: 'Noto Sans Devanagari','Noto Sans',Roboto,Arial,sans-serif; color: #000; font-size: 10pt }
.page { width: 210mm; height: 296mm; padding: 11mm 12mm 14mm; position: relative; overflow: hidden; page-break-after: always }
.page:last-child { page-break-after: auto }
.lh { display: flex; align-items: center; gap: 10px; border-bottom: 2px solid #000; padding-bottom: 6px; margin-bottom: 8px }
.logo { width: 19mm; height: 17mm; object-fit: contain }
.lh .c { flex: 1; text-align: center }
.np { font-size: 17pt; font-weight: 700; line-height: 1.25 }
.en { font-size: 8.5pt }
.ho { font-size: 9.5pt }
.rt { font-size: 8pt; text-align: right; line-height: 1.35 }
.hd { display: flex; justify-content: space-between; gap: 10px }
.title { font-weight: 700; font-size: 11pt; margin-bottom: 5px }
.name { font-size: 18pt; font-weight: 700; line-height: 1.2 }
.nnp { font-size: 13pt }
.line { font-size: 10pt; margin-top: 3px }
.acc { font-size: 12pt; font-weight: 700; margin-top: 4px }
.pb { text-align: center; flex: none }
.ph { width: 27mm; height: 34mm; border: 1px solid #888; object-fit: contain; display: block }
.cap { font-size: 8pt; color: #555 }
.bar { background: #ddd; font-weight: 700; font-size: 9.5pt; padding: 2px 5px; margin: 7px 0 3px }
.grid { display: grid; grid-template-columns: 1fr 1fr; column-gap: 8px }
.g1 { flex: 1; min-width: 0 }
.cell { display: flex; padding: 1.5px 3px; font-size: 9.5pt }
.cell .l { width: 30mm; flex: none; color: #555; font-size: 8.5pt }
.cell .v { flex: 1; min-width: 0 }
.nom { display: flex; gap: 8px; align-items: flex-start }
.sgrow { display: flex; gap: 8mm; margin-top: 10px }
.thb { width: 30mm; height: 30mm; border: 1px solid #888; object-fit: contain; display: block }
.sig { width: 60mm; height: 30mm; border: 1px solid #888; object-fit: contain; display: block }
div.sig { }
.office { border: 1.2px solid #000; padding: 5px 9px 3px; margin-top: 16px }
.ot { text-align: center; font-weight: 700; font-size: 10pt }
.orow { display: flex; gap: 16px }
.of { flex: 1; display: flex; align-items: flex-end; font-size: 9pt; padding: 10px 0 2px; white-space: nowrap }
.of i { flex: 1; border-bottom: 1px solid #555; margin-left: 5px; height: 1px }
.docs { height: 225mm; display: flex; flex-direction: column; gap: 3mm }
.dc { flex: 1; min-height: 0; display: flex; flex-direction: column }
.pics { flex: 1; min-height: 0; display: flex; gap: 3mm }
.di { flex: 1; min-width: 0; width: 0; height: 100%; object-fit: contain }
.ft { position: absolute; left: 12mm; right: 12mm; bottom: 7mm; border-top: 1px solid #888; padding-top: 3px; text-align: center; font-size: 7.5pt; color: #666 }
</style></head><body>
$page1
$docs
</body></html>''';
  }

  Future<Uint8List> _pdfHtml() async {
    final pdf = await Printing.convertHtml(
      format: PdfPageFormat(PdfPageFormat.a4.width, PdfPageFormat.a4.height), // no extra margins: the page CSS sets them
      html: await _html(),
    ).timeout(const Duration(seconds: 40));
    if (pdf.length < 2000) throw Exception('empty PDF');
    return pdf;
  }

  Future<Uint8List>? _cache;

  /// Built once per screen: started when it opens, then reused by both buttons.
  Future<Uint8List> _pdf() => _cache ??= _build().onError((Object e, StackTrace s) {
        _cache = null; // allow another try
        Error.throwWithStackTrace(e, s);
      });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pdf().then((_) {}, onError: (_) {});
    });
  }

  Future<Uint8List> _build() async {
    try {
      return await _pdfHtml();
    } catch (_) {
      return _pdfRaster(); // fallback: pages drawn by Flutter and captured as images
    }
  }

  Future<Uint8List> _pdfRaster() async {
    await precacheImage(const AssetImage('assets/logo.png'), context);
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final doc = pw.Document();
    for (final k in _keys) {
      final b = k.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final im = await b.toImage(pixelRatio: 3);
      final png = (await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      im.dispose(); // free the big bitmap before the next page
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill),
      ));
    }
    return doc.save();
  }

  String get _file => 'Member_${_name.replaceAll(RegExp(r'[\s/\\:*?"<>|]+'), '_')}.pdf';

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
    final pages = [_detailsPage(), ..._docPages()];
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
