import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;

import 'ink.dart';

/// Full-screen landscape sign pad (same layout and ink as the PDF editor's sign pad).
/// Returns the signature as a PNG, or null when closed. [pickPhoto] lets the person trace on a photo.
Future<Uint8List?> showSignaturePad(BuildContext context, {required Future<String?> Function() pickPhoto}) =>
    Navigator.push<Uint8List>(
        context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => _SigPad(pickPhoto: pickPhoto)));

class _SigPad extends StatefulWidget {
  final Future<String?> Function() pickPhoto;
  const _SigPad({required this.pickPhoto});
  @override
  State<_SigPad> createState() => _SigPadState();
}

class _SigPadState extends State<_SigPad> {
  final ink = InkController();
  final _bk = GlobalKey();
  String? _bg;
  Size _pad = Size.zero;
  bool _busy = false;

  static const _colors = [Color(0xFF1A1A1A), Color(0xFFE53935), Color(0xFF2E7D32), Color(0xFF1565C0)];

  @override
  void dispose() {
    ink.dispose();
    super.dispose();
  }

  void _setWidth(double v) => setState(() => ink.width = (v.clamp(0.5, 2.0) * 10).round() / 10);

  Future<void> _confirm() async {
    if (_busy || (ink.isEmpty && _bg == null)) return;
    setState(() => _busy = true);
    try {
      final bytes = await _export();
      if (mounted) Navigator.pop(context, bytes);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not save the signature - try again')));
      }
    }
  }

  Future<Uint8List?> _export() async {
    final size = _pad;
    if (_bg != null) {
      // tracing on a photo: keep the whole pad with the photo
      final rb = _bk.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final im = await rb.toImage(pixelRatio: (3600 / size.width).clamp(2.0, 10.0).toDouble());
      final bd = await im.toByteData(format: ui.ImageByteFormat.png);
      im.dispose();
      return bd?.buffer.asUint8List();
    }
    // otherwise crop to the ink (plus a small margin), like the PDF editor, on white
    var minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9, maxW = 0.0;
    for (final st in ink.strokes) {
      maxW = math.max(maxW, st.width);
      for (final q in st.pts) {
        final x = q.dx * size.width, y = q.dy * size.height;
        minX = math.min(minX, x);
        minY = math.min(minY, y);
        maxX = math.max(maxX, x);
        maxY = math.max(maxY, y);
      }
    }
    final pad = maxW / 2 + 4;
    final ox = math.max(0.0, minX - pad), oy = math.max(0.0, minY - pad);
    final ex = math.min(size.width, maxX + pad), ey = math.min(size.height, maxY + pad);
    final w = math.max(2.0, ex - ox), h = math.max(2.0, ey - oy);
    final sc = (3600 / math.max(w, h)).clamp(2.0, 12.0).toDouble();
    final rec = ui.PictureRecorder();
    final cv = Canvas(rec);
    cv.drawColor(Colors.white, BlendMode.src);
    cv.scale(sc, sc);
    cv.translate(-ox, -oy);
    ink.paintTo(cv, size);
    final im = await rec.endRecording().toImage((w * sc).ceil(), (h * sc).ceil());
    final bd = await im.toByteData(format: ui.ImageByteFormat.png);
    im.dispose();
    return bd?.buffer.asUint8List();
  }

  Widget _btn(IconData i, VoidCallback? f, {Color? bg, Color? fg}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: bg ?? Colors.grey.shade300,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: f,
            child: SizedBox(width: 46, height: 42, child: Icon(i, color: f == null ? Colors.black26 : (fg ?? Colors.black87))),
          ),
        ),
      );

  Widget _content() => AnimatedBuilder(
        animation: ink,
        builder: (_, __) => Column(children: [
          Row(children: [
            _btn(Icons.close, () => Navigator.pop(context)),
            const SizedBox(width: 8),
            const Text('Draw your signature', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            const Spacer(),
            if (_bg == null)
              _btn(Icons.add_photo_alternate_outlined, () async {
                final path = await widget.pickPhoto();
                if (path != null && mounted) setState(() => _bg = path);
              })
            else
              _btn(Icons.hide_image_outlined, () => setState(() => _bg = null)),
            _btn(Icons.undo, ink.canUndo ? ink.undo : null),
            _btn(Icons.redo, ink.canRedo ? ink.redo : null),
            const SizedBox(width: 4),
            Material(
              color: (ink.isEmpty && _bg == null) ? Colors.green.shade200 : Colors.green.shade700,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: (ink.isEmpty && _bg == null) || _busy ? null : _confirm,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.check, color: Colors.white, size: 20),
                    SizedBox(width: 4),
                    Text('Confirm', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ]),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: LayoutBuilder(builder: (ctx, c) {
              _pad = Size(c.maxWidth, c.maxHeight);
              return ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Stack(fit: StackFit.expand, children: [
                  RepaintBoundary(
                    key: _bk,
                    child: Stack(fit: StackFit.expand, children: [
                      const ColoredBox(color: Colors.white),
                      if (_bg != null) Image.file(File(_bg!), fit: BoxFit.contain),
                      InkPad(controller: ink, width: c.maxWidth, height: c.maxHeight),
                    ]),
                  ),
                  IgnorePointer(child: CustomPaint(painter: _BaselinePainter())),
                ]),
              );
            }),
          ),
          const SizedBox(height: 8),
          Row(children: [
            for (final col in _colors)
              GestureDetector(
                onTap: () => setState(() => ink.color = col),
                child: Container(
                  width: ink.color == col ? 38 : 32,
                  height: ink.color == col ? 38 : 32,
                  margin: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(
                    color: col,
                    shape: BoxShape.circle,
                    border: Border.all(color: ink.color == col ? Colors.white : Colors.white70, width: ink.color == col ? 3 : 2),
                    boxShadow: ink.color == col ? const [BoxShadow(color: Colors.black38, blurRadius: 4)] : null,
                  ),
                ),
              ),
            SizedBox(width: 26, child: Center(child: Container(width: ink.width, height: ink.width, decoration: BoxDecoration(color: ink.color, shape: BoxShape.circle)))),
            Expanded(child: Slider(min: 0.5, max: 2.0, divisions: 15, value: ink.width, label: ink.width.toStringAsFixed(1), onChanged: _setWidth)),
            _btn(Icons.remove, () => _setWidth(ink.width - 0.1)),
            SizedBox(width: 30, child: Text(ink.width.toStringAsFixed(1), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold))),
            _btn(Icons.add, () => _setWidth(ink.width + 0.1)),
            const Text('px', style: TextStyle(fontSize: 12, color: Colors.black54)),
          ]),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size, pd = mq.padding;
    // a portrait phone shows the pad turned 90 degrees so it is always drawn landscape
    final rot = size.height > size.width;
    final ins = rot ? EdgeInsets.fromLTRB(pd.bottom, pd.left, pd.top, pd.right) : pd;
    final body = Padding(
      padding: EdgeInsets.fromLTRB(math.max(10.0, ins.left), math.max(10.0, ins.top), math.max(10.0, ins.right), math.max(10.0, ins.bottom)),
      child: _content(),
    );
    return Scaffold(
      backgroundColor: Colors.grey.shade400,
      body: rot ? RotatedBox(quarterTurns: 3, child: body) : body,
    );
  }
}

/// Light dashed writing line (guide only: it is never saved).
class _BaselinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFC9C9C9)
      ..strokeWidth = 1.2;
    final y = size.height * 0.86;
    for (var x = size.width * 0.04; x < size.width * 0.96; x += 9) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 5, size.width * 0.96), y), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
