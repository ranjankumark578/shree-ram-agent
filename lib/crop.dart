import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Crop screen (no extra packages): pinch to zoom, drag to move, pick a frame shape.
/// Returns the path of the cropped PNG, the ORIGINAL path for "Use full photo", or null when cancelled.
Future<String?> cropPhoto(BuildContext context, String path) => Navigator.push<String>(
    context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => _CropScreen(path: path)));

class _CropScreen extends StatefulWidget {
  final String path;
  const _CropScreen({required this.path});
  @override
  State<_CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<_CropScreen> {
  ui.Image? _img;
  double _ratio = 3 / 4; // width / height of the frame
  final _tc = TransformationController();
  final _key = GlobalKey();
  bool _busy = false;
  String _sig = '';
  double _base = 1; // screen pixels per photo pixel when the photo just covers the frame

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final codec = await ui.instantiateImageCodec(await File(widget.path).readAsBytes());
      final fi = await codec.getNextFrame();
      if (!mounted) return;
      setState(() => _img = fi.image);
    } catch (_) {
      if (mounted) Navigator.pop(context, widget.path); // cannot read it: keep the photo as it is
    }
  }

  @override
  void dispose() {
    _tc.dispose();
    _img?.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final rb = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      // render at the photo's own resolution (capped) so the crop stays sharp
      final pr = (1 / (_base * _tc.value.getMaxScaleOnAxis())).clamp(1.0, 6.0).toDouble();
      final im = await rb.toImage(pixelRatio: pr);
      final bd = await im.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) throw Exception('encode');
      final f = File(p.join((await getTemporaryDirectory()).path, 'crop_${DateTime.now().millisecondsSinceEpoch}.png'));
      await f.writeAsBytes(bd.buffer.asUint8List());
      if (mounted) Navigator.pop(context, f.path);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not crop - try again')));
      }
    }
  }

  Widget _chip(String label, double r) => ChoiceChip(
        label: Text(label),
        selected: _ratio == r,
        onSelected: (_) => setState(() => _ratio = r),
      );

  @override
  Widget build(BuildContext context) {
    final img = _img;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('Crop photo'), backgroundColor: Colors.black, foregroundColor: Colors.white),
      body: img == null
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Expanded(
                child: LayoutBuilder(builder: (ctx, c) {
                  final maxW = c.maxWidth - 24, maxH = c.maxHeight - 24;
                  var fw = maxW, fh = fw / _ratio;
                  if (fh > maxH) {
                    fh = maxH;
                    fw = fh * _ratio;
                  }
                  final iw = img.width.toDouble(), ih = img.height.toDouble();
                  final base = fw / iw > fh / ih ? fw / iw : fh / ih; // photo just covers the frame
                  final cw = iw * base, ch = ih * base;
                  _base = base;
                  final sig = '${fw.round()}x${fh.round()}';
                  if (sig != _sig) {
                    _sig = sig;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _tc.value = Matrix4.translationValues(-(cw - fw) / 2, -(ch - fh) / 2, 0);
                    });
                  }
                  return Center(
                    child: Stack(children: [
                      RepaintBoundary(
                        key: _key,
                        child: SizedBox(
                          width: fw,
                          height: fh,
                          child: ClipRect(
                            child: InteractiveViewer(
                              transformationController: _tc,
                              constrained: false,
                              minScale: 1,
                              maxScale: 8,
                              boundaryMargin: EdgeInsets.zero,
                              child: SizedBox(
                                  width: cw,
                                  height: ch,
                                  child: RawImage(image: img, fit: BoxFit.fill, filterQuality: FilterQuality.high)),
                            ),
                          ),
                        ),
                      ),
                      Positioned.fill(
                          child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2))))),
                    ]),
                  );
                }),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Pinch to zoom, drag to move', style: TextStyle(color: Colors.white70, fontSize: 12)),
              ),
              Wrap(spacing: 8, children: [_chip('Portrait 3:4', 3 / 4), _chip('Square 1:1', 1), _chip('Landscape 4:3', 4 / 3)]),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                    TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
                    TextButton(onPressed: _busy ? null : () => Navigator.pop(context, widget.path), child: const Text('Use full photo')),
                    FilledButton.icon(onPressed: _busy ? null : _done, icon: const Icon(Icons.crop), label: const Text('Crop')),
                  ]),
                ),
              ),
            ]),
    );
  }
}
