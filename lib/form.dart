import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'compress.dart';
import 'crop.dart';
import 'sigpad.dart';
import 'backup.dart';
import 'member.dart';
import 'scan.dart';
import 'smart.dart';
import 'stitch.dart';
import 'translit.dart';
import 'zoom.dart';

class MemberFormScreen extends StatefulWidget {
  final Member? member;
  const MemberFormScreen({super.key, this.member});

  @override
  State<MemberFormScreen> createState() => _MemberFormScreenState();
}

class _MemberFormScreenState extends State<MemberFormScreen> with TickerProviderStateMixin {
  late final Member _m = widget.member ?? Member();
  late final TabController _tabs = TabController(length: 6, vsync: this);
  late final AnimationController _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 650))
    ..repeat(reverse: true);

  /// Must be filled before Save (key -> name shown in the message). Their stars blink until filled.
  static const _required = {
    'firstName': 'Member First Name',
    'lastName': 'Member Last Name',
    'nameNp': 'सदस्यको नाम',
    'grandfather': 'Grand Father Name',
    'grandfatherNp': 'बाजेको नाम',
    'dobBs': 'Date of Birth',
    'citizenshipNo': 'Citizenship No.',
    'issueDate': 'Citizenship Issue Date',
    'mobile1': 'Mobile No.',
    'introducedBy': 'Introduced By',
  };
  /// Photos that must be attached before Save.
  static const _requiredImg = {'photo': 'Member Photo', 'citizenship': 'Member Citizenship'};
  bool _showErr = false;

  /// Grandfather fields that currently hold an automatic transliteration.
  final _paired = <String>{};

  /// Typing in one grandfather field fills the other, unless that one was typed by hand.
  void _pairGrandfather(String key, String text) {
    if (key != 'grandfather' && key != 'grandfatherNp') return;
    _paired.remove(key);
    final other = key == 'grandfather' ? 'grandfatherNp' : 'grandfather';
    if (_c[other]!.text.trim().isNotEmpty && !_paired.contains(other)) return;
    _c[other]!.text = key == 'grandfather' ? toNepali(text) : toEnglish(text);
    _paired.add(other);
  }

  // every field with a नेपाली label turns English letters into नेपाली while you type

  bool _hasImg(String k) => _m.img[k] != null && File(_m.img[k]!).existsSync();

  String? _err(F f) => _showErr && _required.containsKey(f.key) && _c[f.key]!.text.trim().isEmpty ? 'Required' : null;

  /// Label with a red star that blinks while the field is empty and stops once it is filled.
  Widget? _reqLabel(F f) {
    if (!_required.containsKey(f.key)) return null;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(f.label.replaceAll(RegExp(r'\s*\*$'), '')),
      AnimatedBuilder(
        animation: Listenable.merge([_blink, _c[f.key]!]),
        builder: (_, __) {
          final empty = _c[f.key]!.text.trim().isEmpty;
          return Opacity(
            opacity: empty ? 0.15 + 0.85 * _blink.value : 1,
            child: Text(' *', style: TextStyle(color: empty ? Colors.red : Colors.green.shade700, fontWeight: FontWeight.bold, fontSize: 18)),
          );
        },
      ),
    ]);
  }
  late final Map<String, TextEditingController> _c = {
    for (final k in Member.textKeys) k: TextEditingController(text: _m.f[k] ?? ''),
  };
  final _picker = ImagePicker();
  bool _busy = false;
  final _auto = <String>{}, _unsure = <String>{}; // filled by scan / doubtful
  List<String> _scanText = [];
  String _busyMsg = '';

  // ---- keep the last entry: new members are auto-saved as a draft and restored next time ----
  Timer? _timer;
  bool _ready = false;

  Future<File> _draftFile() async => File(p.join((await getApplicationDocumentsDirectory()).path, 'draft.json'));

  @override
  void initState() {
    super.initState();
    _scanText = (_m.f['_scanText'] ?? '').isEmpty ? [] : _m.f['_scanText']!.split('\n');
    _auto.addAll((_m.f['_auto'] ?? '').split(',').where((x) => x.isNotEmpty));
    _unsure.addAll((_m.f['_unsure'] ?? '').split(',').where((x) => x.isNotEmpty));
    if (widget.member == null) {
      _restoreDraft();
    } else {
      _ready = true;
    }
    for (final c in _c.values) {
      c.addListener(_dirty);
    }
  }

  Future<void> _restoreDraft() async {
    try {
      final f = await _draftFile();
      if (f.existsSync()) {
        final d = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        final fm = Map<String, String>.from(d['f'] as Map);
        final im = Map<String, String>.from(d['img'] as Map);
        if (mounted) {
          setState(() {
            for (final k in Member.textKeys) {
              if (fm[k] != null) _c[k]!.text = fm[k]!;
            }
            _m.img.addAll({for (final e in im.entries) if (File(e.value).existsSync()) e.key: e.value});
            _scanText = (fm['_scanText'] ?? '').isEmpty ? [] : fm['_scanText']!.split('\n');
            _auto.addAll((fm['_auto'] ?? '').split(',').where((x) => x.isNotEmpty));
            _unsure.addAll((fm['_unsure'] ?? '').split(',').where((x) => x.isNotEmpty));
          });
          if (fm.values.any((v) => v.isNotEmpty) || im.isNotEmpty) _snack('Restored your last unsaved entry');
        }
      }
    } catch (_) {}
    _ready = true;
  }

  void _dirty() {
    if (!_ready || widget.member != null) return;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 800), _writeDraft);
  }

  Future<void> _writeDraft() async {
    try {
      await (await _draftFile()).writeAsString(jsonEncode({
        'f': {
          for (final k in Member.textKeys) k: _c[k]!.text,
          '_scanText': _scanText.join('\n'),
          '_auto': _auto.join(','),
          '_unsure': _unsure.join(','),
        },
        'img': _m.img,
      }));
    } catch (_) {}
  }

  /// Fill this new form from a single-member backup. Nothing is saved until Save is pressed.
  Future<void> _upload() async {
    setState(() => _busy = true);
    try {
      final m = await Backup.readOne();
      if (m == null || !mounted) return;
      setState(() {
        for (final k in Member.textKeys) {
          _c[k]!.text = m.f[k] ?? '';
        }
        _m.img
          ..clear()
          ..addAll(m.img);
        _scanText = (m.f['_scanText'] ?? '').isEmpty ? [] : m.f['_scanText']!.split('\n');
        _auto
          ..clear()
          ..addAll((m.f['_auto'] ?? '').split(',').where((x) => x.isNotEmpty));
        _unsure
          ..clear()
          ..addAll((m.f['_unsure'] ?? '').split(',').where((x) => x.isNotEmpty));
      });
      await _writeDraft();
      if (mounted) _snack('Loaded. Check the details, then press Save');
    } catch (e) {
      if (mounted) _snack('Upload failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Clear all?'),
        content: const Text('Empties every field, photo and scanned text on this form.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Clear all')),
        ],
      ),
    );
    if (ok != true) return;
    if (widget.member == null) {
      for (final path in _m.img.values) {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      }
      final d = await _draftFile();
      if (d.existsSync()) d.deleteSync();
    }
    setState(() {
      for (final k in Member.textKeys) {
        _c[k]!.text = Member.defaults[k] ?? '';
      }
      _m.img.clear();
      _scanText = [];
      _auto.clear();
      _unsure.clear();
      _paired.clear();
    });
    _tabs.animateTo(0);
    _snack('Cleared');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tabs.dispose();
    _blink.dispose();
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
        style: f.key == 'accountNo' ? const TextStyle(fontWeight: FontWeight.bold, fontSize: 18) : null,
        decoration: InputDecoration(
          label: _reqLabel(f),
          labelText: _required.containsKey(f.key) ? null : f.label,
          errorText: _err(f),
          helperText: f.key == 'accountNo'
              ? 'Optional - add by hand after the account is opened (not sent to the portal)'
              : f.type == T.select
                  ? 'Portal dropdown: type the option text (blank = portal default)'
                  : null,
          border: const OutlineInputBorder(),
          filled: _auto.contains(f.key),
          fillColor: _unsure.contains(f.key) ? Colors.orange.shade100 : Colors.yellow.shade100,
        ),
        onChanged: (v) {
          _pairGrandfather(f.key, v);
          final changed = _auto.remove(f.key) | _unsure.remove(f.key);
          if (changed || (_showErr && _required.containsKey(f.key))) setState(() {});
        },
      ));

  Widget _dd(F f) => _pad(DropdownButtonFormField<String>(
        key: ValueKey('${f.key}${_c[f.key]!.text}'),
        value: f.opts.contains(_c[f.key]!.text) ? _c[f.key]!.text : null,
        items: [for (final o in f.opts) DropdownMenuItem(value: o, child: Text(o))],
        onChanged: (v) {
          _c[f.key]!.text = v ?? '';
          if (_showErr) setState(() {});
        },
        decoration: InputDecoration(
            label: _reqLabel(f),
            labelText: _required.containsKey(f.key) ? null : f.label,
            errorText: _err(f),
            border: const OutlineInputBorder()),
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
    var src = x.path;
    if (_cropKeys.contains(k)) {
      // member + nominee photos only: crop before saving ("Use full photo" keeps it uncropped, Cancel discards)
      if (!mounted) return;
      final c = await cropPhoto(context, src);
      if (c == null) return;
      src = c;
    }
    if (k == 'citizenship' || k == 'nomineeCitizenship') _clearLastCard(k == 'nomineeCitizenship');
    await _process(k, src);
  }

  static const _cropKeys = {'photo', 'nominee'};

  /// Crop the photo that is already saved in the slot.
  Future<void> _cropExisting(String k) async {
    final path = _m.img[k];
    if (path == null || !File(path).existsSync()) return;
    // crop the original when it is a single photo, so the print keeps its resolution
    final full = _m.img['${k}_full'];
    final from = full != null && _m.img['${k}_full2'] == null && File(full).existsSync() ? full : path;
    final c = await cropPhoto(context, from);
    if (c == null || c == from || !mounted) return;
    await _process(k, c);
  }

  static const _fullKeys = {'citizenship', 'nomineeCitizenship', 'extra'};

  /// Keeps untouched copies (original resolution) for printing; the compressed one is only for the portal.
  Future<void> _keepFull(String k, List<String> sources) async {
    final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'media'))..createSync(recursive: true);
    final copies = <String>[];
    for (var i = 0; i < sources.length; i++) {
      final ext = p.extension(sources[i]);
      final out = p.join(dir.path, '${k}_full${i}_${DateTime.now().microsecondsSinceEpoch}${ext.isEmpty ? '.jpg' : ext}');
      copies.add((await File(sources[i]).copy(out)).path);
    }
    _dropFull(k);
    for (var i = 0; i < copies.length; i++) {
      _m.img[i == 0 ? '${k}_full' : '${k}_full2'] = copies[i];
    }
  }

  void _dropFull(String k) {
    for (final key in ['${k}_full', '${k}_full2']) {
      final path = _m.img.remove(key);
      // a saved member still points at its files until Save
      if (path != null && widget.member == null && File(path).existsSync()) File(path).deleteSync();
    }
  }

  Future<void> _process(String k, String src, [List<String>? originals]) async {
    setState(() => _busy = true);
    final r = await ImageCompressorService.compress(src, k);
    if (r != null && _fullKeys.contains(k)) {
      try {
        await _keepFull(k, originals ?? [src]);
      } catch (_) {
        _dropFull(k); // never leave an older photo to be printed
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r != null) _m.img[k] = r.path;
    });
    if (r == null) _snack('Could not compress image');
    _dirty();
  }

  /// Signature: draw with the finger, and/or add a signature photo (camera/gallery) and draw or trace on it.
  /// The drawing area is as wide as the screen allows (phone or tablet).
  Future<void> _draw() async {
    // Full-screen landscape sign pad (sigpad.dart): same ink and layout as the PDF editor's sign pad.
    final bytes = await showSignaturePad(context, pickPhoto: () async {
      final s = await _src('Signature photo');
      if (s == null) return null;
      final x = await _picker.pickImage(source: s);
      return x?.path;
    });
    if (bytes != null) {
      final f = File(p.join((await getTemporaryDirectory()).path, 'sig.png'));
      await f.writeAsBytes(bytes);
      await _process('signature', f.path);
    }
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

  /// Everything that belongs to one person's citizenship card.
  static const _memberCardKeys = [
    'firstName', 'middleName', 'lastName', 'nameNp', 'gender', 'dobBs', 'dobAd', //
    'citizenshipNo', 'issueDistrict', 'issueDate', //
    'father', 'fatherNp', 'grandfather', 'grandfatherNp', 'mother', 'motherNp', 'spouse', 'spouseNp', //
    'permMuni', 'permMuniNp', 'permTole', 'permToleNp', 'permWard', 'permWardNp', 'permDistrict', 'permState'
  ];
  static const _nomineeCardKeys = [
    'nominee', 'nomineeNp', 'nomineeCitNo', 'nomineeIssueDistrict', 'nomineeIssueDate', 'nomineeDobBs', 'relation'
  ];

  /// Before a NEW citizenship is attached: drop the last card's details and photos (typed or scanned).
  /// Does nothing when there was no earlier card, so details typed before the first photo stay.
  void _clearLastCard(bool nominee) {
    final keys = nominee ? _nomineeCardKeys : _memberCardKeys;
    final pre = nominee ? 'nscan' : 'scan';
    final imgKeys = [nominee ? 'nomineeCitizenship' : 'citizenship', '${pre}_front', '${pre}_back'];
    imgKeys.addAll(['${imgKeys.first}_full', '${imgKeys.first}_full2']);
    if (!imgKeys.any(_m.img.containsKey) && !keys.any(_auto.contains)) return;
    setState(() {
      // a temporary address copied from the old permanent one goes too
      if (!nominee) {
        for (final k in keys.where((k) => k.startsWith('perm'))) {
          final t = _c['temp${k.substring(4)}'];
          if (t != null && t.text == _c[k]!.text) t.text = Member.defaults['temp${k.substring(4)}'] ?? '';
        }
      }
      for (final k in keys) {
        _c[k]?.text = Member.defaults[k] ?? '';
        _auto.remove(k);
        _unsure.remove(k);
      }
      for (final k in imgKeys) {
        final path = _m.img.remove(k);
        // a saved member still points at its files until Save, so only a new entry deletes them
        if (path != null && widget.member == null && File(path).existsSync()) File(path).deleteSync();
      }
      _scanText = [];
    });
    _dirty();
  }

  /// Writes values into the form. Without [force], only blanks / defaults / earlier scan values are replaced.
  int _apply(Map<String, String> fields, Set<String> unsure, {bool force = false}) {
    var n = 0;
    fields.forEach((k, v) {
      final c = _c[k];
      if (c == null || v.isEmpty) return;
      if (force || c.text.isEmpty || _auto.contains(k) || c.text == Member.defaults[k]) {
        c.text = v;
        _auto.add(k);
        unsure.contains(k) ? _unsure.add(k) : _unsure.remove(k);
        n++;
      }
    });
    setState(() {});
    return n;
  }

  /// Keeps a high-resolution copy of a scanned side so it can be zoomed / re-read later.
  Future<void> _keepOrig(String key, String? src) async {
    final old = _m.img.remove(key);
    if (old != null && File(old).existsSync()) File(old).deleteSync();
    if (src == null) return;
    final b = await FlutterImageCompress.compressWithFile(src, quality: 90, minWidth: 2400, minHeight: 2400);
    if (b == null) return;
    final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'media'))..createSync(recursive: true);
    final f = File(p.join(dir.path, '${key}_${DateTime.now().millisecondsSinceEpoch}.jpg'));
    await f.writeAsBytes(b);
    _m.img[key] = f.path;
  }

  /// [reread] = read the already saved card photos again (no new photos are taken, nothing is re-saved).
  Future<void> _scan({bool nominee = false, bool reread = false}) async {
    final who = nominee ? 'Nominee citizenship' : 'Citizenship';
    final pre = nominee ? 'nscan' : 'scan';
    final List<String> paths;
    if (reread) {
      paths = [
        for (final side in ['front', 'back'])
          if (_m.img['${pre}_$side'] != null && File(_m.img['${pre}_$side']!).existsSync()) _m.img['${pre}_$side']!
      ];
      if (paths.isEmpty) return _snack('Scan the $who first');
    } else {
      final fs = await _src('$who FRONT');
      if (fs == null) return;
      final front = await _picker.pickImage(source: fs);
      if (front == null || !mounted) return;
      _keep(front.path, fs);
      final bs = await _src('$who BACK (close to skip)');
      final back = bs == null ? null : await _picker.pickImage(source: bs);
      if (back != null && bs != null) _keep(back.path, bs);
      paths = [front.path, if (back != null) back.path];
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      // front + back are saved (and later synced) as ONE photo; originals are kept for zoom / re-read
      if (!reread) {
        _clearLastCard(nominee);
        await _process(nominee ? 'nomineeCitizenship' : 'citizenship',
            paths.length > 1 ? await stitchVertical(paths) : paths.first, paths);
        await _keepOrig('${pre}_front', paths.first);
        await _keepOrig('${pre}_back', paths.length > 1 ? paths.last : null);
        if (mounted) setState(() => _busy = true);
      }
      final cfg = await SmartScan.effective();
      String? fallback;
      ScanResult? smart;
      if ((cfg['key'] ?? '').isNotEmpty) {
        if (mounted) setState(() => _busyMsg = 'Reading card...');
        try {
          smart = await SmartScan.read(paths, cfg);
        } catch (e) {
          fallback = '$e'.replaceFirst('Exception: ', '');
        }
      }
      final r = smart ??
          await CitizenScanner.read(paths,
              need: nominee
                  ? const ['nameNp', 'firstName', 'lastName', 'citizenshipNo', 'issueDistrict', 'issueDate', 'dobBs']
                  : const [
                      'nameNp', 'firstName', 'lastName', 'fatherNp', 'motherNp', 'permDistrict', 'permState',
                      'permMuniNp', 'permWard', 'citizenshipNo', 'issueDistrict', 'issueDate', 'dobBs', 'dobAd', 'gender'
                    ],
              status: (t) {
                if (mounted) setState(() => _busyMsg = t);
              });
      _scanText = r.lines;
      var fields = r.fields, unsure = r.unsure;
      if (nominee) {
        fields = {
          for (final e in r.fields.entries)
            if (_nomMap[e.key] != null) _nomMap[e.key]!: e.value,
          'nominee': [for (final k in ['firstName', 'middleName', 'lastName']) r.fields[k] ?? '']
              .where((x) => x.isNotEmpty)
              .join(' '),
        };
        unsure = {
          for (final k in r.unsure)
            if (_nomMap[k] != null) _nomMap[k]!,
          if (r.unsure.any((k) => const ['firstName', 'middleName', 'lastName'].contains(k))) 'nominee',
        };
      }
      // a re-scan that finds no middle name must also clear an earlier scan-filled one
      if (!nominee && !fields.containsKey('middleName') && _auto.contains('middleName')) {
        _c['middleName']?.clear();
        _auto.remove('middleName');
        _unsure.remove('middleName');
      }
      final n = _apply(fields, unsure);
      _snack(n == 0
          ? 'Nothing could be read - use "Check / zoom" or retake the photo'
          : '$n fields filled. Yellow = check, orange = doubtful.'
              '${fallback == null ? '' : '\nSmart scan unavailable ($fallback) - used the offline reader'}'
              '${r.notes.isEmpty ? '' : '\n${r.notes.join('\n')}'}');
    } catch (e) {
      _snack('Scan failed: $e');
    } finally {
      if (mounted) setState(() {
        _busy = false;
        _busyMsg = '';
      });
      _dirty();
    }
  }

  /// Zoom into the saved card photos, re-read poor lines and fill / correct fields.
  Future<void> _zoom({bool nominee = false}) async {
    final pre = nominee ? 'nscan' : 'scan';
    final names = <String>[], imgs = <String>[];
    for (final s in ['front', 'back']) {
      final path = _m.img['${pre}_$s'];
      if (path != null && File(path).existsSync()) {
        imgs.add(path);
        names.add(s == 'front' ? 'Front' : 'Back');
      }
    }
    if (imgs.isEmpty) return _snack('Scan the citizenship first');
    final targets = nominee
        ? const [
            ZoomTarget('nomineeDobBs', 'Date of birth (B.S.)', 'date'),
            ZoomTarget('nomineeIssueDate', 'Issue date (B.S.)', 'date'),
            ZoomTarget('nomineeCitNo', 'Citizenship No.', 'cit'),
            ZoomTarget('nomineeNp', 'हकवालाको नाम (Nepali name)', 'np'),
            ZoomTarget('nominee', 'Nominee Name (English)', 'en'),
          ]
        : const [
            ZoomTarget('dobBs', 'Date of birth (B.S.)', 'date'),
            ZoomTarget('issueDate', 'Issue date (B.S.)', 'date'),
            ZoomTarget('citizenshipNo', 'Citizenship No.', 'cit'),
            ZoomTarget('gender', 'Gender (लिङ्ग / Sex)', 'gender'),
            ZoomTarget('nameNp', 'सदस्यको नाम (Nepali name)', 'np'),
            ZoomTarget('_en', 'Name (English)', 'en'),
            ZoomTarget('fatherNp', 'बुवाको नाम', 'np'),
            ZoomTarget('motherNp', 'आमाको नाम', 'np'),
            ZoomTarget('spouseNp', 'Spouse (नेपाली)', 'np'),
            ZoomTarget('permMuniNp', 'गा.पा./न.पा.', 'np'),
            ZoomTarget('permWard', 'Ward No.', 'num'),
          ];
    final got = await Navigator.push<Map<String, String>>(context,
        MaterialPageRoute(builder: (_) => ZoomReadScreen(images: imgs, names: names, targets: targets)));
    if (got == null || got.isEmpty) return;
    final en = got.remove('_en');
    if (en != null) {
      final t = en.split(' ');
      got['firstName'] = t.first;
      if (t.length > 1) got['lastName'] = t.last;
      if (t.length > 2) got['middleName'] = t.sublist(1, t.length - 1).join(' ');
    }
    if (got.containsKey('permWard')) got['permWardNp'] = got['permWard']!.replaceAllMapped(RegExp('[0-9]'), (m) => '०१२३४५६७८९'[int.parse(m[0]!)]);
    _snack('${_apply(got, {}, force: true)} fields updated from the photo');
  }

  /// Photos tab: pick front + back and save them as one image.
  Future<void> _pair(String k) async {
    final fs = await _src('FRONT');
    if (fs == null) return;
    final front = await _picker.pickImage(source: fs);
    if (front == null || !mounted) return;
    _keep(front.path, fs);
    final bs = await _src('BACK (close to use front only)');
    final back = bs == null ? null : await _picker.pickImage(source: bs);
    if (back != null && bs != null) _keep(back.path, bs);
    final src = back == null ? front.path : await stitchVertical([front.path, back.path]);
    if (!mounted) return;
    _clearLastCard(k == 'nomineeCitizenship');
    await _process(k, src, [front.path, if (back != null) back.path]);
  }

  Future<void> _smartSettings() async {
    final cfg = await SmartScan.settings();
    if (!mounted) return;
    final locked = cfg['locked'] == 'true';
    final key = TextEditingController(), model = TextEditingController(text: cfg['model']);
    final res = ValueNotifier<String>('');
    final tested = ValueNotifier<bool>(false);
    key.addListener(() => tested.value = false);
    // 0 = cancel, 1 = save, 2 = save and lock forever
    final ok = await showDialog<int>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Smart scan'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Reads the card more accurately. Needs internet and your own key. The card photos are sent online while a key is set.',
                style: TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            if (locked)
              const Row(children: [
                Icon(Icons.lock, color: Colors.green),
                SizedBox(width: 8),
                Expanded(child: Text('Key saved and locked. It is hidden and cannot be viewed, changed or removed.', style: TextStyle(fontSize: 13))),
              ])
            else ...[
              TextField(controller: key, decoration: const InputDecoration(labelText: 'Key', helperText: 'Paste the whole key, press Test, then Save & lock')),
              const SizedBox(height: 4),
              const Text('After Save & lock the key is hidden forever and cannot be changed or removed.', style: TextStyle(fontSize: 12, color: Colors.red)),
            ],
            ValueListenableBuilder<String>(
                valueListenable: res,
                builder: (_, v, __) =>
                    v.isEmpty ? const SizedBox() : Padding(padding: const EdgeInsets.only(top: 10), child: SelectableText(v, style: const TextStyle(fontSize: 12)))),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () async {
                res.value = 'Testing...';
                final k = locked || key.text.trim().isEmpty ? (await SmartScan.effective())['key']! : key.text;
                final r = await SmartScan.test({'key': k, 'model': model.text});
                res.value = r;
                tested.value = !locked && key.text.trim().isNotEmpty && r.startsWith('Works');
              },
              child: const Text('Test')),
          TextButton(onPressed: () => Navigator.pop(context, 0), child: const Text('Cancel')),
          if (locked)
            FilledButton(onPressed: () => Navigator.pop(context, 1), child: const Text('Save'))
          else ...[
            TextButton(onPressed: () => Navigator.pop(context, 1), child: const Text('Save')),
            ValueListenableBuilder<bool>(
                valueListenable: tested,
                builder: (_, t, __) => FilledButton.icon(
                    onPressed: t ? () => Navigator.pop(context, 2) : null, icon: const Icon(Icons.lock), label: const Text('Save & lock'))),
          ],
        ],
      ),
    );
    if (ok == 2) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Lock the key forever?'),
          content: const Text('The key will be hidden and can never be viewed, changed or removed in this app. Only uninstalling or clearing the app data erases it.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Lock forever')),
          ],
        ),
      );
      if (sure == true) {
        await SmartScan.save(key.text, model.text, lock: true);
        _snack('Key saved and locked');
      }
    } else if (ok == 1) {
      await SmartScan.save(key.text, model.text);
      _snack(locked ? 'Saved' : key.text.trim().isEmpty ? 'Smart scan off - offline reader only' : 'Smart scan on');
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
    // photo + citizenship are always needed; of signature / thumb print at least one is needed
    final either = k == 'signature' || k == 'thumb';
    final req = _requiredImg.containsKey(k) || either;
    final met = either ? (_hasImg('signature') || _hasImg('thumb')) : exists;
    final bad = req && !met && _showErr;
    return Card(
      shape: bad ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Colors.red, width: 2)) : null,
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
              Row(mainAxisSize: MainAxisSize.min, children: [
                Text(Member.imageLabels[k]!, style: const TextStyle(fontWeight: FontWeight.bold)),
                if (req)
                  AnimatedBuilder(
                    animation: _blink,
                    builder: (_, __) => Opacity(
                      opacity: met ? 1 : 0.15 + 0.85 * _blink.value,
                      child: Text(' *',
                          style: TextStyle(color: met ? Colors.green.shade700 : Colors.red, fontWeight: FontWeight.bold, fontSize: 18)),
                    ),
                  ),
              ]),
              if (either) Text('Signature or thumb print - one is required', style: TextStyle(color: bad ? Colors.red : Colors.black54, fontSize: 11)),
              if (bad && !either) const Text('Required', style: TextStyle(color: Colors.red, fontSize: 12)),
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
                if (k == 'citizenship' || k == 'nomineeCitizenship')
                  TextButton.icon(
                      onPressed: () => _pair(k),
                      icon: const Icon(Icons.flip),
                      label: const Text('Front + Back')),
                if (exists && _cropKeys.contains(k))
                  TextButton.icon(
                      onPressed: () => _cropExisting(k), icon: const Icon(Icons.crop), label: const Text('Crop')),
                if (k == 'signature')
                  TextButton.icon(
                      onPressed: _draw, icon: const Icon(Icons.draw), label: const Text('Draw')),
                if (exists)
                  TextButton.icon(
                      onPressed: () => _removeImg(k),
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      label: const Text('Remove', style: TextStyle(color: Colors.red))),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  Future<void> _removeImg(String k) async {
    final ok = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: Text('Remove ${Member.imageLabels[k]}?'),
            content: const Text('The photo will be taken off this member. You can add another one afterwards.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
            ],
          ),
        ) ??
        false;
    if (!ok || !mounted) return;
    _dropFull(k);
    setState(() => _m.img.remove(k));
  }

  Future<void> _save() async {
    final missing = [for (final e in _required.entries) if (_c[e.key]!.text.trim().isEmpty) e.key];
    final missingImg = [for (final k in _requiredImg.keys) if (!_hasImg(k)) k];
    final needSign = !_hasImg('signature') && !_hasImg('thumb');
    if (missing.isNotEmpty || missingImg.isNotEmpty || needSign) {
      setState(() => _showErr = true);
      // first tab with something missing: Basic, then Other (Introduced By), then Photos
      _tabs.animateTo(missing.any((k) => k != 'introducedBy') ? 0 : missing.isNotEmpty ? 2 : 3);
      _snack('Required: ${[for (final k in missing) _required[k], for (final k in missingImg) _requiredImg[k], if (needSign) 'Signature or Thumb Print'].join(', ')}');
      return;
    }
    for (final k in Member.textKeys) {
      _m.f[k] = _c[k]!.text.trim();
    }
    _m.f['_scanText'] = _scanText.join('\n');
    _m.f['_auto'] = _auto.join(',');
    _m.f['_unsure'] = _unsure.join(',');
    _m.status = Member.pending; // any edit needs (re)sync
    await DatabaseHelper.instance.save(_m);
    _timer?.cancel();
    if (widget.member == null) {
      final d = await _draftFile();
      if (d.existsSync()) d.deleteSync();
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.member == null ? 'New Member' : 'Edit Member'),
        actions: [
          if (widget.member == null)
            IconButton(tooltip: 'Upload member backup', onPressed: _busy ? null : _upload, icon: const Icon(Icons.upload_file)),
          IconButton(tooltip: 'Clear all', onPressed: _busy ? null : _clearAll, icon: const Icon(Icons.delete_sweep)),
          TextButton(onPressed: _busy ? null : _save, child: const Text('Save')),
        ],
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
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                    onPressed: _busy ? null : _scan,
                    icon: const Icon(Icons.document_scanner),
                    label: const Text('Scan citizenship')),
              ),
              IconButton(tooltip: 'Smart scan settings', onPressed: _smartSettings, icon: const Icon(Icons.key)),
            ]),
            if (_scanText.isNotEmpty)
              TextButton.icon(
                  onPressed: _showText,
                  icon: const Icon(Icons.notes),
                  label: const Text('View / copy all scanned text')),
            if (_m.img['scan_front'] != null)
              OutlinedButton.icon(
                  onPressed: _busy ? null : () => _scan(reread: true),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Re-read citizenship')),
            if (_m.img['scan_front'] != null)
              OutlinedButton.icon(
                  onPressed: _busy ? null : _zoom,
                  icon: const Icon(Icons.zoom_in),
                  label: const Text('Check / zoom & fix from photo')),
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
            if (_m.img['nscan_front'] != null)
              OutlinedButton.icon(
                  onPressed: _busy ? null : () => _scan(nominee: true, reread: true),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Re-read nominee citizenship')),
            if (_m.img['nscan_front'] != null)
              OutlinedButton.icon(
                  onPressed: _busy ? null : () => _zoom(nominee: true),
                  icon: const Icon(Icons.zoom_in),
                  label: const Text('Check / zoom & fix nominee')),
            const SizedBox(height: 12),
            ..._tabFields('other'),
          ]),
          _page([for (final k in Member.imageKeys) _slot(k)]),
          _page(_tabFields('group')),
          _page(_tabFields('company')),
        ]),
        if (_busy)
          Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(),
              if (_busyMsg.isNotEmpty)
                Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(8),
                    color: Colors.white70,
                    child: Text(_busyMsg)),
            ]),
          ),
      ]),
    );
  }
}
