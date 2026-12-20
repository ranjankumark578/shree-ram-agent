import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// One pen stroke: points NORMALIZED to the pad (0..1, like the PDF editor), the pen width (logical px) and colour.
class InkStroke {
  final List<Offset> pts;
  final double width;
  final Color color;
  InkStroke(this.pts, this.width, this.color);
}

/// Pen state for the signature pad: strokes, undo / redo and the pen width used for NEW strokes.
class InkController extends ChangeNotifier {
  final List<InkStroke> strokes = [];
  final List<InkStroke> _redo = [];
  InkStroke? current;
  double width = 1.0;
  Color color = Colors.black;

  bool get isEmpty => strokes.isEmpty && current == null;
  bool get canUndo => strokes.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void begin(Offset p) {
    if (current != null) return;
    current = InkStroke([p], width, color);
    _redo.clear();
    notifyListeners();
  }

  void add(Offset p) {
    final c = current;
    if (c == null) return;
    c.pts.add(p);
    notifyListeners();
  }

  void end() {
    final c = current;
    if (c == null) return;
    strokes.add(c);
    current = null;
    notifyListeners();
  }

  void undo() {
    if (strokes.isEmpty) return;
    _redo.add(strokes.removeLast());
    notifyListeners();
  }

  void redo() {
    if (_redo.isEmpty) return;
    strokes.add(_redo.removeLast());
    notifyListeners();
  }

  /// Paints every stroke into [size] (same code for the live pad and the saved image).
  void paintTo(Canvas canvas, Size size) {
    void one(InkStroke st) {
      final pts = [for (final q in st.pts) Offset(q.dx * size.width, q.dy * size.height)];
      final paint = Paint()
        ..color = st.color
        ..isAntiAlias = true;
      if (pts.length == 1) {
        paint.style = PaintingStyle.fill;
        canvas.drawCircle(pts[0], st.width / 2, paint);
        return;
      }
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = st.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(inkSmoothPath(pts), paint);
    }

    for (final st in strokes) {
      one(st);
    }
    final cur = current;
    if (cur != null) one(cur);
  }

  void clear() {
    strokes.clear();
    _redo.clear();
    current = null;
    notifyListeners();
  }
}

/// Same ink as the PDF editor's sign pad: a running quadratic curve through the midpoints of each
/// consecutive point triple, round caps + joins, a filled dot for a single tap.
Path inkSmoothPath(List<Offset> pts) {
  final path = Path();
  if (pts.length < 2) return path;
  path.moveTo(pts[0].dx, pts[0].dy);
  if (pts.length == 2) {
    path.lineTo(pts[1].dx, pts[1].dy);
    return path;
  }
  for (var i = 1; i < pts.length - 1; i++) {
    final p1 = pts[i], p2 = pts[i + 1];
    path.quadraticBezierTo(p1.dx, p1.dy, (p1.dx + p2.dx) / 2, (p1.dy + p2.dy) / 2);
  }
  path.lineTo(pts.last.dx, pts.last.dy);
  return path;
}

class _InkPainter extends CustomPainter {
  final InkController c;
  _InkPainter(this.c) : super(repaint: c);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    c.paintTo(canvas, size);
  }

  @override
  bool shouldRepaint(covariant _InkPainter old) => old.c != c;
}

/// The drawing surface. It claims the touch at once, so a surrounding scroll view never steals the drag.
class InkPad extends StatefulWidget {
  final InkController controller;
  final double width, height;
  const InkPad({super.key, required this.controller, required this.width, required this.height});
  @override
  State<InkPad> createState() => _InkPadState();
}

class _InkPadState extends State<InkPad> {
  int? _ptr; // one finger draws at a time

  /// pad position as 0..1 fractions (the pad can change size, e.g. when the phone is turned)
  Offset _pos(PointerEvent e) => Offset((e.localPosition.dx / widget.width).clamp(0.0, 1.0).toDouble(),
      (e.localPosition.dy / widget.height).clamp(0.0, 1.0).toDouble());

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return RawGestureDetector(
      gestures: {
        EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
            () => EagerGestureRecognizer(), (_) {}),
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (_ptr != null) return;
          _ptr = e.pointer;
          c.begin(_pos(e));
        },
        onPointerMove: (e) {
          if (e.pointer == _ptr) c.add(_pos(e));
        },
        onPointerUp: (e) {
          if (e.pointer != _ptr) return;
          _ptr = null;
          c.end();
        },
        onPointerCancel: (e) {
          if (e.pointer != _ptr) return;
          _ptr = null;
          c.end();
        },
        child: CustomPaint(size: Size(widget.width, widget.height), painter: _InkPainter(c)),
      ),
    );
  }
}
