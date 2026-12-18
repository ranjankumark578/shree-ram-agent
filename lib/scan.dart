import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' hide CompressFormat;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class ScanResult {
  final Map<String, String> fields; // member field key -> value
  final Set<String> unsure; // keys the reader is not sure about
  final List<String> lines; // everything that was read, line by line
  final List<String> notes; // things the reader could not get
  const ScanResult(this.fields, this.unsure, this.lines, this.notes);
}

/// Fully offline: ML Kit Devanagari model (bundled in the APK) reads the photo, then the
/// tamsuk parser (assets/citizen.js, run in a hidden WebView) turns the words into form fields.
class CitizenScanner {
  static final _reader = TextRecognizer(script: TextRecognitionScript.devanagiri);
  static final _latin = TextRecognizer(script: TextRecognitionScript.latin);

  /// Tries each rotation and keeps the one with the most confident Devanagari letters.
  static List<Map<String, Object>> _collect(RecognizedText text, void Function(double)? score) {
    final words = <Map<String, Object>>[];
    for (final b in text.blocks) {
      for (final l in b.lines) {
        for (final e in l.elements) {
          if (e.cornerPoints.length < 4) continue;
          final c = e.confidence ?? 0.9;
          if (score != null) {
            for (final u in e.text.codeUnits) {
              if (u >= 0x0900 && u <= 0x097F) score(c);
            }
          }
          words.add({'t': e.text, 'c': c, 'v': [for (final q in e.cornerPoints) [q.x, q.y]]});
        }
      }
    }
    return words;
  }

  /// Returns (Nepali words, English words, path of the upright photo) from the best rotation.
  static Future<(List<Map<String, Object>>, List<Map<String, Object>>, String)> _words(String src, int idx) async {
    final tmp = (await getTemporaryDirectory()).path;
    var best = <Map<String, Object>>[], bestLatin = <Map<String, Object>>[];
    var bestScore = -1.0, bestAngle = 0;
    for (final angle in [0, 90, 270, 180]) {
      final bytes = await FlutterImageCompress.compressWithFile(src,
          rotate: angle, quality: 92, minWidth: 2400, minHeight: 2400, format: CompressFormat.jpeg);
      if (bytes == null) continue;
      final f = await File(p.join(tmp, 'ocr_$angle.jpg')).writeAsBytes(bytes);
      final input = InputImage.fromFilePath(f.path);
      var score = 0.0;
      final words = _collect(await _reader.processImage(input), (c) => score += c);
      if (score > bestScore) {
        best = words;
        bestAngle = angle;
        bestScore = score;
        bestLatin = _collect(await _latin.processImage(input), null); // English text, same rotation
      }
      if (bestScore >= 60) break;
    }
    final keep = p.join(tmp, 'best_$idx.jpg');
    await File(p.join(tmp, 'ocr_$bestAngle.jpg')).copy(keep);
    return (best, bestLatin, keep);
  }

  static const _boost = ui.ColorFilter.matrix(<double>[
    1.6, 0, 0, 0, -77, //
    0, 1.6, 0, 0, -77,
    0, 0, 1.6, 0, -77,
    0, 0, 0, 1, 0,
  ]);

  static const _deep = ui.ColorFilter.matrix(<double>[
    0.66, 1.29, 0.25, 0, -140, // grayscale, strong contrast
    0.66, 1.29, 0.25, 0, -140,
    0.66, 1.29, 0.25, 0, -140,
    0, 0, 0, 1, 0,
  ]);

  /// Auto-zoom: the upright photo is enlarged and contrast-boosted, whole and as 3 overlapping horizontal
  /// bands, so small / faint lines get read at a bigger size. Each piece is OCR'd as its own "photo".
  static Future<List<String>> _zoomFiles(String path, int idx, {bool deep = false}) async {
    final img = (await (await ui.instantiateImageCodec(await File(path).readAsBytes())).getNextFrame()).image;
    final tmp = (await getTemporaryDirectory()).path;
    final W = deep ? 3400 : 2600, scale = W / img.width, out = <String>[];
    var i = 0;
    final cuts = deep
        ? const [[0.0, 0.3], [0.2, 0.5], [0.4, 0.7], [0.6, 0.85], [0.75, 1.0]]
        : const [[0.0, 1.0], [0.0, 0.45], [0.27, 0.72], [0.55, 1.0]];
    for (final c in cuts) {
      final sy = c[0] * img.height, sh = (c[1] - c[0]) * img.height;
      final rec = ui.PictureRecorder();
      ui.Canvas(rec).drawImageRect(
        img,
        ui.Rect.fromLTWH(0, sy, img.width.toDouble(), sh),
        ui.Rect.fromLTWH(0, 0, W.toDouble(), sh * scale),
        ui.Paint()
          ..filterQuality = ui.FilterQuality.high
          ..colorFilter = deep ? _deep : _boost,
      );
      final piece = await rec.endRecording().toImage(W, (sh * scale).round());
      final data = await piece.toByteData(format: ui.ImageByteFormat.png);
      out.add((await File(p.join(tmp, 'zf${deep ? 'd' : ''}_${idx}_${i++}.png')).writeAsBytes(data!.buffer.asUint8List())).path);
    }
    return out;
  }

  /// OCR of one cropped/zoomed picture: (Nepali text, English text).
  static Future<(String, String)> readCrop(String path) async {
    final i = InputImage.fromFilePath(path);
    return ((await _reader.processImage(i)).text, (await _latin.processImage(i)).text);
  }

  /// [paths]: front (and optionally back) photo of the citizenship card.
  /// [need]: fields that should come out; if any is missing / doubtful the photos are automatically
  /// enlarged, contrast-boosted and re-read in pieces ("auto zoom"), and only the gaps are filled from that.
  static Future<ScanResult> read(List<String> paths,
      {List<String> need = const [], void Function(String)? status}) async {
    status?.call('Reading card...');
    final read = [for (var i = 0; i < paths.length; i++) await _words(paths[i], i)];
    final js = await rootBundle.loadString('assets/citizen.js');
    final ready = Completer<void>();
    final web = HeadlessInAppWebView(
      initialData: InAppWebViewInitialData(data: '<html><body></body></html>'),
      onLoadStop: (_, __) => ready.isCompleted ? null : ready.complete(),
    );
    try {
      await web.run();
      await ready.future.timeout(const Duration(seconds: 15));
      Future<Map<String, dynamic>> parse(List photos, List latin) async {
        final r = await web.webViewController
            ?.evaluateJavascript(source: '($js)("read", ${jsonEncode([[for (final w in photos) if (w.isNotEmpty) w], [for (final w in latin) if (w.isNotEmpty) w]])})');
        return jsonDecode('$r') as Map<String, dynamic>;
      }

      final d = await parse([for (final r in read) r.$1], [for (final r in read) r.$2]);
      final fields = {for (final e in (d['f'] as Map).entries) e.key as String: '${e.value}'};
      final unsure = {for (final k in d['unsure'] as List) '$k'};
      final lines = [for (final l in d['lines'] as List) '$l'];
      var notes = [for (final l in (d['notes'] ?? const []) as List) '$l'];

      bool lacking() => need.any((k) => !fields.containsKey(k) || unsure.contains(k));
      // round 1: enlarged + contrast-boosted pieces; round 2 (only if still unclear): bigger, grayscale, finer pieces
      for (final deep in [false, true]) {
        if (!lacking()) break;
        status?.call(deep ? 'Zooming closer into doubtful details...' : 'Zooming into unclear parts...');
        final xp = <List<Map<String, Object>>>[], xl = <List<Map<String, Object>>>[];
        for (var i = 0; i < read.length; i++) {
          for (final f in await _zoomFiles(read[i].$3, i, deep: deep)) {
            final input = InputImage.fromFilePath(f);
            xp.add(_collect(await _reader.processImage(input), null));
            xl.add(_collect(await _latin.processImage(input), null));
          }
        }
        final z = await parse(xp, xl);
        final zf = {for (final e in (z['f'] as Map).entries) e.key as String: '${e.value}'};
        final zu = {for (final k in z['unsure'] as List) '$k'};
        zf.forEach((k, v) {
          if (!fields.containsKey(k) || (unsure.contains(k) && !zu.contains(k))) {
            fields[k] = v;
            zu.contains(k) ? unsure.add(k) : unsure.remove(k);
          }
        });
        lines.add(deep ? '--- close zoom pass ---' : '--- auto zoom pass ---');
        lines.addAll([for (final l in z['lines'] as List) '$l']);
      }
      notes = [for (final n in notes) if (!(fields.containsKey('dobBs') && n.contains('Date of birth'))) n];
      return ScanResult(fields, unsure, lines, notes);
    } finally {
      await web.dispose();
    }
  }
}
