import 'dart:convert';
import 'dart:io';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'scan.dart';
import 'secrets.dart';
import 'zoom.dart' show parseZoom;

/// Optional online reader: sends the card photos to Google Gemini (your own API key) and gets every detail
/// back as exact text. Far more accurate than the on-device reader; the offline reader is the fallback.
class SmartScan {
  static const defaultModel = 'gemini-3.5-flash-lite';

  /// Tried in order if the chosen model is retired / unavailable (HTTP 404).
  static const fallbackModels = ['gemini-3.5-flash-lite', 'gemini-3.5-flash', 'gemini-2.5-flash-lite'];

  /// Models Google has retired for new users: a saved setting with one of these is replaced by the default.
  static const _retired = {'gemini-2.5-flash', 'gemini-2.0-flash', 'gemini-1.5-flash'};

  /// Optional key baked in at build time (GitHub secret GEMINI_KEY) - used when no key was typed into the app.
  static const _fromBuild = String.fromEnvironment('GEMINI_KEY');
  static const _built = _fromBuild == '' ? kGeminiKey : _fromBuild;

  /// Settings used for scanning: the typed key, else the built-in one.
  static Future<Map<String, String>> effective() async {
    final c = await settings();
    return {'key': (c['key'] ?? '').isNotEmpty ? c['key']! : _built, 'model': c['model'] ?? defaultModel};
  }

  static Future<File> _cfg() async => File(p.join((await getApplicationDocumentsDirectory()).path, 'smart.json'));

  static Future<Map<String, String>> settings() async {
    try {
      final f = await _cfg();
      if (f.existsSync()) {
        final m = Map<String, String>.from(jsonDecode(await f.readAsString()) as Map);
        if ((m['model'] ?? '').isEmpty || _retired.contains(m['model'])) m['model'] = defaultModel;
        return m;
      }
    } catch (_) {}
    return {'key': '', 'model': defaultModel};
  }

  static Future<void> save(String key, String model) async =>
      (await _cfg()).writeAsString(jsonEncode({'key': key.trim(), 'model': model.trim().isEmpty ? defaultModel : model.trim()}));

  static const _prompt = '''You are reading a Nepali citizenship certificate (नागरिकता प्रमाणपत्र). The photo(s) show its FRONT (Nepali) and/or BACK (English). Read ONLY what is actually printed. Never guess, never invent, never reuse values from a different field. If a field is blank, shows XXX, is covered by a stamp/signature or cannot be read, return "" for it and add its key to "doubtful" if some of it was visible.
Return ONE JSON object with exactly these string keys:
citizenshipNo: certificate number as printed, English digits, keep dashes or slashes (e.g. 33-01-72-03104)
nameNp: full name in Devanagari exactly as printed after "नाम थर"
firstName, middleName, lastName: the English "Full Name" from the back (Title Case); if only Nepali is visible, transliterate nameNp
gender: MALE, FEMALE or OTHER
dobBs: date of birth in B.S. from "जन्म मिति" (साल/महिना/गते) as yyyy/MM/dd, English digits, zero padded
dobAd: date of birth A.D. from the back as yyyy-MM-dd (convert month names like JUL to 07)
fatherNp, motherNp, spouseNp: names in Devanagari exactly as printed after बाबुको/आमाको/पति-पत्नीको नाम थर
father, mother, spouse: the same names transliterated to English (Title Case)
permDistrict: permanent address district in English (स्थायी बासस्थान, not the birth place)
permMuni: permanent address municipality/rural municipality in English
permMuniNp: the same in Devanagari without the न.पा./गा.पा. label
permWard: permanent address ward number, English digits
permWardNp: the same ward number in Devanagari digits
permState: Nepal province of the permanent district, one of Koshi, Madhesh, Bagmati, Gandaki, Lumbini, Karnali, Sudurpashchim
issueDistrict: district of the issuing office (header "जिल्ला प्रशासन कार्यालय, ..."), English
issueDate: issue date in B.S. from "जारी मिति" (back) as yyyy/MM/dd, English digits
doubtful: array of the key names above that you are not fully sure about
Output only the JSON.''';

  static String _en(String s) => s.replaceAllMapped(RegExp('[०-९]'), (m) => '${'०१२३४५६७८९'.indexOf(m[0]!)}');
  static String _np(String s) => s.replaceAllMapped(RegExp('[0-9]'), (m) => '०१२३४५६७८९'[int.parse(m[0]!)]);

  static String _s(dynamic v) {
    final t = '${v ?? ''}'.trim();
    return RegExp(r'^[xX\s\-.]*$').hasMatch(t) ? '' : t;
  }

  static Future<ScanResult> read(List<String> paths, Map<String, String> cfg) async {
    final parts = <Map<String, dynamic>>[
      {'text': _prompt},
    ];
    for (final s in paths) {
      final b = await FlutterImageCompress.compressWithFile(s, quality: 88, minWidth: 1800, minHeight: 1800);
      if (b == null) continue;
      parts.add({'inline_data': {'mime_type': 'image/jpeg', 'data': base64Encode(b)}});
    }
    var text = await _call(cfg, parts);
    text = text.replaceAll(RegExp(r'^```(?:json)?|```$', multiLine: true), '').trim();
    return _clean(jsonDecode(text) as Map<String, dynamic>, text);
  }

  /// Quick check of key + model from the settings dialog: returns "OK ..." or the error.
  static Future<String> test(Map<String, String> cfg) async {
    try {
      final t = await _call(cfg, [
        {'text': 'Reply with the single word OK'}
      ], json: false);
      return 'Works: ${t.trim()}';
    } catch (e) {
      return '$e'.replaceFirst('Exception: ', '');
    }
  }

  /// One Gemini request. Keys starting "AQ." are Vertex AI express keys, "AIza..." are AI Studio keys;
  /// the likelier endpoint is tried first, the other one if that is refused.
  static Future<String> _call(Map<String, String> cfg, List<Map<String, dynamic>> parts, {bool json = true}) async {
    final key = (cfg['key'] ?? '').trim();
    if (key.isEmpty) throw Exception('No API key');
    final first = (cfg['model'] ?? '').trim().isEmpty ? defaultModel : cfg['model']!.trim();
    final models = <String>[first, ...fallbackModels.where((m) => m != first)];
    String? lastGone;
    for (final m in models) {
      try {
        return await _callModel(key, m, parts, json: json);
      } on _ModelGone catch (e) {
        lastGone = e.message; // model retired / not found - try the next one
      }
    }
    throw Exception('Gemini refused the key or model: $lastGone');
  }

  static Future<String> _callModel(String key, String model, List<Map<String, dynamic>> parts, {bool json = true}) async {
    final vertex = Uri.https('aiplatform.googleapis.com', '/v1/publishers/google/models/$model:generateContent', {'key': key});
    final studio = Uri.https('generativelanguage.googleapis.com', '/v1beta/models/$model:generateContent', {'key': key});
    final order = key.startsWith('AQ.') ? [vertex, studio] : [studio, vertex];
    final errors = <String>[];
    for (final uri in order) {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
      try {
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode({
          'contents': [
            {'role': 'user', 'parts': parts}
          ],
          'generationConfig': {'temperature': 0, if (json) 'responseMimeType': 'application/json'},
        }));
        final res = await req.close().timeout(const Duration(seconds: 90));
        final body = await res.transform(utf8.decoder).join();
        if (res.statusCode == 200) {
          final cand = (jsonDecode(body)['candidates'] as List).first['content']['parts'] as List;
          return cand.map((x) => x['text'] ?? '').join();
        }
        var msg = body;
        try {
          msg = (jsonDecode(body)['error']['message'] ?? body).toString();
        } catch (_) {}
        errors.add('${uri.host} ${res.statusCode}: ${msg.length > 160 ? msg.substring(0, 160) : msg}');
        if (res.statusCode == 429) break; // quota - the other endpoint will not help
      } on SocketException catch (e) {
        throw Exception('No internet (${e.message})');
      } finally {
        client.close();
      }
    }
    final all404 = errors.isNotEmpty && errors.every((e) => e.contains(' 404:') || e.contains(' 403:'));
    if (all404 && errors.any((e) => e.contains(' 404:'))) throw _ModelGone('$model -> ${errors.join(' | ')}');
    throw Exception('Gemini refused the key: ${errors.join(' | ')}');
  }

  static ScanResult _clean(Map<String, dynamic> j, String raw) {
    final f = <String, String>{};
    final unsure = <String>{for (final k in (j['doubtful'] as List? ?? const [])) '$k'};
    final notes = <String>[];
    void put(String k, String v) {
      if (v.isNotEmpty) f[k] = v;
    }

    for (final k in ['nameNp', 'firstName', 'middleName', 'lastName', 'fatherNp', 'motherNp', 'spouseNp', 'father', 'mother',
      'spouse', 'permDistrict', 'permMuni', 'permMuniNp', 'permState', 'issueDistrict']) {
      put(k, _s(j[k]));
    }
    put('citizenshipNo', _en(_s(j['citizenshipNo'])).replaceAll(RegExp(r'[^0-9/\-]'), ''));
    final ward = _en(_s(j['permWard'])).replaceAll(RegExp(r'[^0-9]'), '');
    put('permWard', ward);
    put('permWardNp', _s(j['permWardNp']).isNotEmpty ? _s(j['permWardNp']) : (ward.isEmpty ? '' : _np(ward)));
    final g = _s(j['gender']).toUpperCase();
    put('gender', g.contains('FEMALE') ? 'FEMALE' : g.contains('MALE') ? 'MALE' : g.contains('OTHER') ? 'OTHER' : '');
    put('dobBs', parseZoom('date', _s(j['dobBs']), '') ?? '');
    put('issueDate', parseZoom('date', _s(j['issueDate']), '') ?? '');
    final ad = RegExp(r'(\d{4})\D+(\d{1,2})\D+(\d{1,2})').firstMatch(_en(_s(j['dobAd'])));
    if (ad != null) put('dobAd', '${ad[1]}-${ad[2]!.padLeft(2, '0')}-${ad[3]!.padLeft(2, '0')}');
    // cross-check B.S. year against the A.D. date of birth
    if (ad != null && f['dobBs'] != null) {
      final y = int.parse(ad[1]!), m = int.parse(ad[2]!), d = int.parse(ad[3]!);
      final exp = y + ((m > 4 || (m == 4 && d >= 14)) ? 57 : 56);
      if ((int.parse(f['dobBs']!.split('/').first) - exp).abs() > 1) {
        unsure.add('dobBs');
        notes.add('B.S. and A.D. dates of birth do not match - check both');
      }
    }
    unsure.removeWhere((k) => !f.containsKey(k));
    final lines = ['--- Gemini reading ---', ...const JsonEncoder.withIndent('  ').convert(j).split('\n')];
    return ScanResult(f, unsure, lines, notes);
  }
}

class _ModelGone implements Exception {
  final String message;
  _ModelGone(this.message);
  @override
  String toString() => message;
}
