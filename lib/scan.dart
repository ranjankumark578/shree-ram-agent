import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
  const ScanResult(this.fields, this.unsure, this.lines);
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

  /// Returns (Nepali words, English words) from the best rotation.
  static Future<(List<Map<String, Object>>, List<Map<String, Object>>)> _words(String src) async {
    final tmp = (await getTemporaryDirectory()).path;
    var best = <Map<String, Object>>[], bestLatin = <Map<String, Object>>[];
    var bestScore = -1.0;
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
        bestScore = score;
        bestLatin = _collect(await _latin.processImage(input), null); // English text, same rotation
      }
      if (bestScore >= 60) break;
    }
    return (best, bestLatin);
  }

  /// [paths]: front (and optionally back) photo of the citizenship card.
  static Future<ScanResult> read(List<String> paths) async {
    final read = [for (final s in paths) await _words(s)];
    final photos = [for (final r in read) r.$1], latin = [for (final r in read) r.$2];
    final js = await rootBundle.loadString('assets/citizen.js');
    final ready = Completer<void>();
    final web = HeadlessInAppWebView(
      initialData: InAppWebViewInitialData(data: '<html><body></body></html>'),
      onLoadStop: (_, __) => ready.isCompleted ? null : ready.complete(),
    );
    try {
      await web.run();
      await ready.future.timeout(const Duration(seconds: 15));
      final r = await web.webViewController
          ?.evaluateJavascript(source: '($js)("read", ${jsonEncode([photos, latin])})');
      final d = jsonDecode('$r') as Map<String, dynamic>;
      return ScanResult(
        {for (final e in (d['f'] as Map).entries) e.key as String: '${e.value}'},
        {for (final k in d['unsure'] as List) '$k'},
        [for (final l in d['lines'] as List) '$l'],
      );
    } finally {
      await web.dispose();
    }
  }
}
