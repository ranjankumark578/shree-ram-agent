import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Joins photos top-to-bottom into ONE image (e.g. citizenship front + back) so a single portal upload carries both sides.
Future<String> stitchVertical(List<String> paths) async {
  const w = 1600.0, gap = 24.0;
  final imgs = <ui.Image>[];
  for (final s in paths) {
    // compress call also applies the camera's EXIF rotation
    final b = await FlutterImageCompress.compressWithFile(s, quality: 95, minWidth: 1600, minHeight: 1600);
    final codec = await ui.instantiateImageCodec(b ?? await File(s).readAsBytes());
    imgs.add((await codec.getNextFrame()).image);
  }
  final hs = [for (final i in imgs) i.height * w / i.width];
  final total = hs.fold<double>(0, (a, b) => a + b) + gap * (imgs.length - 1);
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  canvas.drawRect(ui.Rect.fromLTWH(0, 0, w, total), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  var y = 0.0;
  for (var i = 0; i < imgs.length; i++) {
    canvas.drawImageRect(
      imgs[i],
      ui.Rect.fromLTWH(0, 0, imgs[i].width.toDouble(), imgs[i].height.toDouble()),
      ui.Rect.fromLTWH(0, y, w, hs[i]),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
    y += hs[i] + gap;
  }
  final out = await rec.endRecording().toImage(w.toInt(), total.round());
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  final f = File(p.join((await getTemporaryDirectory()).path, 'stitched_${DateTime.now().millisecondsSinceEpoch}.png'));
  await f.writeAsBytes(data!.buffer.asUint8List());
  return f.path;
}
