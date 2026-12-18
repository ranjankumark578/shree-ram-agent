import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'scan.dart';

/// kind: date | cit | np | en | num
class ZoomTarget {
  final String key, label, kind;
  const ZoomTarget(this.key, this.label, this.kind);
}

String _en(String s) => s.replaceAllMapped(RegExp('[०-९]'), (m) => '${'०१२३४५६७८९'.indexOf(m[0]!)}');

/// Turns OCR text of a zoomed area into a value for the chosen kind (null = could not parse).
String? parseZoom(String kind, String dev, String lat) {
  final all = _en('$dev\n$lat').replaceAll(RegExp('[–—]'), '-');
  switch (kind) {
    case 'date':
      final nums = RegExp(r'\d+').allMatches(all).map((m) => m[0]!).toList();
      final yi = nums.indexWhere((x) => x.length == 4);
      if (yi < 0 || yi + 2 >= nums.length) return null;
      final m = int.tryParse(nums[yi + 1]) ?? 0, d = int.tryParse(nums[yi + 2]) ?? 0;
      if (m < 1 || m > 12 || d < 1 || d > 32) return null;
      return '${nums[yi]}/${m.toString().padLeft(2, '0')}/${d.toString().padLeft(2, '0')}';
    case 'cit':
      return RegExp(r'\d{1,3}(?:\s*-\s*\d{1,6}){2,3}').firstMatch(all)?[0]?.replaceAll(RegExp(r'\s'), '');
    case 'num':
      return RegExp(r'\d+').firstMatch(all)?[0];
    case 'np':
      final parts = <String>[];
      for (final l in dev.split('\n')) {
        final t = l.split(RegExp('[:ः]')).last.replaceAll(RegExp(r'[^\u0900-\u097F ]|[०-९]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
        if (t.isNotEmpty) parts.add(t);
      }
      return parts.isEmpty ? null : parts.join(' ');
    case 'en':
      final parts = <String>[];
      for (final l in lat.split('\n')) {
        final t = l.split(':').last.replaceAll(RegExp('[^A-Za-z ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
        if (t.length > 1) parts.add(t.split(' ').map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase()).join(' '));
      }
      return parts.isEmpty ? null : parts.join(' ');
  }
  return null;
}

/// Pinch-zoom the saved card photo, pick which field it is, tap Read: the visible area is re-read at high
/// resolution (optionally contrast-boosted) and the value goes into the form. Pops a {fieldKey: value} map.
class ZoomReadScreen extends StatefulWidget {
  final List<String> images;
  final List<String> names;
  final List<ZoomTarget> targets;
  const ZoomReadScreen({super.key, required this.images, required this.names, required this.targets});

  @override
  State<ZoomReadScreen> createState() => _ZoomReadScreenState();
}

class _ZoomReadScreenState extends State<ZoomReadScreen> {
  final _key = GlobalKey();
  final _got = <String, String>{};
  int _side = 0;
  late ZoomTarget _target = widget.targets.first;
  bool _boost = true, _busy = false;

  static const _contrast = ColorFilter.matrix(<double>[
    1.8, 0, 0, 0, -102, //
    0, 1.8, 0, 0, -102,
    0, 0, 1.8, 0, -102,
    0, 0, 0, 1, 0,
  ]);

  Future<void> _read() async {
    setState(() => _busy = true);
    try {
      final b = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final im = await b.toImage(pixelRatio: 3);
      final data = await im.toByteData(format: ui.ImageByteFormat.png);
      final f = File(p.join((await getTemporaryDirectory()).path, 'zoom.png'));
      await f.writeAsBytes(data!.buffer.asUint8List());
      final (dev, lat) = await CitizenScanner.readCrop(f.path);
      if (!mounted) return;
      final parsed = parseZoom(_target.kind, dev, lat);
      final ctl = TextEditingController(text: parsed ?? '');
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(_target.label),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: ctl, decoration: InputDecoration(
                  labelText: parsed == null ? 'Could not read - type it' : 'Read value (edit if wrong)')),
              const SizedBox(height: 12),
              Text('Raw text:\n${dev.trim()}\n${lat.trim()}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Discard')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Use')),
          ],
        ),
      );
      if (ok == true && ctl.text.trim().isNotEmpty) {
        setState(() => _got[_target.key] = ctl.text.trim());
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Read failed: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Zoom & read  (${_got.length} added)'), actions: [
        TextButton(onPressed: () => Navigator.pop(context, _got), child: const Text('Done')),
      ]),
      body: Column(children: [
        if (widget.images.length > 1)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(spacing: 8, children: [
              for (var i = 0; i < widget.images.length; i++)
                ChoiceChip(
                    label: Text(widget.names[i]), selected: _side == i, onSelected: (_) => setState(() => _side = i)),
            ]),
          ),
        Expanded(
          child: Stack(children: [
            RepaintBoundary(
              key: _key,
              child: ClipRect(
                child: InteractiveViewer(
                  maxScale: 10,
                  minScale: 1,
                  child: ColorFiltered(
                    colorFilter: _boost ? _contrast : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                    child: Image.file(File(widget.images[_side]),
                        key: ValueKey(widget.images[_side]), fit: BoxFit.contain, width: double.infinity, height: double.infinity),
                  ),
                ),
              ),
            ),
            if (_busy) const Center(child: CircularProgressIndicator()),
          ]),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(
                  child: DropdownButton<ZoomTarget>(
                    isExpanded: true,
                    value: _target,
                    items: [for (final t in widget.targets) DropdownMenuItem(value: t, child: Text(t.label))],
                    onChanged: (t) => setState(() => _target = t!),
                  ),
                ),
                FilterChip(label: const Text('Enhance'), selected: _boost, onSelected: (v) => setState(() => _boost = v)),
              ]),
              const Text('Pinch to zoom so only that line fills the screen, then tap Read.',
                  style: TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                    onPressed: _busy ? null : _read, icon: const Icon(Icons.search), label: const Text('Read visible area')),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
