import 'dart:async';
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
  /// Change ONLY this line when Google retires the model (error 404 "no longer available").
  static const defaultModel = 'gemini-3.5-flash-lite';

  /// Tried in order if the chosen model answers 404 (retired / unknown).
  static const fallbackModels = [defaultModel, 'gemini-3.5-flash'];

  /// Models Google has retired: a saved setting that still holds one is replaced by [defaultModel].
  static const _retired = {'gemini-2.5-flash', 'gemini-2.5-flash-lite', 'gemini-2.0-flash', 'gemini-1.5-flash'};

  static const _host = 'generativelanguage.googleapis.com';

  /// Removes spaces / line breaks and stray quotes or brackets that come along when a key is pasted.
  static String cleanKey(String raw) {
    var k = raw.replaceAll(RegExp(r'\s+'), '');
    k = k.replaceAll(RegExp('^[\\[({<"\'`]+'), '').replaceAll(RegExp('[\\])}>"\'`,;]+\$'), '');
    return k;
  }

  static String _model(String? m) {
    var t = (m ?? '').trim();
    if (t.startsWith('models/')) t = t.substring(7);
    return t.isEmpty || _retired.contains(t) ? defaultModel : t;
  }

  /// Optional key baked in at build time (GitHub secret GEMINI_KEY) - used when no key was typed into the app.
  static const _fromBuild = String.fromEnvironment('GEMINI_KEY');
  static const _built = _fromBuild == '' ? kGeminiKey : _fromBuild;

  /// Settings used for scanning: the typed key, else the built-in one.
  static Future<Map<String, String>> effective() async {
    final c = await settings();
    return {'key': (c['key'] ?? '').isNotEmpty ? c['key']! : cleanKey(_built), 'model': _model(c['model'])};
  }

  static Future<File> _cfg() async => File(p.join((await getApplicationDocumentsDirectory()).path, 'smart.json'));

  static Future<Map<String, String>> settings() async {
    try {
      final f = await _cfg();
      if (f.existsSync()) {
        final m = Map<String, String>.from(jsonDecode(await f.readAsString()) as Map);
        m['model'] = _model(m['model']);
        m['key'] = cleanKey(m['key'] ?? '');
        m['locked'] = m['locked'] == 'true' && m['key']!.isNotEmpty ? 'true' : 'false';
        return m;
      }
    } catch (_) {}
    return {'key': '', 'model': defaultModel};
  }

  /// True once the key was locked: it is then never shown, changed or removed from inside the app.
  static Future<bool> isLocked() async => (await settings())['locked'] == 'true';

  /// Saves key + model. A locked key is never replaced or cleared (only the model can still change).
  /// [lock] = true locks the key permanently (use only after a successful test).
  static Future<void> save(String key, String model, {bool lock = false}) async {
    final cur = await settings();
    final locked = cur['locked'] == 'true';
    final k = locked ? (cur['key'] ?? '') : cleanKey(key);
    await (await _cfg()).writeAsString(jsonEncode({'key': k, 'model': _model(model), 'locked': locked || (lock && k.isNotEmpty) ? 'true' : 'false'}));
  }

  static const _prompt = '''You are reading a Nepali citizenship certificate (नागरिकता प्रमाणपत्र). The photo(s) show its FRONT (Nepali) and/or BACK (English). Read ONLY what is actually printed. Never guess, never invent, never reuse values from a different field. If any part of a value is covered, stamped over, blurred or shown as X/XXX, return \"\" for the WHOLE field (never a partial or completed value) and add its key to "doubtful". If a field is blank, shows XXX, is covered by a stamp/signature or cannot be read, return "" for it and add its key to "doubtful" if some of it was visible.
Return ONE JSON object with exactly these string keys:
citizenshipNo: certificate number as printed, English digits, keep dashes or slashes (e.g. 33-01-72-03104)
nameNp: full name in Devanagari exactly as printed after "नाम थर"
firstName, middleName, lastName: the English "Full Name" copied letter by letter from the back (Title Case). Use ONLY the words printed there: never add, invent or guess a middle name; if the printed name has two words, middleName is "". If the English back is not visible, return "" for all three (do NOT transliterate)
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
    parts.add({'text': 'The photos below may be given in any order and are of ONE card (account holder or nominee). '
        'Work out yourself which photo is the Nepali FRONT and which is the English BACK, and combine both. '
        'If only one side is given, fill only what that side shows.'});
    var n = 0;
    for (final s in paths) {
      final b = await FlutterImageCompress.compressWithFile(s, quality: 88, minWidth: 1800, minHeight: 1800);
      if (b == null) continue;
      n++;
      parts.add({'text': 'Photo $n of ${paths.length}:'});
      parts.add({'inline_data': {'mime_type': 'image/jpeg', 'data': base64Encode(b)}});
    }
    if (n == 0) throw Exception('Could not read the photo - retake it');
    final text = await _call(cfg, parts);
    final a = text.indexOf('{'), b = text.lastIndexOf('}');
    if (a < 0 || b <= a) throw Exception('Smart scan answered, but not with the card data (try again or retake the photo)');
    try {
      final j = jsonDecode(text.substring(a, b + 1));
      if (j is! Map<String, dynamic>) throw const FormatException('not an object');
      return _clean(j, text);
    } on FormatException {
      throw Exception('Smart scan answer was not valid (try again or retake the photo)');
    }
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

  /// One Gemini request: the chosen model first, then [fallbackModels] if Google says the model is gone (404).
  static Future<String> _call(Map<String, String> cfg, List<Map<String, dynamic>> parts, {bool json = true}) async {
    final key = cleanKey(cfg['key'] ?? '');
    if (key.isEmpty) throw Exception('No key');
    final first = _model(cfg['model']);
    String? gone;
    for (final m in <String>[first, ...fallbackModels.where((x) => x != first)]) {
      try {
        return await _callModel(key, m, parts, json: json);
      } on _ModelGone catch (e) {
        gone = e.message;
      }
    }
    throw Exception('No reading model is available for this key ($gone). Update the app.');
  }

  static Future<String> _callModel(String key, String model, List<Map<String, dynamic>> parts, {bool json = true}) async {
    final uri = Uri.https(_host, '/v1beta/models/$model:generateContent');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.headers.set('x-goog-api-key', key);
      req.write(jsonEncode({
        'contents': [
          {'role': 'user', 'parts': parts}
        ],
        'generationConfig': {'temperature': 0, if (json) 'responseMimeType': 'application/json'},
      }));
      final res = await req.close().timeout(const Duration(seconds: 90));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 200) return _answer(body);
      throw _httpError(res.statusCode, body, model);
    } on SocketException catch (e) {
      throw Exception('No internet (${e.message})');
    } on TimeoutException {
      throw Exception('Smart scan took too long - check the connection and try again');
    } finally {
      client.close();
    }
  }

  static Object _httpError(int code, String body, String model) {
    var msg = body;
    try {
      msg = (jsonDecode(body)['error']['message'] ?? body).toString();
    } catch (_) {}
    if (msg.length > 200) msg = msg.substring(0, 200);
    if (code == 404) return _ModelGone('$model: $msg');
    if (code == 400 && msg.contains('API key')) {
      return Exception('Key not valid - copy it again (no spaces)');
    }
    if (code == 400) return Exception('Smart scan rejected the request (400): $msg');
    if (code == 401 || code == 403) {
      return Exception('Key not allowed ($code): $msg - the key must be enabled for this service '
          '(create a new key)');
    }
    if (code == 429) return Exception('Quota used up (429) - wait a minute, or use another key');
    if (code >= 500) return Exception('Server busy ($code) - try again in a moment');
    return Exception('Error $code: $msg');
  }

  /// Text of the answer; clear errors for blocked / empty answers. "Thought" parts are skipped.
  static String _answer(String body) {
    final j = jsonDecode(body);
    final cands = j['candidates'] as List?;
    if (cands == null || cands.isEmpty) {
      final why = j['promptFeedback']?['blockReason'];
      throw Exception(why != null ? 'Photo blocked ($why) - retake it' : 'No answer - try again');
    }
    final parts = (cands.first['content']?['parts'] as List?) ?? const [];
    final text = parts.where((x) => x['thought'] != true).map((x) => x['text'] ?? '').join();
    if (text.trim().isEmpty) throw Exception('Empty answer (${cands.first['finishReason'] ?? 'unknown'}) - try again');
    return text;
  }

  static ScanResult _clean(Map<String, dynamic> j, String raw) {
    final f = <String, String>{};
    final unsure = <String>{for (final k in (j['doubtful'] as List? ?? const [])) '$k'};
    final notes = <String>[];
    void put(String k, String v) {
      if (v.isNotEmpty) f[k] = v;
    }

    // A value with X / ### / ? in it is a covered or stamped field: drop it whole, never keep a partial number or name.
    final covered = RegExp(r'[xX*#_]{2,}|\?');
    final hidden = <String>[];
    for (final k in j.keys.toList()) {
      if (k == 'doubtful') continue;
      final t = '${j[k] ?? ''}'.trim();
      if (t.isNotEmpty && covered.hasMatch(t) && !RegExp(r'^[xX\s\-.]*$').hasMatch(t)) {
        hidden.add(k);
        j[k] = '';
      }
    }
    if (hidden.isNotEmpty) notes.add('Covered / unreadable on the card, fill manually: ${hidden.join(', ')}');
    // Never keep a name part that the Nepali name does not support: English words must not outnumber Nepali words.
    final npWords = _s(j['nameNp']).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final enWords = ['firstName', 'middleName', 'lastName'].expand((k) => _s(j[k]).split(RegExp(r'\s+'))).where((w) => w.isNotEmpty).length;
    if (npWords > 0 && enWords > npWords && _s(j['middleName']).isNotEmpty) {
      j['middleName'] = '';
      notes.add('Extra middle name removed - the Nepali name has only $npWords words. Check the English name against the card.');
      unsure.addAll(['firstName', 'lastName']);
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
    final lines = ['--- Smart reading ---', ...const JsonEncoder.withIndent('  ').convert(j).split('\n')];
    return ScanResult(f, unsure, lines, notes);
  }
}

class _ModelGone implements Exception {
  final String message;
  _ModelGone(this.message);
  @override
  String toString() => message;
}
