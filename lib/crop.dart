import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Gallery-style crop editor (no extra packages): free-form frame with draggable corners/edges, grid,
/// pinch-zoom, undo / redo, revert, flip, rotate and aspect ratio.
/// Returns the cropped PNG path, the ORIGINAL path when nothing was changed / "Use full photo",
/// or null when cancelled.
Future<String?> cropPhoto(BuildContext context, String path) => Navigator.push<String>(
    context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => _CropScreen(path: path)));

enum _H { none, move, tl, tr, bl, br, l, r, t, b }

/// x' = a*x + c*y + tx ; y' = b*x + d*y + ty
class _Op {
  final double a, b, c, d, tx, ty;
  const _Op(this.a, this.b, this.c, this.d, this.tx, this.ty);
  Offset apply(Offset o) => Offset(a * o.dx + c * o.dy + tx, b * o.dx + d * o.dy + ty);
  Rect rect(Rect r) => Rect.fromPoints(apply(r.topLeft), apply(r.bottomRight));
  Matrix4 get m => Matrix4(a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, tx, ty, 0, 1);
}

class _S {
  final Rect crop;
  final Matrix4 orient;
  final double ow, oh;
  final double? lock;
  _S(this.crop, this.orient, this.ow, this.oh, this.lock);
}

class _CropScreen extends StatefulWidget {
  final String path;
  const _CropScreen({required this.path});
  @override
  State<_CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<_CropScreen> {
  ui.Image? _img;
  bool _busy = false;

  // editable state (oriented image space)
  late Rect _crop;
  late Matrix4 _orient;
  late double _ow, _oh;
  double? _lock; // frame width / height, null = free

  // history
  final List<_S> _hist = [];
  int _hi = -1;
  late _S _initial;

  // view (not part of history)
  double _zs = 1;
  Offset _pan = Offset.zero;
  Size _area = Size.zero;

  // gesture
  _H _mode = _H.none;
  bool _viewMode = false;
  Rect _r0 = Rect.zero;
  Offset _start = Offset.zero;
  double _vZs0 = 1, _vS0 = 1;
  Offset _vP0 = Offset.zero;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      // decode at most ~3072 px on the long side: a 50 MP camera photo at full size would run out of memory
      final buf = await ui.ImmutableBuffer.fromUint8List(await File(widget.path).readAsBytes());
      final desc = await ui.ImageDescriptor.encoded(buf);
      const maxSide = 3072;
      final big = math.max(desc.width, desc.height) > maxSide;
      final codec = await desc.instantiateCodec(
          targetWidth: big && desc.width >= desc.height ? maxSide : null,
          targetHeight: big && desc.height > desc.width ? maxSide : null);
      final fi = await codec.getNextFrame();
      desc.dispose();
      buf.dispose();
      if (!mounted) return;
      final im = fi.image;
      setState(() {
        _img = im;
        _ow = im.width.toDouble();
        _oh = im.height.toDouble();
        _orient = Matrix4.identity();
        _crop = Rect.fromLTWH(0, 0, _ow, _oh);
        _lock = null;
        _initial = _S(_crop, _orient.clone(), _ow, _oh, null);
        _hist
          ..clear()
          ..add(_initial);
        _hi = 0;
      });
    } catch (_) {
      if (mounted) Navigator.pop(context, widget.path); // cannot read it: keep the photo as it is
    }
  }

  @override
  void dispose() {
    _img?.dispose();
    super.dispose();
  }

  // ---------- geometry ----------
  double get _fit => math.min((_area.width - 24) / _ow, (_area.height - 24) / _oh);
  double get _k => _fit * _zs;
  Offset get _center => Offset(_area.width / 2, _area.height / 2) + _pan;
  Offset _toScreen(Offset o) => _center + (o - Offset(_ow / 2, _oh / 2)) * _k;
  Offset _toImage(Offset s) => (s - _center) / _k + Offset(_ow / 2, _oh / 2);
  Rect get _screenRect => Rect.fromPoints(_toScreen(_crop.topLeft), _toScreen(_crop.bottomRight));

  Matrix4 _imgMatrix() {
    final k = _k;
    final c = _center;
    final view = Matrix4(k, 0, 0, 0, 0, k, 0, 0, 0, 0, 1, 0, c.dx - _ow / 2 * k, c.dy - _oh / 2 * k, 0, 1);
    return view * _orient;
  }

  void _clampPan() {
    if (_zs <= 1.001) {
      _zs = math.max(1, _zs);
      _pan = Offset.zero;
      return;
    }
    final hx = _ow * _k / 2, hy = _oh * _k / 2;
    _pan = Offset(_pan.dx.clamp(-hx, hx).toDouble(), _pan.dy.clamp(-hy, hy).toDouble());
  }

  double _cl(double v, double lo, double hi) => hi < lo ? lo : v.clamp(lo, hi).toDouble();

  // ---------- history ----------
  void _push() {
    if (_hi < _hist.length - 1) _hist.removeRange(_hi + 1, _hist.length);
    _hist.add(_S(_crop, _orient.clone(), _ow, _oh, _lock));
    if (_hist.length > 120) _hist.removeAt(0);
    _hi = _hist.length - 1;
  }

  void _restore(_S s) {
    _crop = s.crop;
    _orient = s.orient.clone();
    _ow = s.ow;
    _oh = s.oh;
    _lock = s.lock;
    _zs = 1;
    _pan = Offset.zero;
  }

  bool get _canUndo => _hi > 0;
  bool get _canRedo => _hi < _hist.length - 1;
  bool get _changed {
    final a = _hist[_hi], b = _initial;
    if (a.crop != b.crop || a.ow != b.ow || a.oh != b.oh) return true;
    for (var i = 0; i < 16; i++) {
      if ((a.orient.storage[i] - b.orient.storage[i]).abs() > 1e-6) return true;
    }
    return false;
  }

  void _undo() {
    if (!_canUndo) return;
    setState(() {
      _hi--;
      _restore(_hist[_hi]);
    });
  }

  void _redo() {
    if (!_canRedo) return;
    setState(() {
      _hi++;
      _restore(_hist[_hi]);
    });
  }

  void _revert() {
    if (!_changed) return;
    setState(() {
      _restore(_initial);
      _push();
    });
  }

  // ---------- tools ----------
  void _apply(_Op op, {bool swap = false}) {
    setState(() {
      _crop = op.rect(_crop);
      _orient = op.m * _orient;
      if (swap) {
        final t = _ow;
        _ow = _oh;
        _oh = t;
        if (_lock != null) _lock = 1 / _lock!;
      }
      _zs = 1;
      _pan = Offset.zero;
      _push();
    });
  }

  void _rotateLeft() => _apply(_Op(0, -1, 1, 0, 0, _ow), swap: true);
  void _flipH() => _apply(_Op(-1, 0, 0, 1, _ow, 0));
  void _flipV() => _apply(_Op(1, 0, 0, -1, 0, _oh));

  void _setLock(double? ratio) {
    setState(() {
      _lock = ratio;
      if (ratio != null) {
        final c = _crop;
        double w, h;
        if (c.width / c.height > ratio) {
          h = c.height;
          w = h * ratio;
        } else {
          w = c.width;
          h = w / ratio;
        }
        _crop = Rect.fromCenter(center: c.center, width: w, height: h);
      }
      _push();
    });
  }

  Future<void> _pickRatio() async {
    final items = <String, double?>{
      'Free': null,
      'Original': _ow / _oh,
      '1:1': 1,
      '3:4': 3 / 4,
      '4:3': 4 / 3,
      '2:3': 2 / 3,
      '3:2': 3 / 2,
      '9:16': 9 / 16,
      '16:9': 16 / 9,
    };
    final res = await showModalBottomSheet<List<double?>>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in items.entries)
              ChoiceChip(
                label: Text(e.key),
                selected: (_lock == null && e.value == null) || (_lock != null && e.value != null && (_lock! - e.value!).abs() < 1e-3),
                onSelected: (_) => Navigator.pop(context, [e.value]),
              ),
          ]),
        ),
      ),
    );
    if (res != null) _setLock(res.first);
  }

  // ---------- gestures ----------
  _H _hit(Offset p) {
    final r = _screenRect;
    const s = 32.0;
    final nl = (p.dx - r.left).abs() < s, nr = (p.dx - r.right).abs() < s;
    final nt = (p.dy - r.top).abs() < s, nb = (p.dy - r.bottom).abs() < s;
    final inX = p.dx > r.left - s && p.dx < r.right + s, inY = p.dy > r.top - s && p.dy < r.bottom + s;
    if (nl && nt) return _H.tl;
    if (nr && nt) return _H.tr;
    if (nl && nb) return _H.bl;
    if (nr && nb) return _H.br;
    if (nt && inX) return _H.t;
    if (nb && inX) return _H.b;
    if (nl && inY) return _H.l;
    if (nr && inY) return _H.r;
    if (r.contains(p)) return _H.move;
    return _H.none;
  }

  void _beginView(Offset focal, double scale) {
    _viewMode = true;
    _mode = _H.none;
    _vZs0 = _zs;
    _vS0 = scale;
    _vP0 = _toImage(focal);
  }

  void _onStart(ScaleStartDetails d) {
    _viewMode = false;
    _start = d.localFocalPoint;
    if (d.pointerCount >= 2) {
      _beginView(d.localFocalPoint, 1);
      return;
    }
    final h = _hit(d.localFocalPoint);
    if (h == _H.none) {
      _beginView(d.localFocalPoint, 1);
    } else {
      _mode = h;
      _r0 = _crop;
      setState(() => _dragging = true);
    }
  }

  void _onUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount >= 2 && !_viewMode) {
      // a second finger arrived: keep the frame change made so far, then switch to zoom / pan
      if (_mode != _H.none && _crop != _r0) _push();
      _beginView(d.localFocalPoint, d.scale);
      setState(() => _dragging = false);
    }
    if (_viewMode) {
      setState(() {
        _zs = (_vZs0 * d.scale / _vS0).clamp(1.0, 8.0).toDouble();
        _pan = d.localFocalPoint - Offset(_area.width / 2, _area.height / 2) - (_vP0 - Offset(_ow / 2, _oh / 2)) * _k;
        _clampPan();
      });
      return;
    }
    if (_mode == _H.none) return;
    final delta = (d.localFocalPoint - _start) / _k;
    setState(() => _crop = _resize(_mode, _r0, delta));
  }

  void _onEnd(ScaleEndDetails d) {
    if (!_viewMode && _mode != _H.none && _crop != _r0) _push();
    setState(() {
      _mode = _H.none;
      _viewMode = false;
      _dragging = false;
    });
  }

  /// Keeps the frame inside the photo with at least 1 px of size, whatever the drag did.
  Rect _bound(Rect r) {
    final l = _cl(r.left, 0, _ow - 1), t = _cl(r.top, 0, _oh - 1);
    return Rect.fromLTRB(l, t, _cl(r.right, l + 1, _ow), _cl(r.bottom, t + 1, _oh));
  }

  Rect _resize(_H h, Rect r0, Offset d) => _bound(_resize0(h, r0, d));

  Rect _resize0(_H h, Rect r0, Offset d) {
    final w0 = _ow, h0 = _oh;
    final minS = math.min(math.max(24 / _k, 8.0), 0.25 * math.min(_ow, _oh));
    if (h == _H.move) {
      final dx = _cl(d.dx, -r0.left, w0 - r0.right), dy = _cl(d.dy, -r0.top, h0 - r0.bottom);
      return r0.shift(Offset(dx, dy));
    }
    final isL = h == _H.tl || h == _H.bl || h == _H.l;
    final isR = h == _H.tr || h == _H.br || h == _H.r;
    final isT = h == _H.tl || h == _H.tr || h == _H.t;
    final isB = h == _H.bl || h == _H.br || h == _H.b;
    final ra = _lock;
    if (ra == null) {
      var l = r0.left, t = r0.top, r = r0.right, b = r0.bottom;
      if (isL) l = _cl(l + d.dx, 0, r - minS);
      if (isR) r = _cl(r + d.dx, l + minS, w0);
      if (isT) t = _cl(t + d.dy, 0, b - minS);
      if (isB) b = _cl(b + d.dy, t + minS, h0);
      return Rect.fromLTRB(l, t, r, b);
    }
    if ((isL || isR) && (isT || isB)) {
      final a = Offset(isL ? r0.right : r0.left, isT ? r0.bottom : r0.top);
      final c0 = Offset(isL ? r0.left : r0.right, isT ? r0.top : r0.bottom);
      final tg = c0 + d;
      final sx = isL ? -1.0 : 1.0, sy = isT ? -1.0 : 1.0;
      var w = math.max(minS, (tg.dx - a.dx) * sx), hh = math.max(minS, (tg.dy - a.dy) * sy);
      w = math.max(w, hh * ra);
      hh = w / ra;
      final maxW = sx > 0 ? w0 - a.dx : a.dx, maxH = sy > 0 ? h0 - a.dy : a.dy;
      final f = math.min(1.0, math.min(maxW / w, maxH / hh));
      w *= f;
      hh *= f;
      return Rect.fromPoints(a, a + Offset(sx * w, sy * hh));
    }
    if (isL || isR) {
      var w = math.max(minS, isR ? r0.width + d.dx : r0.width - d.dx);
      final cy = r0.center.dy;
      final maxW = math.min(isR ? w0 - r0.left : r0.right, 2 * math.min(cy, h0 - cy) * ra);
      w = math.min(w, maxW);
      final hh = w / ra;
      return Rect.fromLTWH(isR ? r0.left : r0.right - w, cy - hh / 2, w, hh);
    }
    var vh = math.max(minS, isB ? r0.height + d.dy : r0.height - d.dy);
    final mx = r0.center.dx;
    final maxVH = math.min(isB ? h0 - r0.top : r0.bottom, 2 * math.min(mx, w0 - mx) / ra);
    vh = math.min(vh, maxVH);
    final vw = vh * ra;
    return Rect.fromLTWH(mx - vw / 2, isB ? r0.top : r0.bottom - vh, vw, vh);
  }

  // ---------- save ----------
  Future<void> _save() async {
    if (_busy) return;
    if (!_changed) return Navigator.pop(context, widget.path);
    setState(() => _busy = true);
    try {
      final cw = _crop.width, ch = _crop.height;
      final sc = math.min(1.0, 3000 / math.max(cw, ch));
      final rec = ui.PictureRecorder();
      final cv = Canvas(rec);
      cv.drawColor(Colors.white, BlendMode.src);
      cv.scale(sc, sc);
      cv.translate(-_crop.left, -_crop.top);
      cv.transform(_orient.storage);
      cv.drawImage(_img!, Offset.zero, Paint()..filterQuality = FilterQuality.high);
      final im = await rec.endRecording().toImage(math.max(1, (cw * sc).round()), math.max(1, (ch * sc).round()));
      final bd = await im.toByteData(format: ui.ImageByteFormat.png);
      im.dispose();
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

  // ---------- UI ----------
  Widget _tool(IconData i, VoidCallback f, {double turns = 0}) => IconButton(
      onPressed: _busy ? null : f, icon: RotatedBox(quarterTurns: (turns * 4).round(), child: Icon(i, color: Colors.white)));

  @override
  Widget build(BuildContext context) {
    final img = _img;
    final fg = Colors.white, faint = Colors.white30;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: img == null
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(children: [
                    IconButton(onPressed: _canUndo ? _undo : null, icon: Icon(Icons.undo, color: _canUndo ? fg : faint)),
                    IconButton(onPressed: _canRedo ? _redo : null, icon: Icon(Icons.redo, color: _canRedo ? fg : faint)),
                    const Spacer(),
                    TextButton(onPressed: _changed ? _revert : null, child: Text('Revert', style: TextStyle(color: _changed ? fg : faint, fontWeight: FontWeight.bold, fontSize: 16))),
                    TextButton(onPressed: _busy ? null : _save, child: Text('Save', style: TextStyle(color: fg, fontWeight: FontWeight.bold, fontSize: 16))),
                    PopupMenuButton<String>(
                      iconColor: Colors.white,
                      onSelected: (v) => Navigator.pop(context, v == 'full' ? widget.path : null),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'full', child: Text('Use full photo')),
                        PopupMenuItem(value: 'cancel', child: Text('Cancel')),
                      ],
                    ),
                  ]),
                ),
                Expanded(
                  child: LayoutBuilder(builder: (ctx, c) {
                    _area = Size(c.maxWidth, c.maxHeight);
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onScaleStart: _onStart,
                      onScaleUpdate: _onUpdate,
                      onScaleEnd: _onEnd,
                      child: CustomPaint(size: _area, painter: _Painter(this)),
                    );
                  }),
                ),
                Container(
                  margin: const EdgeInsets.fromLTRB(0, 8, 0, 20),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(28)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _tool(Icons.flip, _flipH),
                    _tool(Icons.rotate_left, _rotateLeft),
                    _tool(Icons.aspect_ratio, _pickRatio),
                    _tool(Icons.flip, _flipV, turns: 0.25),
                  ]),
                ),
              ]),
      ),
    );
  }
}

class _Painter extends CustomPainter {
  final _CropScreenState s;
  _Painter(this.s);

  String _ratio(Rect r) {
    final q = r.width / r.height;
    var best = '1:1';
    var err = double.infinity;
    for (var b = 1; b <= 20; b++) {
      final a = (q * b).round();
      if (a < 1 || a > 20) continue;
      final e = ((a / b) - q).abs() / q;
      if (e < err - 1e-9) {
        err = e;
        best = '$a:$b';
      }
    }
    return best;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final img = s._img;
    if (img == null) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.transform(s._imgMatrix().storage);
    canvas.drawImage(img, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    canvas.restore();

    final r = s._screenRect;
    // dim everything outside the frame
    canvas.drawPath(
      Path.combine(ui.PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRect(r)),
      Paint()..color = const Color(0xB3000000),
    );
    // grid (thirds)
    final grid = Paint()
      ..color = Colors.white54
      ..strokeWidth = 0.8;
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(Offset(r.left + r.width * i / 3, r.top), Offset(r.left + r.width * i / 3, r.bottom), grid);
      canvas.drawLine(Offset(r.left, r.top + r.height * i / 3), Offset(r.right, r.top + r.height * i / 3), grid);
    }
    canvas.drawRect(r, Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white
      ..strokeWidth = 1.2);
    // corner brackets + edge bars
    final hp = Paint()
      ..color = Colors.white
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.square;
    const L = 20.0;
    void corner(Offset c, double sx, double sy) {
      canvas.drawLine(c, c + Offset(sx * L, 0), hp);
      canvas.drawLine(c, c + Offset(0, sy * L), hp);
    }
    corner(r.topLeft, 1, 1);
    corner(r.topRight, -1, 1);
    corner(r.bottomLeft, 1, -1);
    corner(r.bottomRight, -1, -1);
    final bar = Paint()
      ..color = Colors.white
      ..strokeWidth = 4;
    final cx = r.center.dx, cy = r.center.dy;
    if (r.width > 120) {
      canvas.drawLine(Offset(cx - 12, r.top), Offset(cx + 12, r.top), bar);
      canvas.drawLine(Offset(cx - 12, r.bottom), Offset(cx + 12, r.bottom), bar);
    }
    if (r.height > 120) {
      canvas.drawLine(Offset(r.left, cy - 12), Offset(r.left, cy + 12), bar);
      canvas.drawLine(Offset(r.right, cy - 12), Offset(r.right, cy + 12), bar);
    }
    // ratio / size label while dragging
    if (s._dragging) {
      final tp = TextPainter(
        text: TextSpan(
            text: '${_ratio(s._crop)}  ${s._crop.width.round()}x${s._crop.height.round()}',
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr,
      )..layout();
      final box = Rect.fromCenter(center: Offset(cx.clamp(60, size.width - 60).toDouble(), math.max(r.top, 8) + 18), width: tp.width + 16, height: 22);
      canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(11)), Paint()..color = const Color(0xCC555555));
      tp.paint(canvas, Offset(box.left + 8, box.top + 4));
    }
  }

  @override
  bool shouldRepaint(covariant _Painter old) => true;
}
