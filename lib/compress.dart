import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class CompressedImage {
  final String path;
  final int kb;
  const CompressedImage(this.path, this.kb);
  bool get ok => kb >= 50 && kb <= 150;
}

/// Produces JPEGs of 110-130 KB so they pass both portal rules
/// (Min 50 / Max 150 KB and Min 100 / Max 150 KB).
class ImageCompressorService {
  static const minBytes = 110 * 1024;
  static const maxBytes = 130 * 1024;
  static const padTarget = 120 * 1024;

  static Future<CompressedImage?> compress(String src, String tag) async {
    var dim = tag == 'signature' ? 2800 : 1600; // signatures keep more detail (they are mostly white, so they stay small)
    Uint8List? best;

    // Binary-search JPEG quality; if even q=20 is too big, shrink dimensions and retry.
    for (var round = 0; round < 8 && best == null; round++) {
      var lo = 20, hi = 95;
      Uint8List? under;
      while (lo <= hi) {
        final q = (lo + hi) ~/ 2;
        final b = await FlutterImageCompress.compressWithFile(src,
            quality: q, minWidth: dim, minHeight: dim, format: CompressFormat.jpeg);
        if (b == null) return null;
        if (b.length > maxBytes) {
          hi = q - 1;
        } else {
          under = b;
          if (b.length >= minBytes) break;
          lo = q + 1;
        }
      }
      if (under != null) {
        best = under;
      } else {
        dim = (dim * 0.75).round();
      }
    }
    if (best == null) return null;

    // Small/simple images (e.g. signatures) can't reach 110 KB even at q=95:
    // pad with JPEG comment segments (valid JPEG, ignored by decoders).
    best = _padTo(best, padTarget);

    final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'media'))
      ..createSync(recursive: true);
    final out = File(p.join(dir.path, '${tag}_${DateTime.now().millisecondsSinceEpoch}.jpg'));
    await out.writeAsBytes(best);
    return CompressedImage(out.path, (best.length / 1024).round());
  }

  static Uint8List _padTo(Uint8List jpg, int target) {
    if (jpg.length >= minBytes || jpg.length < 2 || jpg[0] != 0xFF || jpg[1] != 0xD8) return jpg;
    final b = BytesBuilder()..add(jpg.sublist(0, 2)); // SOI
    var need = target - jpg.length;
    while (need > 0) {
      final t = need > 65000 ? 65000 : (need < 4 ? 4 : need); // total bytes of this segment
      final dl = t - 4;
      b
        ..addByte(0xFF)
        ..addByte(0xFE) // COM marker
        ..addByte((dl + 2) >> 8)
        ..addByte((dl + 2) & 0xFF)
        ..add(Uint8List(dl));
      need -= t;
    }
    b.add(jpg.sublist(2));
    return b.toBytes();
  }
}
