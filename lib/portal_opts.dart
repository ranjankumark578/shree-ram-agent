import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'mapping.dart';
import 'member.dart';

/// The portal's real dropdown lists (Introduced By, Relation, Member Type ...), read from the portal page
/// while you are synced in Chrome / the in-app browser and kept on the phone for the form's pickers.
class PortalOpts {
  static Map<String, List<String>> _m = {};

  /// District lists change with the chosen state, so a snapshot of them would be misleading.
  static const _skip = {'permDistrict', 'tempDistrict'};

  static Future<File> _file() async => File(p.join((await getApplicationDocumentsDirectory()).path, 'portal_options.json'));

  static Future<void> load() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _m = {
          for (final e in j.entries) e.key: [for (final x in (e.value as List)) '$x']
        };
      }
    } catch (_) {}
  }

  static List<String> of(String key) => _m[key] ?? const [];

  /// field key -> portal selector, for every dropdown field that has no fixed list in the app.
  static Map<String, String> selectors() {
    final r = <String, String>{};
    for (final f in Member.fields) {
      if (f.type != T.select || f.opts.isNotEmpty || _skip.contains(f.key)) continue;
      final s = PortalFieldMapping.textFields[f.key];
      if (s != null && !PortalFieldMapping.isPlaceholder(s)) r[f.key] = s;
    }
    return r;
  }

  /// Merges what the portal page reported (JSON {key: [options]}). Returns how many lists changed.
  static Future<int> mergeJson(String json) async {
    try {
      final j = jsonDecode(json) as Map<String, dynamic>;
      final allowed = selectors().keys.toSet();
      var changed = 0;
      for (final e in j.entries) {
        if (!allowed.contains(e.key) || e.value is! List) continue;
        final list = [for (final x in (e.value as List)) '$x'.trim()].where((x) => x.isNotEmpty).toList();
        if (list.isEmpty) continue;
        if (_m[e.key]?.join('\u0001') != list.join('\u0001')) {
          _m[e.key] = list;
          changed++;
        }
      }
      if (changed > 0) await (await _file()).writeAsString(jsonEncode(_m));
      return changed;
    } catch (_) {
      return 0;
    }
  }
}
