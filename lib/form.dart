import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:signature/signature.dart';

import 'compress.dart';
import 'member.dart';
import 'scan.dart';

class MemberFormScreen extends StatefulWidget {
  final Member? member;
  const MemberFormScreen({super.key, this.member});

  @override
  State<MemberFormScreen> createState() => _MemberFormScreenState();
}

class _MemberFormScreenState extends State<MemberFormScreen> with SingleTickerProviderStateMixin {
  late final Member _m = widget.member ?? Member();
  late final TabController _tabs = TabController(length: 6, vsync: this);
  late final Map<String, TextEditingController> _c = {
    for (final k in Member.textKeys) k: TextEditingController(text: _m.f[k] ?? ''),
  };
  final _picker = ImagePicker();
  bool _busy = false;
  final _auto = <String>{}, _unsure = <String>{}; // filled by scan / doubtful
  List<String> _scanText = [];

  @override
  void dispose() {
    _tabs.dispose();
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Widget _pad(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 12), child: w);

  Widget _field(F f) {
    switch (f.type) {
      case T.header:
        return Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 12),
          child: Text(f.label, style: Theme.of(context).textTheme.titleMedium),
        );
      case T.check:
        return SwitchListTile(
          title: Text(f.label),
          value: _c[f.key]!.text == 'true',
          onChanged: (v) => setState(() => _c[f.key]!.text = v ? 'true' : 'false'),
        );
      case T.date:
        return _date(f);
      case T.select:
        return f.opts.isEmpty ? _tf(f) : _dd(f);
      default:
        return _tf(f);
    }
  }

  Widget _tf(F f) => _pad(TextField(
        controller: _c[f.key],
        keyboardType: f.type == T.number
            ? TextInputType.number
            : f.type == T.phone
                ? TextInputType.phone
                : TextInputType.text,
        decoration: InputDecoration(
          labelText: f.label,
          helperText: f.type == T.select ? 'Portal dropdown: type the option text (blank = portal default)' : null,
          border: const OutlineInputBorder(),
          filled: _auto.contains(f.key),
          fillColor: _unsure.contains(f.key) ? Colors.orange.shade100 : Colors.yellow.shade100,
        ),
        onChanged: (_) {
          if (_auto.remove(f.key) | _unsure.remove(f.key)) setState(() {});
        },
      ));

  Widget _dd(F f) => _pad(DropdownButtonFormField<String>(
        key: ValueKey('${f.key}${_c[f.key]!.text}'),
        value: f.opts.contains(_c[f.key]!.text) ? _c[f.key]!.text : null,
        items: [for (final o in f.opts) DropdownMenuItem(value: o, child: Text(o))],
        onChanged: (v) => _c[f.key]!.text = v ?? '',
        decoration: InputDecoration(labelText: f.label, border: const OutlineInputBorder()),
      ));

  Widget _date(F f) => _pad(TextField(
        controller: _c[f.key],
        readOnly: true,
        decoration: InputDecoration(
            labelText: f.label,
            hintText: 'YYYY-MM-DD',
            border: const OutlineInputBorder(),
            suffixIcon: const Icon(Icons.calendar_today)),
        onTap: () async {
          final d = await showDatePicker(
            context: context,
            initialDate: DateTime.tryParse(_c[f.key]!.text) ?? DateTime(1990),
            firstDate: DateTime(1900),
            lastDate: DateTime(2100),
          );
          if (d != null) _c[f.key]!.text = d.toIso8601String().substring(0, 10);
        },
      ));

  List<Widget> _tabFields(String tab) => [
        for (final f in Member.fields)
          if (f.tab == tab) _field(f)
      ];

  Widget _page(List<Widget> children) => ListView(padding: const EdgeInsets.all(16), children: children);

  void _copyPermanent() {
    for (final k in Member.textKeys) {
      if (k.startsWith('perm')) _c['temp${k.substring(4)}']?.text = _c[k]!.text;
    }
    _snack('Copied permanent address to temporary');
  }

  /// Camera shots are also saved to the gallery (album "Shree Ram Agent"); gallery picks already live there.
  Future<void> _keep(String path, ImageSource s) async {
    if (s != ImageSource.camera) return;
    try {
      await Gal.putImage(path, album: 'Shree Ram Agent');
    } catch (_) {}
  }

  Future<void> _pick(String k, ImageSource s) async {
    final x = await _picker.pickImage(source: s);
    if (x == null) return;
    _keep(x.path, s);
    await _process(k, x.path);
  }

  Future<void> _process(String k, String src) async {
    setState(() => _busy = true);
    final r = await ImageCompressorService.compress(src, k);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r != null) _m.img[k] = r.path;
    });
    if (r == null) _snack('Could not compress image');
  }

  Future<void> _draw() async {
    final ctl = SignatureController(
        penStrokeWidth: 3, penColor: Colors.black, exportBackgroundColor: Colors.white);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Sign here'),
        content: Container(
          width: 300,
          height: 200,
          decoration: BoxDecoration(border: Border.all()),
          child: Signature(controller: ctl, backgroundColor: Colors.white),
        ),
        actions: [
          TextButton(onPressed: ctl.clear, child: const Text('Clear')),
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Use')),
        ],
      ),
    );
    if (ok == true && ctl.isNotEmpty) {
      final bytes = await ctl.toPngBytes();
      if (bytes != null) {
        final f = File(p.join((await getTemporaryDirectory()).path, 'sig.png'));
        await f.writeAsBytes(bytes);
        await _process('signature', f.path);
      }
    }
    ctl.dispose();
  }

  // ---------- offline citizenship scan ----------
  Future<ImageSource?> _src(String title) => showDialog<ImageSource>(
        context: context,
        builder: (_) => SimpleDialog(title: Text(title), children: [
          SimpleDialogOption(
              onPressed: () => Navigator.pop(context, ImageSource.camera), child: const Text('Camera')),
          SimpleDialogOption(
              onPressed: () => Navigator.pop(context, ImageSource.gallery), child: const Text('Gallery')),
        ]),
      );

  /// Card fields -> nominee fields (English name joined from first/middle/last).
  static const _nomMap = {
    'nameNp': 'nomineeNp',
    'citizenshipNo': 'nomineeCitNo',
    'issueDistrict': 'nomineeIssueDistrict',
    'issueDate': 'nomineeIssueDate',
    'dobBs': 'nomineeDobBs',
  };

  Future<void> _scan({bool nominee = false}) async {
    final who = nominee ? 'Nominee citizenship' : 'Citizenship';
    final fs = await _src('$who FRONT');
    if (fs == null) return;
    final front = await _picker.pickImage(source: fs);
    if (front == null || !mounted) return;
    _keep(front.path, fs);
    final bs = await _src('$who BACK (close to skip)');
    final back = bs == null ? null : await _picker.pickImage(source: bs);
    if (back != null && bs != null) _keep(back.path, bs);
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final r = await CitizenScanner.read([front.path, if (back != null) back.path]);
      await _process(nominee ? 'nomineeCitizenship' : 'citizenship', front.path); // front also becomes the portal photo
      _scanText = r.lines;
      var n = 0;
      var fields = r.fields, unsure = r.unsure;
      if (nominee) {
        fields = {
          for (final e in r.fields.entries)
            if (_nomMap[e.key] != null) _nomMap[e.key]!: e.value,
          'nominee': [for (final k in ['firstName', 'middleName', 'lastName']) r.fields[k] ?? '']
              .where((x) => x.isNotEmpty)
              .join(' '),
        };
        unsure = {for (final k in r.unsure) if (_nomMap[k] != null) _nomMap[k]!};
      }
      fields.forEach((k, v) {
        if (v.isEmpty) return;
        final c = _c[k];
        if (c == null) return;
        // overwrite blanks, defaults and earlier scan values; never typed-in values
        if (c.text.isEmpty || _auto.contains(k) || c.text == Member.defaults[k]) {
          c.text = v;
          _auto.add(k);
          unsure.contains(k) ? _unsure.add(k) : _unsure.remove(k);
          n++;
        }
      });
      setState(() {});
      _snack(n == 0
          ? 'Nothing could be read - retake the photo'
          : '$n fields filled. Yellow = check against the card, orange = doubtful.');
    } catch (e) {
      _snack('Scan failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showText() => showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Scanned text'),
          content: SingleChildScrollView(child: SelectableText(_scanText.join('\n'))),
          actions: [
            TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _scanText.join('\n')));
                  Navigator.pop(context);
                  _snack('Copied');
                },
                child: const Text('Copy all')),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          ],
        ),
      );

  Widget _slot(String k) {
    final path = _m.img[k];
    final file = path == null ? null : File(path);
    final exists = file != null && file.existsSync();
    final kb = exists ? (file.lengthSync() / 1024).round() : 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          SizedBox(
            width: 84,
            height: 84,
            child: exists
                ? Image.file(file, fit: BoxFit.cover, key: ValueKey(path))
                : const Icon(Icons.image_outlined, size: 40),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(Member.imageLabels[k]!, style: const TextStyle(fontWeight: FontWeight.bold)),
              if (exists)
                Text('$kb KB ${kb >= 50 && kb <= 150 ? '✓' : '✗'}',
                    style: TextStyle(color: kb >= 50 && kb <= 150 ? Colors.green : Colors.red)),
              Wrap(spacing: 4, children: [
                TextButton.icon(
                    onPressed: () => _pick(k, ImageSource.camera),
                    icon: const Icon(Icons.photo_camera),
                    label: const Text('Camera')),
                TextButton.icon(
                    onPressed: () => _pick(k, ImageSource.gallery),
                    icon: const Icon(Icons.photo_library),
                    label: const Text('Gallery')),
                if (k == 'signature')
                  TextButton.icon(
                      onPressed: _draw, icon: const Icon(Icons.draw), label: const Text('Draw')),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  Future<void> _save() async {
    if (_c['firstName']!.text.trim().isEmpty || _c['lastName']!.text.trim().isEmpty) {
      _tabs.animateTo(0);
      _snack('First Name and Last Name are required');
      return;
    }
    for (final k in Member.textKeys) {
      _m.f[k] = _c[k]!.text.trim();
    }
    _m.status = Member.pending; // any edit needs (re)sync
    await DatabaseHelper.instance.save(_m);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.member == null ? 'New Member' : 'Edit Member'),
        actions: [TextButton(onPressed: _busy ? null : _save, child: const Text('Save'))],
        bottom: TabBar(controller: _tabs, isScrollable: true, tabs: const [
          Tab(text: 'Basic'),
          Tab(text: 'Address'),
          Tab(text: 'Other'),
          Tab(text: 'Photos'),
          Tab(text: 'Group'),
          Tab(text: 'Company'),
        ]),
      ),
      body: Stack(children: [
        TabBarView(controller: _tabs, children: [
          _page([
            FilledButton.icon(
                onPressed: _busy ? null : _scan,
                icon: const Icon(Icons.document_scanner),
                label: const Text('Scan citizenship (offline)')),
            if (_scanText.isNotEmpty)
              TextButton.icon(
                  onPressed: _showText,
                  icon: const Icon(Icons.notes),
                  label: const Text('View / copy all scanned text')),
            const SizedBox(height: 12),
            ..._tabFields('basic'),
          ]),
          _page([
            OutlinedButton.icon(
                onPressed: _copyPermanent,
                icon: const Icon(Icons.copy),
                label: const Text('Copy permanent → temporary')),
            ..._tabFields('address'),
          ]),
          _page([
            FilledButton.tonalIcon(
                onPressed: _busy ? null : () => _scan(nominee: true),
                icon: const Icon(Icons.document_scanner),
                label: const Text('Scan NOMINEE citizenship (offline)')),
            const SizedBox(height: 12),
            ..._tabFields('other'),
          ]),
          _page([for (final k in Member.imageKeys) _slot(k)]),
          _page(_tabFields('group')),
          _page(_tabFields('company')),
        ]),
        if (_busy) const Center(child: CircularProgressIndicator()),
      ]),
    );
  }
}
