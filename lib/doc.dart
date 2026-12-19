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
  late final List<List<_Row>> _detailPages = _paginate(_rows());
  late final List<List<String>> _photoPages = _photos();
  late final int _total = _detailPages.length + _photoPages.length;
  late final List<GlobalKey> _keys = List.generate(_total, (_) => GlobalKey());
  bool _busy = false;

  String get _name => [for (final k in ['firstName', 'middleName', 'lastName']) _m.f[k] ?? '']
      .where((x) => x.trim().isNotEmpty)
      .join(' ');

  List<_Row> _rows() {
    final out = <_Row>[];
    _tabs.forEach((t, title) {
      final r = <_Row>[];
      for (final f in Member.fields) {
        if (f.tab != t || f.type == T.header) continue;
        var v = (_m.f[f.key] ?? '').trim();
        if (f.type == T.check) v = v == 'true' ? 'Yes' : '';
        if (v.isNotEmpty) r.add((1, f.label, v));
      }
      if (r.isNotEmpty) {
        out.add((0, title, ''));
        out.addAll(r);
      }
    });
    return out;
  }

  List<List<_Row>> _paginate(List<_Row> rows) {
    final pages = <List<_Row>>[[]];
    var used = 0.0, cap = 17.0; // first page has the letterhead + title block
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final cost = r.$1 == 0 ? 2.0 : (r.$3.length > 55 ? 2.0 : 1.0);
      final need = r.$1 == 0 ? cost + 2 : cost; // keep a title with its first rows
      if (used + need > cap) {
        pages.add([]);
        used = 0;
        cap = 31; // later pages: letterhead only
      }
      pages.last.add(r);
      used += cost;
    }
    return pages;
  }

  /// Photo pages: [member photo, signature, nominee photo] + member citizenship, then nominee citizenship.
  List<List<String>> _photos() {
    bool has(String k) => _m.img[k] != null && File(_m.img[k]!).existsSync();
    final pages = <List<String>>[];
    final first = [for (final k in ['photo', 'signature', 'nominee', 'citizenship']) if (has(k)) k];
    if (first.isNotEmpty) pages.add(first);
    if (has('nomineeCitizenship')) pages.add(['nomineeCitizenship']);
    return pages;
  }

  // Cooperative details printed at the top of every page (edit here if they ever change).
  static const _coopNp = 'श्रीराम बचत तथा ऋण सहकारी संस्था लिमिटेड';
  static const _coopEn = 'Shree Ram Saving & Credit Co-operative Ltd.';
  static const _headOffice = 'प्रधान कार्यालय : महागढीमाई न.पा. २, बरियारपुर (बारा)';
  static const _regNo = 'दर्ता नं. ६७/०६५/०६६';
  static const _estd = 'स्था. २०६४';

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
          const Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_regNo, style: TextStyle(fontSize: 11)),
            Text(_estd, style: TextStyle(fontSize: 11)),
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

  Widget _detailPage(int i) {
    final first = i == 0;
    return _frame(
      i + 1,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (first)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('सदस्यता आवेदन फारम  /  Member Application',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  Text(_name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  if ((_m.f['nameNp'] ?? '').isNotEmpty) Text(_m.f['nameNp']!, style: const TextStyle(fontSize: 18)),
                  if ((_m.f['citizenshipNo'] ?? '').isNotEmpty)
                    Text('Citizenship No. ${_m.f['citizenshipNo']}', style: const TextStyle(fontSize: 13)),
                ]),
              ),
              if (_m.img['photo'] != null) _img('photo', w: 100, h: 125),
            ]),
          ),
        for (final r in _detailPages[i])
          if (r.$1 == 0)
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              width: double.infinity,
              color: Colors.black12,
              child: Text(r.$2, style: const TextStyle(fontWeight: FontWeight.bold)),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2.5, horizontal: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 250, child: Text(r.$2, style: const TextStyle(color: Colors.black54, fontSize: 13))),
                Expanded(child: Text(r.$3, style: const TextStyle(fontSize: 14))),
              ]),
            ),
      ]),
    );
  }

  Widget _photoPage(int j) {
    final keys = _photoPages[j];
    final n = _detailPages.length + j + 1;
    final small = [for (final k in keys) if (k == 'photo' || k == 'signature' || k == 'nominee') k];
    final big = [for (final k in keys) if (k == 'citizenship' || k == 'nomineeCitizenship') k];
    Widget labelled(String k, Widget w) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(Member.imageLabels[k] ?? k, style: const TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 4),
          w,
        ]);
    return _frame(
      n,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Photos & Documents - $_name', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        if (small.isNotEmpty)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final k in small) ...[labelled(k, _img(k, w: 220, h: k == 'signature' ? 120 : 260)), const SizedBox(width: 16)],
          ]),
        for (final k in big) ...[
          const SizedBox(height: 16),
          Expanded(child: labelled(k, Expanded(child: _img(k, w: double.infinity)))),
        ],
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
    final pages = [
      for (var i = 0; i < _detailPages.length; i++) _detailPage(i),
      for (var j = 0; j < _photoPages.length; j++) _photoPage(j),
    ];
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
